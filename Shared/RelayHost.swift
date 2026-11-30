import Foundation

/// Build 20 (owner 11:46): our relay lives at https://i24i.com/srv/ (primary) and https://srv.irqus.com/i20/
/// (silent fallback, same paths). The primary is used only after a /health probe answers, and any network error or
/// timeout on it switches everything to the fallback for 10 minutes. Direct sources stay the last resort as before.
public enum RelayHost {
    public static let primary = "https://i24i.com/srv/"
    public static let fallback = "https://srv.irqus.com/i20/"
    private static let lock = NSLock()
    nonisolated(unsafe) private static var primaryOK = false
    nonisolated(unsafe) private static var downUntil = Date.distantPast

    /// The base every relay URL is built on right now (trailing slash).
    public static var base: String {
        lock.lock(); defer { lock.unlock() }
        return primaryOK && Date() > downUntil ? primary : fallback
    }
    public static var usingPrimary: Bool { base == primary }

    /// A URL string written against the fallback base, moved to the base in use.
    public static func r(_ s: String) -> String {
        let b = base
        return b == fallback ? s : s.replacingOccurrences(of: fallback, with: b)
    }

    /// The same URL on the fallback host (for one retry after the primary failed).
    public static func onFallback(_ u: URL) -> URL? {
        let s = u.absoluteString
        guard s.hasPrefix(primary) else { return nil }
        return URL(string: fallback + s.dropFirst(primary.count))
    }

    /// A request to the primary failed (error / timeout / 5xx): fall back for 10 minutes.
    public static func failed(_ u: URL?) {
        guard let u, u.absoluteString.hasPrefix(primary) else { return }
        lock.lock(); downUntil = Date().addingTimeInterval(600); lock.unlock()
    }

    /// At launch / foreground: try the primary's health check (3 s); until it answers, the fallback is used.
    public static func probe() async {
        guard let u = URL(string: primary + "health") else { return }
        var req = URLRequest(url: u); req.timeoutInterval = 3
        let ok = ((try? await URLSession.shared.data(for: req))?.1 as? HTTPURLResponse)?.statusCode == 200
        setPrimary(ok)
    }
    private static func setPrimary(_ ok: Bool) {
        lock.lock(); primaryOK = ok; if ok { downUntil = .distantPast }; lock.unlock()
    }
}
