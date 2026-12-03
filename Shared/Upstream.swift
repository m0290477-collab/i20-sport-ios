import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Build 15 (owner: "the app talks only to our server"): every request to an outside feed or picture host goes
/// through the i20 relay (`/x/u?url=…`), which fetches it once, caches it (JSON in memory, pictures on disk) and
/// answers gzip + ETag. Only when the relay cannot be reached does the request go to the original host — a silent
/// safety net, after which the relay is skipped for a minute.
public enum Upstream {
    static var proxy: String { RelayHost.base + "x/u?url=" }
    static let hosts: Set<String> = ["a.espncdn.com", "site.api.espn.com", "site.web.api.espn.com", "sports.core.api.espn.com",
                                     "images.fotmob.com", "apigw.fotmob.com", "thumb.wikimedia.org", "upload.wikimedia.org",
                                     "commons.wikimedia.org", "en.wikipedia.org", "ar.wikipedia.org", "www.wikidata.org", "crests.football-data.org",
                                     "statsapi.mlb.com", "api-web.nhle.com", "api.nhle.com", "api.open-meteo.com", "geocoding-api.open-meteo.com"]
    /// Debug / perf A/B: `-norelayfast YES` goes to the original hosts.
    static let enabled: Bool = !UserDefaults.standard.bool(forKey: "norelayfast")

    actor Gate {
        private var downUntil = Date.distantPast
        func usable() -> Bool { Date() >= downUntil }
        // Build 29 (owner: everything slow): a relay that failed is skipped for 5 minutes (was 1), so a slow or
        // cold relay does not charge its timeout again on every screen.
        func fail() { downUntil = Date().addingTimeInterval(300) }
    }
    /// Build 29: how long a data request waits on the relay before the original host is asked (was 8 s).
    static let relayTimeout: TimeInterval = 3
    /// Build 29: pictures ask the original host too when the relay has not answered within this time (race; the
    /// first good answer wins, the other request is cancelled).
    static let hedgeAfter: Double = 1.0
    static let gate = Gate()

    /// The relay address for `url`, or nil when the host is not one the relay serves.
    public static func relayed(_ url: URL) -> URL? {
        guard enabled, url.scheme == "https", let h = url.host, hosts.contains(h),
              let q = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) else { return nil }
        return URL(string: proxy + q)
    }

    /// `hedge`: pictures — the relay and, after `hedgeAfter`, the original host race; the first good answer wins.
    public static func data(for req: URLRequest, session: URLSession = .shared, hedge: Bool = false) async throws -> (Data, URLResponse) {
        // Build 45: feeds whose terms forbid commercial use are never contacted (no relay pass-through, no direct call).
        if LegalData.blocked(req.url) { throw URLError(.cannotConnectToHost) }
        if hedge, let u = req.url, let r = relayed(u), await gate.usable() {
            if let res = await raced(req, relay: r, session: session) { return res }
            throw URLError(.cannotLoadFromNetwork)   // both were asked already
        }
        if let u = req.url, let r = relayed(u), await gate.usable() {
            var rr = req
            rr.url = r
            rr.timeoutInterval = min(req.timeoutInterval, relayTimeout)
            let t0 = PerfHooks.now()
            let res = try? await session.data(for: rr)
            PerfHooks.net(u, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
            if let (d, resp) = res, let h = resp as? HTTPURLResponse {
                // Only 2xx / 304 from the relay is an answer. Build 29 (relay audit): any other status (5xx / 502 /
                // 504, the relay's own 404, …) goes to the original host at once and trips the gate. A 4xx the relay
                // marks as the original host's own (X-Up) and a 429 are re-asked directly without tripping the gate,
                // so a real "not found" (a missing crest) does not switch the relay off for everyone.
                if (200..<300).contains(h.statusCode) || h.statusCode == 304 { return (d, resp) }
                if h.statusCode == 429 || Self.upstreamRefusal(h) { return try await direct(req, session) }
            }
            await gate.fail()
        }
        return try await direct(req, session)
    }

    /// A relay answer that is final: 2xx / 304 only (build 29: any other status falls back to the original host).
    private static func relayAnswer(_ res: (Data, URLResponse)?) -> (Data, URLResponse)? {
        guard let (d, resp) = res, let h = resp as? HTTPURLResponse else { return nil }
        if (200..<300).contains(h.statusCode) || h.statusCode == 304 { return (d, resp) }
        return nil
    }
    /// The original host's own 4xx passed through by the relay (`X-Up`): not a relay fault.
    static func upstreamRefusal(_ h: HTTPURLResponse) -> Bool {
        h.value(forHTTPHeaderField: "X-Up") != nil && (400..<500).contains(h.statusCode) && h.statusCode != 429
    }

    /// Build 29: relay first; the original host joins after `hedgeAfter` (or at once when the relay fails sooner).
    /// Nil when neither gave an answer (the caller then asks the original host once more, as before).
    private static func raced(_ req: URLRequest, relay r: URL, session: URLSession) async -> (Data, URLResponse)? {
        var rr = req
        rr.url = r
        rr.timeoutInterval = min(req.timeoutInterval, 6)
        let wait = UInt64(hedgeAfter * 1_000_000_000)
        return await withTaskGroup(of: (Bool, (Data, URLResponse)?).self, returning: (Data, URLResponse)?.self) { g in
            g.addTask {
                let t0 = PerfHooks.now()
                let res = try? await session.data(for: rr)
                PerfHooks.net(req.url, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
                if let a = relayAnswer(res) { return (true, a) }
                // Not an answer: the original host is asked now (no wait for the hedge), the gate trips unless it was
                // the original host's own refusal.
                if let h = res?.1 as? HTTPURLResponse, h.statusCode == 429 || upstreamRefusal(h) {} else { await gate.fail() }
                guard let d = try? await direct(req, session), let h = d.1 as? HTTPURLResponse, h.statusCode < 400 else { return (true, nil) }
                return (false, d)
            }
            g.addTask {
                try? await Task.sleep(nanoseconds: wait)
                if Task.isCancelled { return (false, nil) }
                guard let res = try? await direct(req, session), let h = res.1 as? HTTPURLResponse, h.statusCode < 400 else { return (false, nil) }
                return (false, res)
            }
            var relayDone = false
            var directDone = false
            while let (isRelay, res) = await g.next() {
                if let res { g.cancelAll(); return res }
                if isRelay { relayDone = true } else { directDone = true }
                if relayDone && directDone { break }
            }
            return nil
        }
    }

    /// The original host (relay down, or a host the relay does not serve). Build 16: timed for the perf recorder.
    private static func direct(_ req: URLRequest, _ session: URLSession) async throws -> (Data, URLResponse) {
        guard PerfHooks.on else { return try await session.data(for: req) }
        let t0 = PerfHooks.now()
        do {
            let (d, r) = try await session.data(for: req)
            PerfHooks.net(req.url, via: relayed(req.url ?? URL(fileURLWithPath: "/")) == nil ? "direct" : "fallback", status: (r as? HTTPURLResponse)?.statusCode ?? -1, bytes: d.count, since: t0)
            return (d, r)
        } catch {
            PerfHooks.net(req.url, via: "direct-fail", status: -1, bytes: 0, since: t0)
            throw error
        }
    }

    public static func data(from url: URL, session: URLSession = .shared) async throws -> (Data, URLResponse) {
        try await data(for: URLRequest(url: url), session: session)
    }
}
