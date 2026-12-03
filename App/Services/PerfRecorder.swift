import Foundation
import UIKit
import UIKit.UIGestureRecognizerSubclass
import QuartzCore
import Darwin
import MachO

// MARK: - Build 16: on-device performance telemetry ("stop guessing")
//
// TestFlight / internal builds only (App Store builds: off, every hook is a Bool check). What it records:
//   hang     main thread blocked > 100 ms (50 ms pings from a background thread), with the screen, the last touch,
//            and for > 250 ms one or two main-thread stack samples (frame-pointer walk while main is suspended)
//   hitch    frames / dropped frames / worst frame per screen, only while a finger is down (+1.5 s of fling) or a
//            navigation is settling — the display link is off the rest of the time
//   nav      tap → first frame → destination onAppear → first content, per route
//   net      every feed / relay / picture request: host, path, bytes, ms, relay or direct fallback
//   spans    JSON decode, DataStore apply, list sort, image decode, sampled view bodies (count, ms, how much on main)
//   mx       MetricKit metric + diagnostic payloads as iOS delivers them
// Batches go to the relay (POST /perf) every 30 s and when the app leaves the foreground.

enum PerfGate {
    /// TestFlight (sandbox receipt) or a debug build launched with `-perfrec YES`. Never on in App Store builds.
    static let enabled: Bool = {
        #if DEBUG
        return UserDefaults.standard.bool(forKey: "perfrec")
        #else
        let receipt = Bundle.main.value(forKey: "appStoreReceiptURL") as? URL
        return receipt?.lastPathComponent == "sandboxReceipt"
        #endif
    }()
}

final class PerfRecorder: @unchecked Sendable {
    static let shared = PerfRecorder()

    struct SpanAgg { var n = 0; var ms = 0.0; var max = 0.0; var mainN = 0; var mainMs = 0.0; var over16 = 0; var evals = 0 }
    struct HitchAgg { var frames = 0; var dropped = 0; var worst = 0.0; var hitchMs = 0.0; var hz = 0; var durMs = 0.0; var hitches = 0 }

    private let lock = NSLock()
    private var events: [[String: Any]] = []
    private var spans: [String: SpanAgg] = [:]
    private var hitchAgg: [String: HitchAgg] = [:]
    private var lost = 0
    private var started = false
    private var base: URL { URL(string: RelayHost.base)! }
    private var device = ""
    private var info: [String: Any] = [:]
    private var lastFlush = Date()
    private var lastCPU: Double = 0
    private var batchSeq = 0

    // Shared with the watchdog thread (under `lock`).
    private var route = "launch"
    private var lastAction = "launch"
    private var lastActionAt = CACurrentMediaTime()
    fileprivate(set) var active = true

    var currentRoute: String { lock.lock(); defer { lock.unlock() }; return route }

    // MARK: start

    @MainActor func start() {
        guard PerfGate.enabled, !started else { return }
        started = true
        // build 20: base follows RelayHost (primary / fallback)
        device = RelayClient.shared.deviceId
        let bi = Bundle.main.infoDictionary
        var u = utsname(); uname(&u)
        let model = withUnsafeBytes(of: &u.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        info = ["app": bi?["CFBundleShortVersionString"] as? String ?? "", "build": bi?["CFBundleVersion"] as? String ?? "",
                "os": "iOS " + UIDevice.current.systemVersion, "model": model,
                "uuid": MainStack.mainImageUUID(), "testflight": true]
        lastCPU = Self.cpuSeconds()
        PerfHooks.spanSink = { [weak self] name, ms, main in self?.span(name, ms, main) }
        PerfHooks.netSink = { [weak self] url, via, status, bytes, ms in self?.net(url, via, status, bytes, ms) }
        PerfHooks.on = true
        MainStack.captureMainPort()
        HangWatchdog.shared.start()
        PerfTouch.installWhenWindowAppears()
        let nc = NotificationCenter.default
        nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PerfRecorder.shared.setActive(false); PerfRecorder.shared.flushInBackground() }
        }
        nc.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PerfRecorder.shared.setActive(false) }
        }
        nc.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { PerfRecorder.shared.setActive(true) }
        }
        Task.detached(priority: .utility) {
            while true {
                try? await Task.sleep(for: .seconds(30))
                _ = await PerfRecorder.shared.flush()
            }
        }
        // Build 17: CPU split into idle (no touch / navigation for 4 s+) and active, in 4 s windows, per screen.
        Task.detached(priority: .utility) {
            var last = PerfRecorder.cpuSeconds(), lastT = CACurrentMediaTime()
            while true {
                try? await Task.sleep(for: .seconds(4))
                let c = PerfRecorder.cpuSeconds(), t = CACurrentMediaTime()
                PerfRecorder.shared.cpuWindow(cpu: c - last, wall: t - lastT)
                last = c; lastT = t
            }
        }
    }

    struct CPUAgg { var idleCPU = 0.0, idleWall = 0.0, activeCPU = 0.0, activeWall = 0.0 }
    private var cpuAgg: [String: CPUAgg] = [:]
    /// One 4 s window: idle when the last touch / navigation is older than the window plus 4 s.
    func cpuWindow(cpu: Double, wall: Double) {
        lock.lock(); defer { lock.unlock() }
        guard active, wall > 1, wall < 20 else { return }
        let idle = CACurrentMediaTime() - lastActionAt > wall + 4
        var a = cpuAgg[route, default: CPUAgg()]
        if idle { a.idleCPU += cpu; a.idleWall += wall } else { a.activeCPU += cpu; a.activeWall += wall }
        cpuAgg[route] = a
    }

    private func setActive(_ v: Bool) { lock.lock(); active = v; lock.unlock(); HangWatchdog.shared.reset() }

    // MARK: inputs

    func setRoute(_ r: String) { lock.lock(); route = r; lock.unlock() }
    func action(_ a: String) { lock.lock(); lastAction = a; lastActionAt = CACurrentMediaTime(); lock.unlock() }
    /// (route, last action, its age in ms) — read by the watchdog thread.
    func snapshot() -> (String, String, Int) {
        lock.lock(); defer { lock.unlock() }
        return (route, lastAction, Int((CACurrentMediaTime() - lastActionAt) * 1000))
    }

    func add(_ e: [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        if events.count < 800 { events.append(e) } else { lost += 1 }
    }

    private func span(_ name: String, _ ms: Double, _ main: Bool) {
        lock.lock(); defer { lock.unlock() }
        if name.hasSuffix("#n") { spans[String(name.dropLast(2)), default: SpanAgg()].evals += 1; return }
        var a = spans[name, default: SpanAgg()]
        a.n += 1; a.ms += ms; a.max = max(a.max, ms)
        if main { a.mainN += 1; a.mainMs += ms; if ms > 16 { a.over16 += 1 } }
        if name.hasPrefix("body.") { a.evals += 1 }
        spans[name] = a
    }

    private static let digits = try! NSRegularExpression(pattern: "\\d{3,}")
    private func net(_ url: URL, _ via: String, _ status: Int, _ bytes: Int, _ ms: Double) {
        var path = url.path
        let ns = path as NSString
        path = Self.digits.stringByReplacingMatches(in: path, range: NSRange(location: 0, length: ns.length), withTemplate: "#")
        // Endpoints are told apart by their query keys (summary?event=…, scoreboard?dates=…), not values.
        let keys = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.map(\.name).sorted().joined(separator: "&") ?? ""
        let (r, _, _) = snapshot()
        add(["t": "net", "host": url.host ?? "", "path": String((path + (keys.isEmpty ? "" : "?" + keys)).prefix(140)), "via": via,
             "status": status, "bytes": bytes, "ms": Int(ms.rounded()), "route": r])
    }

    func hitches(_ key: String, _ h: HitchAgg) {
        lock.lock(); defer { lock.unlock() }
        var a = hitchAgg[key, default: HitchAgg()]
        a.frames += h.frames; a.dropped += h.dropped; a.worst = max(a.worst, h.worst); a.hitchMs += h.hitchMs
        a.hz = max(a.hz, h.hz); a.durMs += h.durMs; a.hitches += h.hitches
        hitchAgg[key] = a
    }

    // MARK: MetricKit

    func metricKit(_ kind: String, _ json: Data) {
        guard started, json.count < 200_000, let o = try? JSONSerialization.jsonObject(with: json) else { return }
        add(["t": kind, "raw": o])
        Task.detached(priority: .utility) { _ = await PerfRecorder.shared.flush() }
    }

    // MARK: upload

    private final class TaskBox: @unchecked Sendable { var id = UIBackgroundTaskIdentifier.invalid }
    @MainActor private func flushInBackground() {
        let box = TaskBox()
        box.id = UIApplication.shared.beginBackgroundTask(withName: "perf") {
            MainActor.assumeIsolated { if box.id != .invalid { UIApplication.shared.endBackgroundTask(box.id); box.id = .invalid } }
        }
        Task.detached(priority: .utility) {
            _ = await PerfRecorder.shared.flush()
            await MainActor.run { if box.id != .invalid { UIApplication.shared.endBackgroundTask(box.id); box.id = .invalid } }
        }
    }

    /// "Send speed report" in Settings: a marker + everything buffered, now.
    func sendNow() async -> Bool {
        guard started else { return false }
        let (r, a, _) = snapshot()
        add(["t": "mark", "note": "user report", "route": r, "action": a])
        return await flush(force: true)
    }

    private struct Batch { var events: [[String: Any]]; var spans: [String: SpanAgg]; var hitch: [String: HitchAgg]; var lost: Int; var cpu: [String: CPUAgg] = [:] }

    private func take() -> Batch {
        lock.lock(); defer { lock.unlock() }
        let b = Batch(events: events, spans: spans, hitch: hitchAgg, lost: lost, cpu: cpuAgg)
        events = []; spans = [:]; hitchAgg = [:]; lost = 0; cpuAgg = [:]
        return b
    }

    private func putBack(_ b: Batch) {
        lock.lock(); defer { lock.unlock() }
        // Keep the important kinds of a failed batch (hangs, navigations, MetricKit) for the next try.
        let keep = b.events.filter { ["hang", "nav", "mx", "mxdiag", "mark"].contains($0["t"] as? String ?? "") }
        events = Array((keep + events).prefix(800))
        for (k, v) in b.hitch { var a = hitchAgg[k, default: HitchAgg()]; a.frames += v.frames; a.dropped += v.dropped; a.worst = max(a.worst, v.worst); a.hitchMs += v.hitchMs; a.hz = max(a.hz, v.hz); a.durMs += v.durMs; a.hitches += v.hitches; hitchAgg[k] = a }
    }

    private func stamp(now: Date, cpu: Double) -> (Double, Double, Int, String, [String: Any]) {
        lock.lock(); defer { lock.unlock() }
        let interval = max(1, now.timeIntervalSince(lastFlush)); lastFlush = now
        let cpuPct = (cpu - lastCPU) / interval * 100; lastCPU = cpu
        batchSeq += 1
        return (interval, cpuPct, batchSeq, route, info)
    }

    @discardableResult
    func flush(force: Bool = false) async -> Bool {
        guard started else { return false }
        let b = take()
        if !force, b.events.isEmpty, b.hitch.isEmpty, b.spans.values.allSatisfy({ $0.n == 0 }) {
            // Build 17: an idle batch (CPU windows only) goes at most every 2 minutes (the radio stays asleep).
            if b.cpu.isEmpty { return true }
            let recent = lock.withLock { Date().timeIntervalSince(lastFlush) < 120 }
            if recent {
                lock.withLock { for (k, v) in b.cpu { var a = cpuAgg[k, default: CPUAgg()]; a.idleCPU += v.idleCPU; a.idleWall += v.idleWall; a.activeCPU += v.activeCPU; a.activeWall += v.activeWall; cpuAgg[k] = a } }
                return true
            }
        }
        let now = Date()
        let cpu = Self.cpuSeconds()
        let (interval, cpuPct, seq, r, base0) = stamp(now: now, cpu: cpu)
        var body = base0
        body["device"] = device
        body["seq"] = seq
        body["route"] = r
        body["sent"] = ISO8601DateFormatter().string(from: now)
        body["interval_s"] = Int(interval.rounded())
        body["cpu_pct"] = (cpuPct * 10).rounded() / 10
        body["mem_mb"] = Self.footprintMB()
        body["thermal"] = ["nominal", "fair", "serious", "critical"][min(3, ProcessInfo.processInfo.thermalState.rawValue)]
        body["low_power"] = ProcessInfo.processInfo.isLowPowerModeEnabled
        // Build 17: CPU % per screen, idle (no touch for 4 s+) vs in use.
        body["cpu_split"] = b.cpu.mapValues { a -> [String: Any] in
            ["idle_pct": a.idleWall > 0 ? (a.idleCPU / a.idleWall * 1000).rounded() / 10 : NSNull(), "idle_s": Int(a.idleWall.rounded()),
             "active_pct": a.activeWall > 0 ? (a.activeCPU / a.activeWall * 1000).rounded() / 10 : NSNull(), "active_s": Int(a.activeWall.rounded())]
        }
        body["events"] = b.events
        body["lost"] = b.lost
        body["spans"] = b.spans.mapValues { s -> [String: Any] in
            ["n": s.n, "ms": (s.ms * 10).rounded() / 10, "max": (s.max * 10).rounded() / 10, "main_n": s.mainN,
             "main_ms": (s.mainMs * 10).rounded() / 10, "over16": s.over16, "evals": s.evals]
        }
        body["hitches"] = b.hitch.map { k, h -> [String: Any] in
            let parts = k.split(separator: "|", maxSplits: 1).map(String.init)
            return ["route": parts.first ?? k, "kind": parts.count > 1 ? parts[1] : "", "frames": h.frames, "dropped": h.dropped,
                    "hitches": h.hitches, "worst_ms": (h.worst * 10).rounded() / 10, "hitch_ms": Int(h.hitchMs.rounded()), "hz": h.hz,
                    "dur_ms": Int(h.durMs.rounded())]
        }
        guard JSONSerialization.isValidJSONObject(body), let data = try? JSONSerialization.data(withJSONObject: body) else { return false }
        var req = URLRequest(url: base.appendingPathComponent("perf"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 15
        req.httpBody = data.count > 900_000 ? nil : data
        guard req.httpBody != nil else { return false }
        if let (_, resp) = try? await URLSession.shared.data(for: req), (resp as? HTTPURLResponse)?.statusCode == 200 { return true }
        putBack(b)
        return false
    }

    static func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec + u.ru_stime.tv_sec) + Double(u.ru_utime.tv_usec + u.ru_stime.tv_usec) / 1e6
    }

    static func footprintMB() -> Int {
        var vm = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let kr = withUnsafeMutablePointer(to: &vm) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) } }
        return kr == KERN_SUCCESS ? Int(vm.phys_footprint / 1_048_576) : -1
    }
}

// MARK: - Navigation timing (tap → first frame → onAppear → first content)

@MainActor
enum PerfNav {
    private struct Pending { let id: Int; let route: String; let from: String; let tap: Double; let start: Double
        var frame: Double?; var appear: Double?; var content: Double? }
    private static var pending: Pending?
    private static var seq = 0
    /// Routes whose screens report their own first content; the rest count their first frame as content.
    private static func reportsContent(_ r: String) -> Bool {
        r == "game" || r == "home" || r == "myTeams" || r.hasPrefix("league:") || r.hasSuffix("/team") || r.hasSuffix("/player")
    }

    static func start(_ route: String, from: String) {
        guard PerfHooks.on else { return }
        if pending != nil { finish(timedOut: false, superseded: true) }
        seq += 1
        let now = CACurrentMediaTime()
        let up = PerfTouch.lastTouchUp
        let tap = now - up < 0.6 ? up : now
        pending = Pending(id: seq, route: route, from: from, tap: tap, start: now)
        PerfRecorder.shared.action("nav → " + route)
        FrameWatch.shared.transition()
        let id = seq
        DispatchQueue.main.async {
            CATransaction.begin()
            CATransaction.setCompletionBlock {
                MainActor.assumeIsolated {
                    guard pending?.id == id else { return }
                    pending?.frame = CACurrentMediaTime()
                    if let p = pending, !reportsContent(p.route) || p.content != nil { finish(timedOut: false) }
                }
            }
            CATransaction.commit()
        }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(6))
            if pending?.id == id { finish(timedOut: true) }
        }
    }

    static func appeared(_ route: String) {
        guard PerfHooks.on, var p = pending, matches(p.route, route), p.appear == nil else { return }
        p.appear = CACurrentMediaTime(); pending = p
    }

    static func content(_ route: String) {
        OpenTiming.content(route)   // b42: always-on open timing
        #if DEBUG
        SpeedProbe.content(route)
        #endif
        guard PerfHooks.on, var p = pending, matches(p.route, route), p.content == nil else { return }
        p.content = CACurrentMediaTime(); pending = p
        if p.frame != nil {
            // First content lands with the next frame.
            let id = p.id
            DispatchQueue.main.async {
                CATransaction.begin()
                CATransaction.setCompletionBlock { MainActor.assumeIsolated { if pending?.id == id { pending?.content = CACurrentMediaTime(); finish(timedOut: false) } } }
                CATransaction.commit()
            }
        }
    }

    private static func matches(_ a: String, _ b: String) -> Bool { a == b || a.hasSuffix("/" + b) }

    private static func finish(timedOut: Bool, superseded: Bool = false) {
        guard let p = pending else { return }
        pending = nil
        func ms(_ t: Double?) -> Any {
            guard let t else { return NSNull() }
            return Int(((t - p.tap) * 1000).rounded())
        }
        var e: [String: Any] = ["t": "nav", "route": p.route, "from": p.from, "tap_to_call_ms": Int(((p.start - p.tap) * 1000).rounded()),
                                "frame_ms": ms(p.frame), "appear_ms": ms(p.appear),
                                "content_ms": reportsContent(p.route) ? ms(p.content) : ms(p.frame)]
        if timedOut { e["timeout"] = true }
        if superseded { e["superseded"] = true }
        PerfRecorder.shared.add(e)
    }
}

// MARK: - Hitches (CADisplayLink only while touching / flinging / navigating)

@MainActor
final class FrameWatch: NSObject {
    static let shared = FrameWatch()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var until: CFTimeInterval = 0
    private var transitionUntil: CFTimeInterval = 0
    var touchKind = "scroll"
    private var key = ""
    private var agg = PerfRecorder.HitchAgg()

    func touching() { until = .greatestFiniteMagnitude; ensure() }
    func released() { until = CACurrentMediaTime() + 1.5 }
    func transition() { let t = CACurrentMediaTime() + 0.9; transitionUntil = t; until = max(until, t); ensure() }

    private func ensure() {
        guard PerfHooks.on, link == nil else { return }
        let l = CADisplayLink(target: self, selector: #selector(tick(_:)))
        l.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        l.add(to: .main, forMode: .common)
        link = l; last = 0
    }

    @objc private func tick(_ l: CADisplayLink) {
        let now = l.timestamp
        let k = PerfRecorder.shared.currentRoute + "|" + (now < transitionUntil ? "transition" : touchKind)
        if k != key { commit(); key = k }
        let expected = l.targetTimestamp - l.timestamp > 0.001 ? l.targetTimestamp - l.timestamp : 1.0 / 120
        if last > 0 {
            let dt = now - last
            agg.durMs += dt * 1000
            if dt > expected * 1.5 {
                agg.hitches += 1
                agg.dropped += max(1, Int((dt / expected).rounded()) - 1)
                agg.hitchMs += (dt - expected) * 1000
            }
            agg.worst = max(agg.worst, dt * 1000)
        }
        agg.frames += 1
        agg.hz = max(agg.hz, Int((1 / expected).rounded()))
        last = now
        if CACurrentMediaTime() > until { l.invalidate(); link = nil; commit() }
    }

    private func commit() {
        if agg.frames > 1, !key.isEmpty { PerfRecorder.shared.hitches(key, agg) }
        agg = PerfRecorder.HitchAgg()
        last = 0
    }
}

// MARK: - Touches (last user action + tap time + what drives the display link)

@MainActor
enum PerfTouch {
    static var lastTouchUp: CFTimeInterval = 0
    private static var installed = Set<ObjectIdentifier>()
    private static var token: NSObjectProtocol?

    static func installWhenWindowAppears() {
        token = NotificationCenter.default.addObserver(forName: UIWindow.didBecomeKeyNotification, object: nil, queue: .main) { n in
            MainActor.assumeIsolated { if let w = n.object as? UIWindow { install(on: w) } }
        }
        for s in UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }) { for w in s.windows where w.isKeyWindow { install(on: w) } }
    }

    private static func install(on w: UIWindow) {
        let id = ObjectIdentifier(w)
        guard !installed.contains(id) else { return }
        installed.insert(id)
        let g = PerfTouchObserver(target: nil, action: nil)
        g.cancelsTouchesInView = false; g.delaysTouchesBegan = false; g.delaysTouchesEnded = false
        g.delegate = g
        w.addGestureRecognizer(g)
    }
}

/// Never recognises, never delays or cancels a touch: it only watches.
final class PerfTouchObserver: UIGestureRecognizer, UIGestureRecognizerDelegate {
    private var origin: CGPoint = .zero
    private var moved = false
    private var horizontal = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first, numberOfTouches <= 1 { origin = t.location(in: view); moved = false; horizontal = false }
        MainActor.assumeIsolated { FrameWatch.shared.touchKind = "touch"; FrameWatch.shared.touching() }
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard !moved, let t = touches.first else { return }
        let p = t.location(in: view)
        let dx = abs(p.x - origin.x), dy = abs(p.y - origin.y)
        if max(dx, dy) > 10 {
            moved = true; horizontal = dx > dy
            let kind = horizontal ? "swipe" : "scroll"
            MainActor.assumeIsolated {
                let r = PerfRecorder.shared.currentRoute
                FrameWatch.shared.touchKind = horizontal && r.hasPrefix("game") ? "page" : kind
                PerfRecorder.shared.action(kind)
            }
        }
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { end(touches) }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { end(touches) }

    private func end(_ touches: Set<UITouch>) {
        let p = touches.first?.location(in: view) ?? origin
        let wasMove = moved, h = horizontal
        MainActor.assumeIsolated {
            PerfTouch.lastTouchUp = CACurrentMediaTime()
            if !wasMove { PerfRecorder.shared.action("tap \(Int(p.x)),\(Int(p.y))"); FrameWatch.shared.touchKind = "tap" }
            else { PerfRecorder.shared.action(h ? "swipe end" : "scroll end") }
            FrameWatch.shared.released()
        }
        state = .failed
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool { true }
}

// MARK: - Main-thread hang watchdog

final class HangWatchdog: @unchecked Sendable {
    static let shared = HangWatchdog()
    private let lock = NSLock()
    private var pingAt: Double = 0
    private var outstanding = false
    private var gen = 0
    private var samples: [[String]] = []
    private var startRoute = "", startAction = "", startAge = 0
    private var thread: Thread?

    func start() {
        guard thread == nil else { return }
        let t = Thread { [weak self] in self?.loop() }
        t.name = "i20.perf.watchdog"
        t.qualityOfService = .userInitiated
        t.stackSize = 256 * 1024
        thread = t
        t.start()
    }

    /// App went to / came back from the background: the open ping is void (suspension is not a hang).
    func reset() { lock.lock(); gen += 1; outstanding = false; samples = []; lock.unlock() }

    private func loop() {
        while true {
            Thread.sleep(forTimeInterval: 0.05)
            lock.lock()
            let isActive = PerfRecorder.shared.active
            if !isActive { outstanding = false; lock.unlock(); continue }
            if !outstanding {
                outstanding = true
                let t0 = CACurrentMediaTime(); pingAt = t0
                let g = gen
                samples = []
                lock.unlock()
                DispatchQueue.main.async { self.ack(t0, gen: g) }
                continue
            }
            let blocked = CACurrentMediaTime() - pingAt
            let n = samples.count
            lock.unlock()
            lock.lock(); let needStart = blocked > 0.1 && startRoute.isEmpty; lock.unlock()
            if needStart {
                let (r, a, age) = PerfRecorder.shared.snapshot()
                lock.lock(); startRoute = r; startAction = a; startAge = age; lock.unlock()
            }
            // Build 17: build 16's device hangs were 100–270 ms and its one sample at > 250 ms never landed. Now up to
            // five samples: at > 110, 180, 300, 600 ms and 1.2 s while main stays stuck.
            let marks: [Double] = [0.11, 0.18, 0.30, 0.60, 1.2]
            if n < marks.count, blocked > marks[n] {
                let frames = MainStack.sample()
                if !frames.isEmpty {
                    let sym = MainStack.symbolicate(frames)
                    lock.lock(); samples.append(sym); lock.unlock()
                }
            }
        }
    }

    private func ack(_ t0: Double, gen g: Int) {
        let ms = (CACurrentMediaTime() - t0) * 1000
        lock.lock()
        guard g == gen else { lock.unlock(); return }
        outstanding = false
        let stacks = samples, route = startRoute, action = startAction, age = startAge
        samples = []; startRoute = ""; startAction = ""; startAge = 0
        lock.unlock()
        // Pings land every 50 ms; anything above 100 ms is the main thread busy (> 30 s: suspension, not a hang).
        guard ms > 100, ms < 30_000 else { return }
        var e: [String: Any] = ["t": "hang", "ms": Int(ms.rounded()), "route": route.isEmpty ? PerfRecorder.shared.currentRoute : route,
                                "action": action, "action_age_ms": age, "at": ISO8601DateFormatter().string(from: Date())]
        if !stacks.isEmpty { e["stacks"] = stacks }
        PerfRecorder.shared.add(e)
    }
}

// MARK: - Main-thread stack sampler (arm64 frame-pointer walk while main is suspended; no allocation while suspended)

enum MainStack {
    nonisolated(unsafe) private static var mainPort: thread_t = 0
    private static let maxFrames = 96
    private static let buf = UnsafeMutablePointer<UInt>.allocate(capacity: maxFrames)
    /// arm_thread_state64_t: x0–x28, fp, lr, sp, pc, cpsr + pad = 34 × 64 bit.
    private static let state = UnsafeMutablePointer<UInt64>.allocate(capacity: 34)
    private static let pair = UnsafeMutablePointer<UInt>.allocate(capacity: 2)

    static func captureMainPort() { if Thread.isMainThread { mainPort = mach_thread_self() } }

    /// Raw return addresses (PAC bits stripped). Called on the watchdog thread only.
    static func sample() -> [UInt] {
        #if arch(arm64)
        guard mainPort != 0 else { return [] }
        let mask: UInt = 0x0000_000F_FFFF_FFFF
        var n = 0
        guard thread_suspend(mainPort) == KERN_SUCCESS else { return [] }
        var count = mach_msg_type_number_t(68)
        let kr = state.withMemoryRebound(to: natural_t.self, capacity: 68) { thread_get_state(mainPort, thread_state_flavor_t(6)   /* ARM_THREAD_STATE64 */, $0, &count) }
        if kr == KERN_SUCCESS {
            buf[0] = UInt(state[32]) & mask; n = 1          // pc
            buf[1] = UInt(state[30]) & mask; n = 2          // lr
            var fp = UInt(state[29])
            while fp != 0, n < maxFrames {
                var got: vm_size_t = 0
                let r = vm_read_overwrite(mach_task_self_, vm_address_t(fp), vm_size_t(16), vm_address_t(UInt(bitPattern: pair)), &got)
                if r != KERN_SUCCESS || got != 16 { break }
                let next = pair[0], ret = pair[1] & mask
                if ret == 0 { break }
                buf[n] = ret; n += 1
                if next <= fp { break }
                fp = next
            }
        }
        thread_resume(mainPort)
        var out: [UInt] = []
        out.reserveCapacity(n)
        for i in 0..<n { out.append(buf[i]) }
        return out
        #else
        return []
        #endif
    }

    /// "Image`symbol + off" from the loaded images (system frameworks keep their exported names; our own code
    /// becomes "I20Sport+0xOFFSET", symbolicated later against the build's dSYM and the image uuid in the batch).
    static func symbolicate(_ frames: [UInt]) -> [String] {
        frames.prefix(maxFrames).map { a in
            var i = Dl_info()
            guard dladdr(UnsafeRawPointer(bitPattern: a), &i) != 0, let fb = i.dli_fbase else { return String(format: "0x%lx", a) }
            let image = i.dli_fname.map { String(cString: $0).split(separator: "/").last.map(String.init) ?? "?" } ?? "?"
            let off = a - UInt(bitPattern: fb)
            if let s = i.dli_sname, let sa = i.dli_saddr {
                if image == "I20Sport" { return "\(image)+0x\(String(off, radix: 16)) \(String(cString: s))" }
                return "\(image)`\(String(cString: s))+\(a - UInt(bitPattern: sa))"
            }
            return "\(image)+0x\(String(off, radix: 16))"
        }
    }

    static func mainImageUUID() -> String {
        guard let h = _dyld_get_image_header(0) else { return "" }
        var p = UnsafeRawPointer(h).advanced(by: MemoryLayout<mach_header_64>.size)
        for _ in 0..<h.pointee.ncmds {
            let lc = p.assumingMemoryBound(to: load_command.self).pointee
            if lc.cmd == UInt32(LC_UUID) {
                let u = p.assumingMemoryBound(to: uuid_command.self).pointee.uuid
                return UUID(uuid: u).uuidString
            }
            p = p.advanced(by: Int(lc.cmdsize))
        }
        return ""
    }
}
