import Foundation

/// Player photo chain for soccer: FotMob public image → ESPN headshot → numbered dot (drawn by the view).
/// FotMob ids are found by name through its public search suggest endpoint (no key) and remembered
/// on disk, so each player is looked up once. Verified 2026-11-28:
///   https://apigw.fotmob.com/searchapi/suggest?term=Mbappe&lang=en  → "Kylian Mbappé|701154"
///   https://images.fotmob.com/image_resources/playerimages/701154.png → 200 image/png
actor PlayerPhotos {
    static let shared = PlayerPhotos()

    private var ids: [String: String] = [:]          // normalised name -> fotmob id ("" = not found)
    private var pending: [String: Task<String?, Never>] = [:]
    private let store = AppGroup.defaults
    private let key = "i20.fotmobIds.v1"

    init() {
        if let d = store.dictionary(forKey: key) as? [String: String] { ids = d }
    }

    private func norm(_ s: String) -> String {
        s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased()
    }

    func urls(name: String, espn: URL?) async -> [URL] {
        var out: [URL] = []
        if let id = await fotmobId(name), let u = URL(string: "https://images.fotmob.com/image_resources/playerimages/\(id).png") {
            out.append(u)
        }
        if let espn { out.append(espn) }
        return out
    }

    private func fotmobId(_ name: String) async -> String? {
        let n = norm(name)
        if let v = ids[n] { return v.isEmpty ? nil : v }
        if let t = pending[n] { return await t.value }
        let t = Task<String?, Never> {
            var c = URLComponents(string: "https://apigw.fotmob.com/searchapi/suggest")!
            c.queryItems = [URLQueryItem(name: "term", value: name), URLQueryItem(name: "lang", value: "en")]
            guard let url = c.url, let (data, _) = try? await URLSession.shared.data(from: url),
                  let j = try? J(data: data) else { return nil }
            let first = j["squadMemberSuggest"][0]["options"][0]
            return first["payload"]["id"].string ?? first["text"].string?.split(separator: "|").last.map(String.init)
        }
        pending[n] = t
        let id = await t.value
        pending[n] = nil
        ids[n] = id ?? ""
        store.set(ids, forKey: key)
        return id
    }
}
