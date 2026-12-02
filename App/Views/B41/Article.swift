import SwiftUI

// Build 41 (owner, recording rec5: a news alert opened Home, then the publisher's site in the in-app browser — a black
// page for a second, then the article): every story opens HERE, our own article page. One shared page for every
// news card in the app (NewsCard rows: News screen, team / player / game pages) and for news notification taps.
// Shows only real data: the picture, headline, source and time the feed gave, the feed's own summary (the relay adds
// the article page's own og:description when the feed's summary is short), then related stories for the same
// team / league. "Full story" keeps the old in-app browser one tap away (nothing removed).

struct ArticleRef: Hashable {
    let news: MediaNews
    /// Context for related stories: the list the story came from (league + team / player names + endpoint).
    let leagueKey: String
    let names: [String]
    var path: String = "x/news"
}

@MainActor
enum ArticleNav {
    /// A news alert's story waiting for the UI (cold launch: the tap arrives before the first frame).
    static var pending: ArticleRef?

    /// Opens the page straight away, with no slide (a notification tap lands on the story, not on Home first).
    static func show(_ ref: ArticleRef, router: Router) {
        var t = Transaction(); t.disablesAnimations = true
        withTransaction(t) {
            if router.showMenu { router.showMenu = false }
            router.push(ref)
        }
    }
}

/// The relay's copy of one story (/x/article?u=): the feed's fields + the longer of feed summary / og:description.
@MainActor
@Observable
final class ArticleStore {
    static let shared = ArticleStore()
    private(set) var full: [String: MediaNews] = [:]
    @ObservationIgnored private var asked = Set<String>()

    func load(_ n: MediaNews) async {
        let k = n.id
        guard full[k] == nil, asked.insert(k).inserted else { return }
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        guard let q = n.link.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed) else { return }
        for base in [RelayHost.primary, RelayHost.fallback] {
            guard let url = URL(string: base + "x/article?u=" + q) else { continue }
            var req = URLRequest(url: url); req.timeoutInterval = 7
            guard let (d, r) = await Deadline.data(req, within: 7.5), let h = r as? HTTPURLResponse else { if Task.isCancelled { return }; continue }
            if h.statusCode == 404 { asked.remove(k); return }   // not one of our lists' stories (yet): keep what we have
            guard h.statusCode == 200, let j = await RelayClient.parseOffMain(d) else { continue }
            let desc = j["desc"].string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let thumb = j["thumb"].url
            let iso = ISO8601DateFormatter(); iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            let pub = j["published"].string.flatMap { iso.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
            let title = j["title"].string ?? ""
            full[k] = MediaNews(title: n.title.isEmpty ? title : n.title, source: n.source.isEmpty ? (j["source"].string ?? "") : n.source,
                                link: n.link, published: n.published ?? pub, thumb: n.thumb ?? thumb,
                                summary: desc.count > (n.summary?.count ?? 0) ? desc : n.summary)
            return
        }
        asked.remove(k)
    }
}

struct ArticlePage: View {
    let ref: ArticleRef
    @State private var store = ArticleStore.shared
    @State private var hero: UIImage?
    @State private var heroFailed = false

    private var story: MediaNews { store.full[ref.news.id] ?? ref.news }

    var body: some View {
        let n = story
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                heroView(n)
                VStack(alignment: .leading, spacing: 10) {
                    if !n.title.isEmpty {
                        Text(n.title).font(.rounded(23, .heavy)).foregroundStyle(DS.pearl)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    }
                    HStack(spacing: 6) {
                        if !n.source.isEmpty { Text(n.source).font(.rounded(13, .bold)).foregroundStyle(DS.mint) }
                        if let d = n.published {
                            if !n.source.isEmpty { Text("·").foregroundStyle(DS.slate) }
                            Text(NewsAge.text(d)).font(.rounded(13, .medium)).foregroundStyle(DS.slate)
                        }
                    }
                    .lineLimit(1)
                    if let s = n.summary, !s.isEmpty {
                        Text(s).font(.rounded(16.5, .regular)).foregroundStyle(DS.pearl.opacity(0.92))
                            .lineSpacing(4).multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                            .padding(.top, 4)
                    } else if store.full[ref.news.id] == nil {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(0..<3, id: \.self) { i in
                                RoundedRectangle(cornerRadius: 4).fill(Color.white.opacity(0.07)).frame(height: 13)
                                    .frame(maxWidth: i == 2 ? 180 : .infinity, alignment: .leading)
                            }
                        }
                        .padding(.top, 6)
                    }
                    Button {
                        Haptics.select(); InAppBrowser.open(n.link)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "doc.text").font(.system(size: 12.5, weight: .bold))
                            Text(L.s("Full story")).font(.rounded(13.5, .bold))
                        }
                        .foregroundStyle(DS.mint)
                        .padding(.horizontal, 12).padding(.vertical, 7.5)
                        .background(Capsule().fill(DS.mint.opacity(0.12)))
                    }
                    .buttonStyle(PressableRowStyle())
                    .padding(.top, 4)
                    .accessibilityHint(n.source)
                }
                .padding(.horizontal, 4)
                NewsCard(leagueKey: ref.leagueKey, names: ref.names, title: L.s("Related news"), limit: 6, path: ref.path,
                         collapse: true, exclude: ref.news.id)
                    .padding(.top, 6)
            }
            .padding(.horizontal, 10.5)
            .padding(.top, 54)
            .padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome()
        .task(id: ref.news.id) { await store.load(ref.news) }
    }

    @ViewBuilder private func heroView(_ n: MediaNews) -> some View {
        if let t = n.thumb, !heroFailed {
            Color.white.opacity(0.04)
                .aspectRatio(16 / 9, contentMode: .fit)
                .overlay {
                    if let img = hero ?? Self.urls(t).lazy.compactMap({ ImageCache.shared.cached($0, maxPixel: 960) }).first {
                        Image(uiImage: img).resizable().interpolation(.high).scaledToFill()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .task(id: t) {
                    guard hero == nil else { return }
                    for u in Self.urls(t) {
                        if let x = await ImageCache.shared.image(u, maxPixel: 960) { if !Task.isCancelled { hero = x }; return }
                        if Task.isCancelled { return }
                    }
                    if !Task.isCancelled { heroFailed = true }
                }
        }
    }

    /// Our server's 640 px 16:9 copy first, the publisher's picture as the fallback.
    static func urls(_ t: URL) -> [URL] {
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        guard let q = t.absoluteString.addingPercentEncoding(withAllowedCharacters: allowed),
              let u = URL(string: RelayHost.primary + "x/thumb?w=640&ar=16x9&u=" + q) else { return [t] }
        return [u, t]
    }
}
