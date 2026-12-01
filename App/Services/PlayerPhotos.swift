import Foundation

/// Player photo chain for soccer: FotMob public image → ESPN headshot → numbered dot (drawn by the view).
/// FotMob ids are found by name through its public search suggest endpoint (no key) and remembered
/// on disk, so each player is looked up once. Verified 2026-11-28:
///   https://apigw.fotmob.com/searchapi/suggest?term=Mbappe&lang=en  → "Kylian Mbappé|701154"
///   https://images.fotmob.com/image_resources/playerimages/701154.png → 200 image/png
actor PlayerPhotos {
    static let shared = PlayerPhotos()

    private var ids: [String: String] = [:]          // normalised name -> fotmob id ("~<epoch>" = not found then)
    private var pending: [String: Task<String??, Never>] = [:]
    private let store = AppGroup.defaults
    /// v2 (build 9): v1 remembered "not found" for ever, also after a failed request, so scorers stayed initials.
    private let key = "i20.fotmobIds.v2"

    init() {
        store.removeObject(forKey: "i20.fotmobIds.v1")
        if let d = store.dictionary(forKey: key) as? [String: String] { ids = d }
    }

    /// App update: forget every "not found" (data sources and matching improve between versions).
    func dropMisses() {
        ids = ids.filter { !$0.value.hasPrefix("~") && !$0.value.isEmpty }
        store.set(ids, forKey: key)
    }

    private func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    /// Build 29 (owner: photos show initials, then load): the last answer per player, readable synchronously, so a
    /// row that appears again starts with its photo URLs in the first frame (no empty → initials frame).
    nonisolated(unsafe) private static var known: [String: [URL]] = [:]
    /// Perf-rocket2: first-seen order for `known` (same pattern as PlayerPageCache), so the 2,000 cap
    /// trims the stalest answers instead of wiping every resolved photo at once.
    nonisolated(unsafe) private static var knownOrder: [String] = []
    private static let knownLock = NSLock()
    nonisolated static func knownURLs(name: String, espn: URL?) -> [URL] {
        knownLock.lock(); defer { knownLock.unlock() }
        return known[name + "|" + (espn?.absoluteString ?? "")] ?? []
    }

    func urls(name: String, espn: URL?, team: String? = nil) async -> [URL] {
        let out = await resolve(name: name, espn: espn, team: team)
        Self.knownLock.lock()
        let key = name + "|" + (espn?.absoluteString ?? "")
        if Self.known[key] == nil { Self.knownOrder.append(key) }
        Self.known[key] = out
        while Self.known.count > 2000, let old = Self.knownOrder.first, old != key {
            Self.knownOrder.removeFirst()
            Self.known[old] = nil
        }
        Self.knownLock.unlock()
        return out
    }

    private func resolve(name: String, espn: URL?, team: String?) async -> [URL] {
        var out: [URL] = []
        // Build 9: the on-device player index (name + club) answers first, without any request.
        if let p = await MainActor.run(body: { SearchIndex.shared.player(named: name, team: team) }), let u = p.photoURL { out.append(u) }
        if out.isEmpty, let id = await fotmobId(name), let u = URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") {
            out.append(u)
        }
        if let espn { out.append(espn) }
        return out
    }

    private func fotmobId(_ name: String) async -> String? {
        let n = norm(name)
        if let v = ids[n] {
            if !v.hasPrefix("~"), !v.isEmpty { return v }
            // A miss is retried after 3 days.
            if let t = Double(v.dropFirst()), Date().timeIntervalSince1970 - t < 3 * 86400 { return nil }
        }
        if let t = pending[n] { return (await t.value) ?? nil }
        let t = Task<String??, Never> {
            var c = URLComponents(string: "https://apigw.fotmob.com/searchapi/suggest")!
            c.queryItems = [URLQueryItem(name: "term", value: name), URLQueryItem(name: "lang", value: "en")]
            guard let url = c.url else { return nil }
            var req = URLRequest(url: url); req.timeoutInterval = 6
            // A failed request is "unknown" (outer nil): not remembered. A real empty answer is a miss.
            guard let (data, r) = try? await Upstream.data(for: req), (r as? HTTPURLResponse)?.statusCode == 200,
                  let j = try? J(data: data) else { return nil }
            let first = j["squadMemberSuggest"][0]["options"][0]
            return .some(first["payload"]["id"].string ?? first["text"].string?.split(separator: "|").last.map(String.init))
        }
        pending[n] = t
        let answer = await t.value
        pending[n] = nil
        guard let found = answer else { return nil }
        ids[n] = found ?? "~\(Int(Date().timeIntervalSince1970))"
        store.set(ids, forKey: key)
        return found
    }
}
