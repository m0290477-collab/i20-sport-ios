import SwiftUI
import UIKit
import Darwin

#if DEBUG
/// Build 25c speed table (debug only, `-speed YES`): one launch straight onto a screen (`-screen …`), printed as
/// `PERF speed_<key>=<value>` lines on stdout (the screens workflow saves stdout per launch, SHOTS=31):
///   speed_first_frame_ms   process start → first committed frame of the root view
///   speed_content_ms       process start → the screen's first real content (its own content signal: games on
///                          Home / league pages, the match on a game page, the club on a team page; otherwise the
///                          first moment the app's requests went quiet for 600 ms after one answered)
///   speed_scroll_fps_avg / speed_scroll_fps_min   a 2 s programmatic scroll of the screen's main list (down ~3
///                          screens, CADisplayLink frame times; min = the worst 250 ms window)
///   speed_mem_peak_mb      phys_footprint peak over the first 13 s (sampled every 100 ms)
///   speed_req / speed_kb   requests the app timed itself (relay / upstream / media; images are counted by the host
///                          from CFNetwork's own log) — informational
@MainActor
enum SpeedProbe {
    static let on = UserDefaults.standard.bool(forKey: "speed")
    private static var started = false
    private static var contentAt: Double?
    private static var peak = 0
    private static var lastNet = CACurrentMediaTime()
    private static var answered = 0
    nonisolated(unsafe) private static var req = 0
    nonisolated(unsafe) private static var bytes = 0
    nonisolated private static let lock = NSLock()

    static func say(_ k: String, _ v: Any) { print("PERF speed_\(k)=\(v)"); fflush(stdout) }

    /// Called from the root view's first appearance.
    static func firstFrame() {
        guard on, !started else { return }
        started = true
        PerfHooks.on = true
        let prev = PerfHooks.netSink
        PerfHooks.netSink = { url, via, status, b, ms in
            lock.lock(); req += 1; bytes += b; lock.unlock()
            Task { @MainActor in SpeedProbe.lastNet = CACurrentMediaTime(); if status >= 200 && status < 400 { SpeedProbe.answered += 1 } }
            prev?(url, via, status, b, ms)
        }
        DispatchQueue.main.async {
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { say("first_frame_ms", Int(PerfProbe.processStartMs().rounded())) } }
            CATransaction.commit()
        }
        Task { @MainActor in
            let t0 = CACurrentMediaTime()
            var scrolled = false
            while CACurrentMediaTime() - t0 < 13 {
                peak = max(peak, PerfRecorder.footprintMB())
                let el = CACurrentMediaTime() - t0
                // fallback content signal: one answer in and 600 ms without a new request
                if contentAt == nil, el > 1, answered > 0, CACurrentMediaTime() - lastNet > 0.6 { mark("quiet") }
                if contentAt == nil, el > 9 { mark("none") }
                if !scrolled, let c = contentAt, CACurrentMediaTime() - c > 1.5 || el > 9.5 {
                    scrolled = true
                    Task { @MainActor in await scroll() }
                }
                try? await Task.sleep(for: .milliseconds(100))
            }
            say("mem_peak_mb", peak)
            lock.lock(); let r = req, b = bytes; lock.unlock()
            say("req", r); say("kb", b / 1024)
            say("done", 1)
        }
    }

    /// A screen reported its first content (PerfNav.content).
    static func content(_ route: String) {
        guard on, contentAt == nil else { return }
        DispatchQueue.main.async {
            CATransaction.begin()
            CATransaction.setCompletionBlock { MainActor.assumeIsolated { mark(route) } }
            CATransaction.commit()
        }
    }
    private static func mark(_ how: String) {
        guard contentAt == nil else { return }
        contentAt = CACurrentMediaTime()
        say("content_ms", Int(PerfProbe.processStartMs().rounded()))
        say("content_via", how)
    }

    /// The largest visible vertical scroll view of the key window (the screen's main list).
    private static func mainScroll() -> UIScrollView? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let w = scenes.flatMap(\.windows).first(where: \.isKeyWindow) else { return nil }
        var best: UIScrollView?; var area: CGFloat = 0
        func walk(_ v: UIView) {
            if let s = v as? UIScrollView, !s.isHidden, s.window != nil, s.contentSize.height > s.bounds.height + 40 {
                let r = s.convert(s.bounds, to: w).intersection(w.bounds)
                let a = r.isNull ? 0 : r.width * r.height
                if a > area { area = a; best = s }
            }
            for c in v.subviews { walk(c) }
        }
        walk(w)
        return best
    }

    private final class Ticker: NSObject {
        var stamps: [CFTimeInterval] = []
        var step: (() -> Void)?
        @objc func tick(_ l: CADisplayLink) { stamps.append(l.timestamp); step?() }
    }

    static func scroll() async {
        guard let s = mainScroll() else { say("scroll_fps_avg", -1); say("scroll_fps_min", -1); return }
        let start = s.contentOffset.y
        let maxY = max(start, s.contentSize.height - s.bounds.height + s.adjustedContentInset.bottom)
        let dist = min(maxY - start, s.bounds.height * 3)
        guard dist > 40 else { say("scroll_fps_avg", -1); say("scroll_fps_min", -1); return }
        let t = Ticker(); let dur = 2.0
        let t0 = CACurrentMediaTime()
        t.step = { [weak s] in
            guard let s else { return }
            let p = min(1, (CACurrentMediaTime() - t0) / dur)
            let e = p < 0.5 ? 2 * p * p : 1 - pow(-2 * p + 2, 2) / 2
            s.setContentOffset(CGPoint(x: s.contentOffset.x, y: start + dist * e), animated: false)
        }
        let link = CADisplayLink(target: t, selector: #selector(Ticker.tick(_:)))
        link.add(to: .main, forMode: .common)
        try? await Task.sleep(for: .seconds(dur + 0.1))
        link.invalidate()
        let st = t.stamps
        guard st.count > 2, let a = st.first, let b = st.last, b > a else { say("scroll_fps_avg", -1); say("scroll_fps_min", -1); return }
        let avg = Double(st.count - 1) / (b - a)
        var minFps = avg
        var w = a
        while w + 0.25 <= b {
            let n = st.filter { $0 > w && $0 <= w + 0.25 }.count
            minFps = min(minFps, Double(n) / 0.25)
            w += 0.05
        }
        say("scroll_fps_avg", Int(avg.rounded())); say("scroll_fps_min", Int(minFps.rounded()))
        say("scroll_pt", Int(dist.rounded()))
    }
}
#endif
