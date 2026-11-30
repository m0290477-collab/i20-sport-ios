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
                                     "commons.wikimedia.org", "en.wikipedia.org", "ar.wikipedia.org", "www.wikidata.org",
                                     "statsapi.mlb.com", "api-web.nhle.com", "api.open-meteo.com", "geocoding-api.open-meteo.com"]
    /// Debug / perf A/B: `-norelayfast YES` goes to the original hosts.
    static let enabled: Bool = !UserDefaults.standard.bool(forKey: "norelayfast")

    actor Gate {
        private var downUntil = Date.distantPast
        func usable() -> Bool { Date() >= downUntil }
        func fail() { downUntil = Date().addingTimeInterval(60) }
    }
    static let gate = Gate()

    /// The relay address for `url`, or nil when the host is not one the relay serves.
    public static func relayed(_ url: URL) -> URL? {
        guard enabled, url.scheme == "https", let h = url.host, hosts.contains(h),
              let q = url.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics.union(CharacterSet(charactersIn: "-._~"))) else { return nil }
        return URL(string: proxy + q)
    }

    public static func data(for req: URLRequest, session: URLSession = .shared) async throws -> (Data, URLResponse) {
        if let u = req.url, let r = relayed(u), await gate.usable() {
            var rr = req
            rr.url = r
            rr.timeoutInterval = min(req.timeoutInterval, 8)
            let t0 = PerfHooks.now()
            let res = try? await session.data(for: rr)
            PerfHooks.net(u, via: "relay", status: (res?.1 as? HTTPURLResponse)?.statusCode ?? -1, bytes: res?.0.count ?? 0, since: t0)
            if let (d, resp) = res, let h = resp as? HTTPURLResponse {
                // 2xx / 304, or the original host's own refusal (404 …): that is the answer.
                if (200..<300).contains(h.statusCode) || h.statusCode == 304 { return (d, resp) }
                if h.value(forHTTPHeaderField: "X-Up") != nil { return (d, resp) }
                if h.statusCode == 429 { return try await direct(req, session) }   // busy for this one request only
            }
            await gate.fail()
        }
        return try await direct(req, session)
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
