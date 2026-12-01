import SwiftUI

// Legends · Hall of Fame (build 7): cinematic hero carousel, sport sections sorted by era, an era
// timeline, rivalries by sport, editorial profile pages and a real quiz game.

enum HOF {
    static let gold = DS.champagne                                       // v3 champagne #E9CF95
    static let goldSoft = DS.champagne.opacity(0.16)
    static let ink = DS.night

    static func sportIcon(_ s: String) -> String {
        switch s {
        case "soccer": return "soccerball"
        case "basketball": return "basketball.fill"
        case "football": return "football.fill"
        case "hockey": return "hockey.puck.fill"
        case "baseball": return "baseball.fill"
        case "mma": return "figure.martial.arts"
        case "boxing": return "figure.boxing"
        case "racing": return "flag.checkered"
        case "tennis": return "tennisball.fill"
        case "golf": return "figure.golf"
        case "athletics": return "figure.run"
        case "swimming": return "figure.pool.swim"
        case "gymnastics": return "figure.gymnastics"
        case "cricket": return "cricket.ball.fill"
        case "cycling": return "figure.outdoor.cycle"
        case "rugby": return "figure.rugby"
        default: return "star.fill"
        }
    }
}

/// Legend portrait (build 9): the high-resolution free-licence original, decoded once at its exact display size
/// (× 3), lightly graded so faces stay clear: a touch of warmth and contrast, a soft vignette only at the bottom
/// where text sits. (Build 8's dark duotone muddied the faces.)
struct GradedPortrait: View {
    let legend: Legend
    var corner: CGFloat = 0
    var blur: CGFloat = 0
    /// Build 9: slow Ken Burns drift (only while on screen, one pass, never loops).
    var drift = false
    @State private var img: UIImage?
    @State private var failed = false
    /// Build 29: pre-rendered blurred copies (backdrop behind a small photo; the whole picture when `blur` > 0).
    @State private var backdrop: UIImage?
    @State private var soft: UIImage?
    @Environment(\.displayScale) private var scale
    var body: some View {
        GeometryReader { geo in
            let need = max(geo.size.width, geo.size.height) * scale
            let px = Int((max(geo.size.width, geo.size.height) * 3).rounded(.up))
            ZStack {
                if blur > 0, let soft {
                    // Build 29: the blurred state is a pre-rendered image (was a live full-frame `.blur`).
                    Image(uiImage: soft).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                } else if let img {
                    let side = CGFloat(max(img.cgImage?.width ?? 0, img.cgImage?.height ?? 0))
                    // Build 10: a photo smaller than the frame is never blown up. It sits sharp at its own size on a
                    // blurred copy of itself (the backdrop fills the frame without showing the softness as detail).
                    if side > 0, side < need * 0.72 {
                        // Build 29: the blurred backdrop is pre-rendered once off the main thread (same radius/grade).
                        Group {
                            if let backdrop { Image(uiImage: backdrop).resizable().scaledToFill() }
                            else { LinearGradient(colors: [DS.s3, DS.night], startPoint: .top, endPoint: .bottom) }
                        }
                        .frame(width: geo.size.width, height: geo.size.height).clipped()
                        .overlay(Color.black.opacity(0.35))
                        let w = CGFloat(img.cgImage?.width ?? 1) / scale, h = CGFloat(img.cgImage?.height ?? 1) / scale
                        let fit = min(1, min(geo.size.width * 0.86 / max(w, 1), geo.size.height * 0.8 / max(h, 1)))
                        Image(uiImage: img).resizable().interpolation(.high)
                            .frame(width: w * fit, height: h * fit)
                            .clipShape(RoundedRectangle(cornerRadius: min(18, corner + 6), style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: min(18, corner + 6), style: .continuous).strokeBorder(HOF.gold.opacity(0.35), lineWidth: 1))
                            .shadow(color: .black.opacity(0.5), radius: 14.5, y: 8)
                            .frame(width: geo.size.width, height: geo.size.height, alignment: geo.size.height > 300 ? .center : .center)
                    } else {
                        Image(uiImage: img).resizable().interpolation(.high).scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height, alignment: .top).clipped()
                            .modifier(OptionalKenBurns(on: drift && !Heat.constrained))
                    }
                } else {
                    LinearGradient(colors: [DS.s3, DS.night], startPoint: .top, endPoint: .bottom)
                    Text(String(legend.nameEn.prefix(1))).font(.system(size: min(geo.size.width, geo.size.height) * 0.4, weight: .black, design: .rounded))
                        .foregroundStyle(HOF.gold.opacity(0.5))
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .saturation(0.9)
            .contrast(1.04)
            .blur(radius: blur > 0 && soft == nil ? blur : 0)   // only until the pre-rendered copy is ready
            .overlay(LinearGradient(colors: [HOF.gold.opacity(0.07), .clear], startPoint: .topTrailing, endPoint: .center).blendMode(.softLight))
            .overlay(alignment: .bottom) {
                LinearGradient(colors: [.clear, Color.black.opacity(0.38)], startPoint: .top, endPoint: .bottom)
                    .frame(height: geo.size.height * 0.34)
                    .allowsHitTesting(false)
            }
            .clipped()
            .task(id: legend.id + "#\(px)") {
                // Build 25 (owner: light images): the Wikimedia thumbnail sized to this frame (× screen scale), not the
                // 1200 px copy for every 70 pt list face; decoded off the main thread by the shared cache.
                // Build 25c (speed table: Legends cold = 223 requests / 21.9 MB): the decode size snaps to the same
                // size steps the prefetch uses (330 px list faces, 960 px heroes), so a prefetched copy is reused from
                // disk instead of fetched a second time at a slightly different size; heroes stop at 960 px.
                let raw = max(120, min(960, Int(need.rounded(.up))))
                let p = [120, 250, 330, 500, 960].first { $0 >= raw } ?? 960
                guard let u = legend.photo.url(forPixel: p) else { return }
                let size = geo.size
                if let hit = ImageCache.shared.cached(u, maxPixel: p) {
                    backdrop = Backdrop.cached(Backdrop.key(u.absoluteString, size, 19.5))
                    img = hit
                    await blurred(hit, u, size, need)
                    return
                }
                if let x = await ImageCache.shared.image(u, maxPixel: p) {
                    await blurred(x, u, size, need)
                    withAnimation(.easeInOut(duration: 0.2)) { img = x }
                }
            }
            .task(id: legend.id + "#soft\(blur > 0)") {
                // Build 29: the `blur` state (e.g. an unpicked quiz answer) as one pre-rendered picture.
                soft = nil
                guard blur > 0 else { return }
                while img == nil, !Task.isCancelled { try? await Task.sleep(for: .milliseconds(100)) }
                guard let img, let u = legend.photo.url(forPixel: 120) else { return }
                soft = await Backdrop.make(img, key: Backdrop.key(u.absoluteString + "#soft", geo.size, blur), size: geo.size, blur: blur, saturation: 1)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
    }

    /// The backdrop for a photo smaller than its frame (rendered only when it is needed).
    @MainActor private func blurred(_ x: UIImage, _ u: URL, _ size: CGSize, _ need: CGFloat) async {
        let side = CGFloat(max(x.cgImage?.width ?? 0, x.cgImage?.height ?? 0))
        guard side > 0, side < need * 0.72 else { return }
        backdrop = await Backdrop.make(x, key: Backdrop.key(u.absoluteString, size, 19.5), size: size, blur: 19.5, saturation: 0.8)
    }
}

struct FlagView: View {
    let url: URL?
    var height: CGFloat = 10.5
    var body: some View {
        if let url {
            CachedImage(urls: [url], contentMode: .fill) { RoundedRectangle(cornerRadius: 2).fill(Color.white.opacity(0.15)) }
                .frame(width: height * 1.5, height: height)
                .clipShape(RoundedRectangle(cornerRadius: 2, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 2, style: .continuous).strokeBorder(Color.white.opacity(0.2), lineWidth: 0.5))
        }
    }
}

// MARK: - Home

/// Build 26 (owner, magazine cover): the hub opens on the Legend of the day as a full cover, then each published
/// list as an "issue": its title, its source line and a rail of covers with the gold rank; any cover opens the list
/// as stories. Rivalries stay one tap away. No haptics anywhere in Legends.
struct LegendsHomeView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var sport: String? = nil
    @State private var selectedLegend: Legend?
    @State private var selectedMatchup: Matchup?
    @State private var showQuiz = false
    @State private var story: LegendStory?
    /// Build 11 (owner): Legends is also the home of Rivalries, switched inline (no pages). Build 18: Compare removed (owner).
    enum Pane: String, CaseIterable, Hashable { case legends, rivalries }
    @State private var pane: Pane = .legends

    private var sports: [LegendSport] { (store.file?.sports ?? []).filter { s in store.all.contains { $0.sport == s.id } } }

    /// Build 14 (audit): the featured set is a snapshot taken once, so a store update never reshuffles it mid-view.
    @State private var featuredSnap: [Legend] = []
    private var featured: [Legend] { featuredSnap.isEmpty ? featuredLive : featuredSnap }
    private var featuredLive: [Legend] {
        let all = store.all
        guard !all.isEmpty else { return [] }
        let day = Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 1
        let ofDay = all[day % all.count]
        let picks = ["pele", "jordan", "gretzky", "ali", "federer"].compactMap { store.legends[$0] }
        return [ofDay] + picks.filter { $0.id != ofDay.id }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                masthead
                LegendsTabs(items: Pane.allCases, selection: $pane) { p in
                    switch p {
                    case .legends: L.s("Legends")
                    case .rivalries: L.s("Rivalries")
                    }
                }
                switch pane {
                case .legends: legendsPane
                case .rivalries: rivalriesPane
                }
                if let d = store.file?.researchedOn {
                    Text(L.f("Stats updated %@", d)).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity)
                }
            }
            .padding(.horizontal, 14.5)
            .padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .modifier(DebugScrollY())
        .background(NightBackground(glow: DS.champagne))
        .task { store.prefetchPhotos(); await store.refreshLive() }
        .task(id: store.all.count) { if featuredSnap.isEmpty, !featuredLive.isEmpty { featuredSnap = featuredLive } }
        // Build 10: no sheets for pages. Profiles and rivalries push (swipe back); stories are a full-screen cover.
        .pushOnSet($selectedLegend) { router.push(DetailRoute.legend($0.id)) }
        .pushOnSet($selectedMatchup) { router.push($0) }
        .pushOnTrue($showQuiz) { router.go(.quiz) }
        .legendStory($story)
        #if DEBUG
        .task {
            if let p = UserDefaults.standard.string(forKey: "legendspane").flatMap(Pane.init(rawValue:)) { pane = p }
            if let sp = UserDefaults.standard.string(forKey: "legendsport") { sport = sp }
            if let id = UserDefaults.standard.string(forKey: "legendid") { try? await Task.sleep(for: .seconds(1)); selectedLegend = store.legends[id] }
            if UserDefaults.standard.bool(forKey: "quiz") { try? await Task.sleep(for: .seconds(1)); showQuiz = true }
            if let m = UserDefaults.standard.string(forKey: "matchup") { try? await Task.sleep(for: .seconds(1)); selectedMatchup = store.matchups.first { $0.id == m } }
            // Build 26 QA: `-legendstory <list id | featured> [-legendstoryindex n] [-legendstoryhold YES]`.
            if let k = UserDefaults.standard.string(forKey: "legendstory") {
                for _ in 0..<20 where store.lists.isEmpty { try? await Task.sleep(for: .milliseconds(250)) }
                try? await Task.sleep(for: .seconds(1))
                let n = UserDefaults.standard.integer(forKey: "legendstoryindex")
                if k == "featured" { story = store.featuredStory(featuredLive, start: n) }
                else if let l = store.lists.first(where: { $0.id == k }) { story = store.story(for: l, start: n) }
            }
        }
        #endif
    }

    private var masthead: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                Text(L.s("Hall of Fame").uppercased()).font(.system(size: 11.5, weight: .heavy)).kerning(L.isArabic ? 0 : 2).foregroundStyle(HOF.gold)
                Rectangle().fill(HOF.gold.opacity(0.4)).frame(height: 1)
            }
            Text(L.s("Legends")).font(.system(size: 46, weight: .bold, design: .serif)).foregroundStyle(DS.pearl)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(L.f("%d legends · %d sports · %d great rivalries", store.all.count, sports.count, store.matchups.count))
                .font(.system(size: 13, weight: .medium, design: .serif)).italic().foregroundStyle(DS.mist)
                .lineLimit(2).minimumScaleFactor(0.85)
        }
        .padding(.top, 7.5)
    }

    @ViewBuilder
    private var legendsPane: some View {
        if let today = featured.first {
            Button { story = store.featuredStory(featured, start: 0) } label: {
                TodayCover(legend: today, placement: store.primaryPlacement(today.id), count: featured.count)
            }
            .buttonStyle(EditorialPress())
            if featured.count > 1 { featuredRail }
        }
        actions
        chips
        // Build 25 (owner): each sport's published top 10, men and women separately (all sports); a chosen
        // sport also shows its league lists (Premier League, LaLiga, Saudi Pro League …).
        ForEach(sports.filter { sport == nil || $0.id == sport }) { s in
            let lists = sport == nil ? store.sportLists(s.id) : store.sportLists(s.id) + store.lists.filter { $0.sport == s.id && !store.isSportLevel($0) }
            ForEach(lists) { list in
                ListIssue(list: list, kicker: s.name, title: store.isSportLevel(list) ? list.genderName : list.title) { i in
                    story = store.story(for: list, start: i)
                }
            }
        }
        EraTimeline(legends: store.all) { selectedLegend = $0 }
    }

    /// The other featured legends as small covers (they continue the Legend-of-the-day story).
    private var featuredRail: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                ForEach(Array(featured.enumerated().dropFirst()), id: \.element.id) { i, l in
                    let p = store.primaryPlacement(l.id)
                    Button { story = store.featuredStory(featured, start: i) } label: {
                        LegendCoverCard(legend: l, rank: (p?.list.ranked ?? false) ? p?.entry.rank : nil,
                                        tied: p.map { $0.list.ranked && store.isTied($0.list, $0.entry.rank) } ?? false,
                                        tint: LegendPalette.tint(list: p?.list, sport: l.sport), width: 118, height: 168)
                    }
                    .buttonStyle(EditorialPress())
                }
            }
        }
        .contentMargins(.horizontal, 14.5, for: .scrollContent)
        .padding(.horizontal, -14.5)
    }

    /// Build 11: the great rivalries (moved here from the menu), grouped by sport, filtered by the sport chips.
    @ViewBuilder
    private var rivalriesPane: some View {
        let rivals = store.matchups
        let rivalSports = sports.filter { s in rivals.contains { store.legends[$0.a]?.sport == s.id } }
        chips
        ForEach(rivalSports.filter { sport == nil || $0.id == sport }) { s in
            VStack(alignment: .leading, spacing: 10.5) {
                sectionHead(s, title: L.s("Rivalries"))
                ForEach(rivals.filter { store.legends[$0.a]?.sport == s.id }) { m in
                    Button { selectedMatchup = m } label: { RivalryCard(matchup: m) }.buttonStyle(EditorialPress())
                }
            }
        }
        if rivalSports.allSatisfy({ s in sport != nil && s.id != sport }) {
            Text(L.s("No rivalries for this sport yet.")).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
                .frame(maxWidth: .infinity).padding(.vertical, 18)
        }
    }

    private var actions: some View {
        Button { showQuiz = true } label: {
            HStack(spacing: 11) {
                Image(systemName: "gamecontroller.fill").font(.system(size: 16, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 38, height: 38).background(Circle().fill(HOF.gold))
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.s("Legends Quiz")).font(.system(size: 17, weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.8)
                    Text(L.s("4 game modes")).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                Image(systemName: L.isRTL ? "chevron.left" : "chevron.right").font(.system(size: 12, weight: .heavy)).foregroundStyle(HOF.gold.opacity(0.8))
            }
            .padding(10.5)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [HOF.goldSoft, DS.s1], startPoint: .leading, endPoint: .trailing)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(HOF.gold.opacity(0.3)))
        }
        .buttonStyle(EditorialPress())
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 7.5) {
                chip(nil, L.s("All sports"), "square.grid.2x2.fill")
                ForEach(sports) { s in chip(s.id, s.name, HOF.sportIcon(s.id)) }
            }
        }
        .contentMargins(.horizontal, 14.5, for: .scrollContent)
        .padding(.horizontal, -14.5)
    }

    private func chip(_ id: String?, _ title: String, _ icon: String) -> some View {
        let on = sport == id
        let tint = id.map { LegendPalette.tint(sport: $0) } ?? HOF.gold
        return Button { withAnimation(reduce ? nil : .easeOut(duration: 0.18)) { sport = id } } label: {
            HStack(spacing: 5.5) {
                I20Icon(icon, size: 12.0, weight: .bold)
                Text(title).font(.rounded(14, .bold)).lineLimit(1)
            }
            .padding(.horizontal, 12.0).padding(.vertical, 8)
            .foregroundStyle(on ? Color.black : Color.white)
            .background(Capsule().fill(on ? AnyShapeStyle(HOF.gold) : AnyShapeStyle(LinearGradient(colors: [tint.opacity(0.32), Color.white.opacity(0.06)], startPoint: .leading, endPoint: .trailing))))
            .overlay(Capsule().strokeBorder(on ? Color.clear : Color.white.opacity(0.1)))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private func sectionHead(_ s: LegendSport, title: String) -> some View {
        HStack(spacing: 9) {
            Image(systemName: HOF.sportIcon(s.id)).font(.system(size: 13, weight: .bold)).foregroundStyle(HOF.gold)
                .frame(width: 30, height: 30).background(Circle().fill(LegendPalette.tint(sport: s.id).opacity(0.45)))
            Text(s.name + " · " + title).font(.system(size: 20, weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.75)
            Spacer(minLength: 0)
        }
    }
}

/// One published list on the hub: sport kicker, list title, source line (and note), the cover rail, "Stories".
struct ListIssue: View {
    let list: LegendList
    let kicker: String
    let title: String
    let open: (Int) -> Void
    var body: some View {
        let tint = LegendPalette.tint(list: list, sport: list.sport)
        VStack(alignment: .leading, spacing: 9) {
            HStack(alignment: .center, spacing: 10) {
                Image(systemName: HOF.sportIcon(list.sport)).font(.system(size: 14, weight: .bold)).foregroundStyle(HOF.gold)
                    .frame(width: 34, height: 34)
                    .background(Circle().fill(LinearGradient(colors: [tint, tint.opacity(0.4)], startPoint: .top, endPoint: .bottom)))
                    .overlay(Circle().strokeBorder(HOF.gold.opacity(0.35)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(kicker.uppercased()).font(.system(size: 10.5, weight: .heavy)).kerning(L.isArabic ? 0 : 1.5).foregroundStyle(HOF.gold)
                        .lineLimit(1).minimumScaleFactor(0.8)
                    Text(title).font(.system(size: 21, weight: .semibold, design: .serif)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 6)
                StoriesButton { open(0) }
            }
            LegendSourceLine(list: list)
            if let n = list.noteEn, !L.isArabic { Text(n).font(.rounded(11.5, .medium)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true) }
            LegendCoverRail(list: list, open: open)
        }
        .padding(.top, 14)
        .background(alignment: .top) {
            LinearGradient(colors: [tint.opacity(0.3), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: 120)
                .mask(LinearGradient(colors: [.black, .black.opacity(0)], startPoint: .leading, endPoint: .trailing))
                .padding(.horizontal, -14.5)
                .allowsHitTesting(false)
        }
        .overlay(alignment: .top) { Rectangle().fill(HOF.gold.opacity(0.22)).frame(height: 1) }
    }
}

/// Legend of the day as a magazine cover: full-bleed photo with Ken Burns and a gentle scroll parallax, the story
/// bars as a hint, the gold rank from the list the legend is best known by, name, key numbers, source line.
struct TodayCover: View {
    let legend: Legend
    let placement: (list: LegendList, entry: LegendList.Entry)?
    let count: Int
    @Environment(LegendsStore.self) private var store
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        let tint = LegendPalette.tint(list: placement?.list, sport: legend.sport)
        let ranked = placement?.list.ranked ?? false
        Color.clear
            .aspectRatio(0.74, contentMode: .fit)
            .frame(maxWidth: .infinity)
            .overlay {
                GeometryReader { g in
                    let still = reduce
                    CoverPhoto(legend: legend, tint: tint, maxPixel: 960, motion: true, kenBurnsDuration: 12)
                        .frame(width: g.size.width, height: g.size.height + 40)
                        .visualEffect { c, proxy in
                            c.offset(y: still ? -20 : max(-40, min(0, -20 - proxy.frame(in: .scrollView).minY * 0.12)))
                        }
                        .frame(width: g.size.width, height: g.size.height)
                        .clipped()
                }
            }
            .overlay {
                LinearGradient(stops: [.init(color: Color.black.opacity(0.45), location: 0), .init(color: .clear, location: 0.18),
                                       .init(color: .clear, location: 0.38), .init(color: tint.opacity(0.35), location: 0.58),
                                       .init(color: DS.night.opacity(0.92), location: 0.8), .init(color: DS.night, location: 1)],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .top) {
                VStack(spacing: 9) {
                    HStack(spacing: 3) {
                        ForEach(0..<max(count, 1), id: \.self) { i in
                            Capsule().fill(i == 0 ? Color.white : Color.white.opacity(0.3)).frame(height: 2.5)
                        }
                    }
                    HStack {
                        Text(L.s("Legend of the day").uppercased()).font(.system(size: 11, weight: .heavy)).kerning(L.isArabic ? 0 : 1.4)
                            .foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                            .padding(.horizontal, 9).frame(height: 23).background(Capsule().fill(HOF.gold))
                        Spacer(minLength: 6)
                        Text(Date().formatted(.dateTime.day().month(.wide).locale(L.language.locale)))
                            .font(.system(size: 12, weight: .semibold, design: .serif)).italic().foregroundStyle(.white.opacity(0.85))
                            .lineLimit(1)
                    }
                }
                .padding(14)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    GoldRank(rank: ranked ? placement?.entry.rank : nil,
                             tied: placement.map { ranked && store.isTied($0.list, $0.entry.rank) } ?? false, size: 92)
                    if let e = legend.epithet {
                        Text(LegendText.quoted(e)).font(.system(size: 15, weight: .semibold, design: .serif)).italic().foregroundStyle(HOF.gold)
                            .lineLimit(1).minimumScaleFactor(0.75)
                    }
                    Text(legend.name).font(.system(size: 34, weight: .bold, design: .serif)).foregroundStyle(.white)
                        .lineLimit(2).minimumScaleFactor(0.55).fixedSize(horizontal: false, vertical: true)
                        .shadow(color: .black.opacity(0.5), radius: 7, y: 2)
                    HStack(spacing: 7) {
                        FlagView(url: legend.flagURL, height: 11)
                        Text([legend.countryName, legend.positionText, legend.eraText].compactMap { $0 }.joined(separator: " · "))
                            .font(.rounded(13, .semibold)).foregroundStyle(.white.opacity(0.8)).lineLimit(1).minimumScaleFactor(0.7)
                    }
                    Rectangle().fill(HOF.gold.opacity(0.35)).frame(height: 1).padding(.vertical, 2)
                    CoverStats(stats: legend.shownStats, valueSize: 22)
                    if let list = placement?.list {
                        Text((placement?.entry.rank).map { "#\($0) " + store.listTitle(list) + "  ·  " + list.sourceLine } ?? (store.listTitle(list) + "  ·  " + list.sourceLine))
                            .font(.rounded(11.5, .semibold)).foregroundStyle(HOF.gold.opacity(0.9))
                            .lineLimit(2).minimumScaleFactor(0.85).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(16)
            }
            .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(HOF.gold.opacity(0.3), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityHint(LX.s("Tap or swipe for the next legend"))
            .accessibilityAddTraits(.isButton)
    }
}

/// One legend in a sport section: portrait, epithet, name, flag · era, main teams, one line of context.
struct LegendListCard: View {
    let legend: Legend
    var rank: Int? = nil
    var body: some View {
        HStack(spacing: 12.5) {
            if let rank {
                Text("\(rank)").font(.serif(20)).foregroundStyle(rank <= 3 ? HOF.gold : Theme.secondary).frame(width: 23.5)
            }
            GradedPortrait(legend: legend, corner: 16).frame(width: 70.5, height: 88.5)
            VStack(alignment: .leading, spacing: 3.5) {
                if let e = legend.epithet { Text(e.uppercased()).font(.rounded(11, .heavy)).kerning(L.isArabic ? 0 : 1).foregroundStyle(HOF.gold).lineLimit(1) }
                Text(legend.name).font(.serif(19)).lineLimit(1).minimumScaleFactor(0.8)
                HStack(spacing: 5.5) {
                    FlagView(url: legend.flagURL, height: 10)
                    Text([legend.countryName, legend.eraText].compactMap { $0 }.joined(separator: " · "))
                        .font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                if !legend.mainTeams.isEmpty {
                    Text(legend.mainTeams.joined(separator: " · ")).font(.rounded(12, .semibold)).foregroundStyle(.white.opacity(0.7)).lineLimit(1)
                }
                Text(LegendText.firstSentence(legend.bio)).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary).lineLimit(2)
            }
            Spacer(minLength: 0)
            I20Icon("chevron.forward", size: 12.0, weight: .heavy).foregroundStyle(Theme.tertiary)
        }
        .padding(9)
        .background(RoundedRectangle(cornerRadius: 19.5, style: .continuous).fill(DS.s1))
        .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(Theme.cardStroke))
        .contentShape(Rectangle())
    }
}

enum LegendText {
    static func firstSentence(_ s: String) -> String {
        if let r = s.range(of: ". ") { return String(s[..<r.lowerBound]) + "." }
        return s
    }
}

/// Horizontal era timeline: one column per decade, faces of the legends who debuted in it.
struct EraTimeline: View {
    let legends: [Legend]
    let open: (Legend) -> Void
    var body: some View {
        let decades = Array(Set(legends.compactMap(\.debutDecade))).sorted()
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7.5) {
                I20Icon("clock.arrow.circlepath", size: 12.5, weight: .bold).foregroundStyle(HOF.gold)
                Text(L.s("Eras")).font(.serif(20))
            }
            ScrollView(.horizontal, showsIndicators: false) {
                // Build 17 (device: Legends opens with a ~140 ms hang): decades build as they scroll in (was every
                // decade's portraits at once).
                LazyHStack(alignment: .top, spacing: 0) {
                    ForEach(decades, id: \.self) { d in
                        let group = legends.filter { $0.debutDecade == d }
                        VStack(spacing: 7.5) {
                            Text("\(String(d))s").font(.num(15, .black)).foregroundStyle(HOF.gold).monospacedDigit()
                            ZStack {
                                Rectangle().fill(HOF.gold.opacity(0.35)).frame(height: 2)
                                Circle().fill(HOF.gold).frame(width: 8, height: 8)
                            }
                            .frame(width: 86.5)
                            VStack(spacing: 5.5) {
                                ForEach(group.prefix(4)) { l in
                                    Button { open(l) } label: {
                                        HStack(spacing: 5.5) {
                                            // Build 19 (scroll stall): a plain small photo decoded at display size (no grading passes).
                                            CachedImage(urls: l.photo.url(forPixel: 120).map { [$0] } ?? [], contentMode: .fill, fillAlignment: .top) {   // b25c: 27 pt face = the 120 px thumb, not the original
                                                Text(String(l.nameEn.prefix(1))).font(.rounded(12, .heavy)).foregroundStyle(HOF.gold.opacity(0.6))
                                                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(DS.s3)
                                            }
                                            .frame(width: 27, height: 27).clipShape(Circle())
                                            Text(l.nameEn.split(separator: " ").last.map(String.init) ?? l.name).font(.rounded(11, .bold)).lineLimit(1)
                                        }
                                        .frame(width: 79.5, alignment: .leading)
                                    }
                                    .buttonStyle(.plain)
                                }
                                if group.count > 4 { Text("+\(group.count - 4)").font(.rounded(11, .bold)).foregroundStyle(Theme.tertiary) }
                            }
                        }
                    }
                }
            }
        }
        .padding(12.5)
        .background(RoundedRectangle(cornerRadius: 21.5, style: .continuous).fill(DS.night))
        .overlay(RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(Theme.cardStroke))
        .environment(\.layoutDirection, .leftToRight)
    }
}

// MARK: - Rivalries

/// One side of a rivalry card. The photo lives in its own half (the outer 50 % of the card, face centred there),
/// framed on the face (head-and-shoulders crop from Vision, top-centre fallback). A sharp photo fills the half;
/// a small one keeps its sharpness at up to 1.5× on a tinted backdrop made from its own colours, anchored to the
/// card's outer edge, so the half never looks empty or blown up.
struct RivalryHalfPortrait: View {
    let legend: Legend
    let left: Bool
    @State private var face: UIImage?
    @State private var faceBackdrop: UIImage?   // build 29: pre-rendered blur (was a live `.blur(radius: 23.5)`)
    @State private var lowRes = false
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width * 0.5, h = geo.size.height
            ZStack(alignment: left ? .leading : .trailing) {
                LinearGradient(colors: [HOF.goldSoft, DS.s2, HOF.ink], startPoint: left ? .topLeading : .topTrailing,
                               endPoint: left ? .bottomTrailing : .bottomLeading)
                if let face {
                    Group {
                        if let faceBackdrop { Image(uiImage: faceBackdrop).resizable().scaledToFill() } else { Color.clear }
                    }
                        .frame(width: w, height: h).clipped()
                        .opacity(0.75)
                        .overlay(Color.black.opacity(0.3))
                        .frame(width: geo.size.width, height: h, alignment: left ? .leading : .trailing)
                    let side = max(1, CGFloat(face.cgImage?.width ?? 1))
                    // Largest size that stays sharp: fill the half when the crop has the pixels, else ≤ 1.5× its own size.
                    let fill = max(w, h)
                    let sharp = min(fill, side / scale * 1.5)
                    let box = lowRes ? max(h * 0.86, sharp) : fill
                    Image(uiImage: face).resizable().interpolation(.high).scaledToFill()
                        .frame(width: box, height: box)
                        .frame(width: w, height: h, alignment: lowRes ? .bottom : .center)
                        .clipped()
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.78),
                                                     .init(color: .black.opacity(0.0), location: 1)],
                                             startPoint: left ? .leading : .trailing, endPoint: left ? .trailing : .leading))
                        .frame(width: geo.size.width, height: h, alignment: left ? .leading : .trailing)
                        .transition(.opacity)
                } else {
                    Text(String(legend.nameEn.prefix(1))).font(.system(size: h * 0.4, weight: .black, design: .rounded))
                        .foregroundStyle(HOF.gold.opacity(0.45))
                        .frame(width: w, height: h)
                        .frame(width: geo.size.width, height: h, alignment: left ? .leading : .trailing)
                }
            }
            .frame(width: geo.size.width, height: h)
            .saturation(0.92)
            .task(id: legend.id) {
                guard let u = legend.photo.url(forPixel: 960) else { return }   // b25: sized thumbnail, not the 1200 px copy
                let px = 960
                let img: UIImage?
                if let hit = ImageCache.shared.cached(u, maxPixel: px) { img = hit } else { img = await ImageCache.shared.image(u, maxPixel: px) }
                guard let img else { return }
                let framed = await FaceCrop.framed(img, url: u, maxPixel: px)
                let side = CGFloat(framed.cgImage?.width ?? 0)
                lowRes = side < max(geo.size.width * 0.5, geo.size.height) * scale * 0.7
                let half = CGSize(width: geo.size.width * 0.5, height: geo.size.height)
                faceBackdrop = await Backdrop.make(framed, key: Backdrop.key(u.absoluteString + "#rival", half, 23.5), size: half, blur: 23.5, saturation: 0.7)
                withAnimation(.easeInOut(duration: 0.2)) { face = framed }
            }
        }
    }
}

struct DiagonalHalf: Shape {
    let left: Bool
    func path(in r: CGRect) -> Path {
        Path { p in
            if left {
                p.move(to: .init(x: 0, y: 0)); p.addLine(to: .init(x: r.width * 0.58, y: 0))
                p.addLine(to: .init(x: r.width * 0.42, y: r.height)); p.addLine(to: .init(x: 0, y: r.height))
            } else {
                p.move(to: .init(x: r.width * 0.58, y: 0)); p.addLine(to: .init(x: r.width, y: 0))
                p.addLine(to: .init(x: r.width, y: r.height)); p.addLine(to: .init(x: r.width * 0.42, y: r.height))
            }
            p.closeSubpath()
        }
    }
}

/// Both portraits split diagonally, VS badge, era / teams / flag per side, one line of context.
struct RivalryCard: View {
    @Environment(LegendsStore.self) private var store
    let matchup: Matchup
    var height: CGFloat = 171
    var body: some View {
        if let a = store.legends[matchup.a], let b = store.legends[matchup.b] {
            let edge = store.edge(matchup)
            VStack(alignment: .leading, spacing: 0) {
                // Build 11 (owner, IMG_8904/8919): each half holds its own legend's face, centred in that half and
                // clear of the diagonal and the VS badge; names and details sit BELOW the photos (never over a face,
                // never cut: they scale down to fit).
                ZStack {
                    RivalryHalfPortrait(legend: a, left: true).clipShape(DiagonalHalf(left: true))
                    RivalryHalfPortrait(legend: b, left: false).clipShape(DiagonalHalf(left: false))
                    LinearGradient(colors: [.clear, .clear, DS.s1.opacity(0.85)], startPoint: .top, endPoint: .bottom)
                    Text("VS").font(.system(size: 12.0, weight: .black, design: .rounded)).foregroundStyle(.black)
                        .frame(width: 30.5, height: 30.5).background(Circle().fill(HOF.gold)).shadow(color: .black.opacity(0.5), radius: 5.5)
                        .frame(maxHeight: .infinity, alignment: .bottom).padding(.bottom, 9)
                }
                .frame(height: height - 36)
                .clipped()
                HStack(alignment: .top, spacing: 10.5) {
                    side(a, winner: edge == true, alignment: .leading)
                    side(b, winner: edge == false, alignment: .trailing)
                }
                .padding(.horizontal, 12.5).padding(.top, 9).padding(.bottom, 3.5)
                if let c = LegendExtras.rivalry[matchup.id] {
                    Text(L.isArabic ? c.ar : c.en).font(.rounded(13, .semibold)).foregroundStyle(.white.opacity(0.78))
                        .padding(.horizontal, 12.5).padding(.vertical, 10)
                }
            }
            .background(DS.s1)
            .clipShape(RoundedRectangle(cornerRadius: 21.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 21.5, style: .continuous).strokeBorder(HOF.gold.opacity(0.22)))
            .environment(\.layoutDirection, .leftToRight)
        }
    }

    private func side(_ l: Legend, winner: Bool, alignment: HorizontalAlignment) -> some View {
        VStack(alignment: alignment, spacing: 3.0) {
            if winner {
                Text(L.s("Edge")).font(.rounded(10, .heavy)).foregroundStyle(.black).padding(.horizontal, 5.5).padding(.vertical, 2).background(Capsule().fill(HOF.gold))
            }
            Text(l.nameEn.split(separator: " ").last.map(String.init) ?? l.name).font(.serif(20)).lineLimit(1).minimumScaleFactor(0.5)
            HStack(spacing: 4.5) {
                FlagView(url: l.flagURL, height: 9)
                if let e = l.eraText { Text(e).font(.num(12, .bold)).foregroundStyle(.white.opacity(0.8)).monospacedDigit() }
            }
            if !l.mainTeams.isEmpty {
                Text(l.mainTeams.prefix(2).joined(separator: " / ")).font(.rounded(11, .semibold)).foregroundStyle(.white.opacity(0.65)).lineLimit(2).minimumScaleFactor(0.8).multilineTextAlignment(alignment == .leading ? .leading : .trailing)
            }
        }
        .frame(maxWidth: .infinity, alignment: alignment == .leading ? .leading : .trailing)
    }
}

// MARK: - Profile

struct LegendProfileView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(Router.self) private var router
    @Environment(\.dismiss) private var dismiss
    let legendId: String
    @State private var showCredits = false
    @State private var matchup: Matchup?
    @State private var openTrophy: String?
    @State private var shareImage: Image?
    @State private var story: LegendStory?
    @State private var pastHero = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        MaybeNavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                if let l = store.legends[legendId] {
                    VStack(alignment: .leading, spacing: 0) {
                        hero(l)
                        VStack(alignment: .leading, spacing: 23.5) {
                            Text(l.bio).font(.system(size: 15.0, weight: .regular, design: .serif)).foregroundStyle(.white.opacity(0.88))
                                .lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                            facts(l)
                            placements(l)
                            if !l.shownStats.isEmpty { numbers(l) }
                            cabinet(l).id("cabinet")
                            if !l.moments.isEmpty { moments(l) }
                            if !l.records.isEmpty { records(l) }
                            if !l.clubPath.isEmpty { careerPath(l) }
                            rivalries(l)
                            share(l)
                            Text(L.f("Stats updated %@", latestAsOf(l))).font(.rounded(12, .medium)).foregroundStyle(Theme.tertiary)
                                .frame(maxWidth: .infinity)
                        }
                        .padding(.horizontal, 16.5).padding(.top, 16.5).padding(.bottom, 36)
                    }
                }
            }
            .scrollIndicators(.hidden)
            // Once the cover has scrolled away, a scrim under the status bar keeps section titles off the clock.
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 240 } action: { _, v in if pastHero != v { pastHero = v } }
            #if DEBUG
            .task {
                guard UserDefaults.standard.integer(forKey: "scrolly") > 0 else { return }
                try? await Task.sleep(for: .seconds(3)); withAnimation(nil) { proxy.scrollTo("cabinet", anchor: .top) }
            }
            #endif
            }
            .ignoresSafeArea(edges: .top)
            .background(Theme.base)
            .overlay(alignment: .top) { StatusBarShield(on: pastHero) }
            .overlay(alignment: .topLeading) {
                // Pushed page: back (or swipe right anywhere).
                CircleIconButton(systemImage: "chevron.backward", size: 36) { dismiss() }
                    .padding(.leading, 14.5).padding(.top, 12.5)
                    .accessibilityLabel(L.s("Back"))
            }
            .toolbar(.hidden, for: .navigationBar)
            .pushOnSet($matchup) { router.push($0) }
            .legendStory($story, currentProfile: legendId)
            .task(id: legendId) { try? await Task.sleep(for: .seconds(1.2)); if let l = store.legends[legendId] { shareImage = LegendShare.render(l) } }
        }
        .preferredColorScheme(.dark)
    }

    /// Build 26 (magazine cover): the photo fills most of the screen (Ken Burns, scroll parallax and stretch, all off
    /// with Reduce Motion) in the colour of the list the legend is best known by; the huge gold rank opens that
    /// list's story at this legend; then epithet, name, origin and the key numbers.
    private func hero(_ l: Legend) -> some View {
        let p = store.primaryPlacement(l.id)
        let tint = LegendPalette.tint(list: p?.list, sport: l.sport)
        let ranked = p?.list.ranked ?? false
        let still = reduceMotion
        return ZStack(alignment: .bottomLeading) {
            GeometryReader { g in
                CoverPhoto(legend: l, tint: tint, maxPixel: 960, motion: true, kenBurnsDuration: 12)
                    .frame(width: g.size.width, height: g.size.height)
                    .visualEffect { c, proxy in
                        let y = proxy.frame(in: .scrollView).minY
                        return c
                            .scaleEffect(still || y <= 0 ? 1 : 1 + y / max(proxy.size.height, 1), anchor: .bottom)
                            .offset(y: still ? 0 : (y > 0 ? -y : -y * 0.35))
                    }
            }
            .goldShimmerOnce()
            LinearGradient(stops: [.init(color: Color.black.opacity(0.5), location: 0), .init(color: .clear, location: 0.16),
                                   .init(color: .clear, location: 0.36), .init(color: tint.opacity(0.4), location: 0.56),
                                   .init(color: HOF.ink.opacity(0.9), location: 0.8), .init(color: Theme.base, location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .allowsHitTesting(false)
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5.5) {
                    Image(systemName: HOF.sportIcon(l.sport)).font(.system(size: 10, weight: .bold))
                    Text(L.s("Hall of Fame").uppercased()).font(.system(size: 11, weight: .heavy)).kerning(L.isArabic ? 0 : 1.4)
                        .lineLimit(1).minimumScaleFactor(0.8)
                }
                .foregroundStyle(.black).padding(.horizontal, 9).frame(height: 23).background(Capsule().fill(HOF.gold))
                if let p, ranked, let r = p.entry.rank {
                    Button { if let i = p.list.entries.firstIndex(where: { $0.id == l.id }) { story = store.story(for: p.list, start: i) } } label: {
                        HStack(alignment: .lastTextBaseline, spacing: 10) {
                            GoldRank(rank: r, tied: store.isTied(p.list, r), size: 110)
                            Text(store.listTitle(p.list)).font(.system(size: 14, weight: .semibold, design: .serif)).italic()
                                .foregroundStyle(.white.opacity(0.85)).lineLimit(2).minimumScaleFactor(0.8)
                                .padding(.bottom, 14)
                        }
                    }
                    .buttonStyle(EditorialPress())
                    .accessibilityHint(LX.s("Stories"))
                }
                if let e = l.epithet {
                    Text(LegendText.quoted(e)).font(.system(size: 18, weight: .semibold, design: .serif)).italic().foregroundStyle(HOF.gold)
                        .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                }
                Text(l.name).font(.system(size: 42, weight: .bold, design: .serif)).lineLimit(2).minimumScaleFactor(0.5)
                    .fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.6), radius: 9, y: 3)
                HStack(spacing: 7.5) {
                    FlagView(url: l.flagURL, height: 13.5)
                    Text([l.countryName, l.positionText, l.eraText].compactMap { $0 }.joined(separator: "  ·  "))
                        .font(.rounded(15, .semibold)).foregroundStyle(.white.opacity(0.82)).lineLimit(1).minimumScaleFactor(0.7)
                }
                Rectangle().fill(HOF.gold.opacity(0.35)).frame(height: 1).padding(.vertical, 3)
                CoverStats(stats: l.shownStats, valueSize: 26)
                if let p { LegendSourceLine(list: p.list) }
            }
            .padding(.horizontal, 16.5).padding(.bottom, 6)
        }
        .containerRelativeFrame(.vertical) { h, _ in max(560, h * 0.86) }
    }

    /// Every published list this legend is on, each with its rank and its tappable source line; "Stories" opens it.
    @ViewBuilder
    private func placements(_ l: Legend) -> some View {
        let ls = store.listsContaining(l.id)
        if ls.count > 1 {
            VStack(alignment: .leading, spacing: 10.5) {
                header(LX.s("On the lists"), "list.number")
                VStack(spacing: 0) {
                    ForEach(Array(ls.enumerated()), id: \.element.id) { k, list in
                        let e = list.entries.first { $0.id == l.id }
                        if k > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        HStack(alignment: .center, spacing: 12) {
                            Group {
                                if list.ranked, let r = e?.rank { GoldRank(rank: r, tied: store.isTied(list, r), size: 34, showLabel: false) }
                                else { Image(systemName: "laurel.leading").font(.system(size: 20, weight: .semibold)).foregroundStyle(HOF.gold) }
                            }
                            .frame(width: 52, alignment: .leading)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(store.listTitle(list)).font(.system(size: 16, weight: .semibold, design: .serif)).lineLimit(2).minimumScaleFactor(0.8)
                                LegendSourceLine(list: list)
                            }
                            Spacer(minLength: 4)
                            Button { if let i = list.entries.firstIndex(where: { $0.id == l.id }) { story = store.story(for: list, start: i) } } label: {
                                Image(systemName: "play.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(.black)
                                    .frame(width: 30, height: 30).background(Circle().fill(HOF.gold))
                            }
                            .buttonStyle(EditorialPress())
                            .accessibilityLabel(LX.s("Stories"))
                        }
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 12.5)
                .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DS.s1))
                .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(HOF.gold.opacity(0.15)))
            }
        }
    }

    private func facts(_ l: Legend) -> some View {
        HStack(spacing: 0) {
            fact(L.s("Born"), LegendDate.pretty(l.born))
            if let d = l.died { fact(L.s("Died"), LegendDate.pretty(d)) }
            if let a = l.age { fact(l.died == nil ? L.s("Age") : L.s("Aged"), "\(a)") }
            // With a date of death there is no room (or need) for "Retired": three facts, never touching.
            if l.died == nil { fact(L.s("Status"), l.status == "active" ? L.s("Active") : L.s("Retired")) }
        }
        .padding(.vertical, 10.5)
        .background(RoundedRectangle(cornerRadius: 16.5, style: .continuous).fill(DS.s1))
    }

    private func fact(_ k: String, _ v: String) -> some View {
        VStack(spacing: 3.0) {
            Text(k.uppercased()).font(.rounded(10, .heavy)).kerning(L.isArabic ? 0 : 0.8).foregroundStyle(Theme.tertiary)
            Text(v).font(.num(14, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 3.5)
    }

    /// Build 26: editorial section head — gold mark, serif title, a hairline gold rule to the edge.
    private func header(_ t: String, _ icon: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon).font(.system(size: 12, weight: .bold)).foregroundStyle(HOF.gold)
            Text(t).font(.system(size: 22, weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.75).layoutPriority(1)
            Rectangle().fill(LinearGradient(colors: [HOF.gold.opacity(0.45), .clear], startPoint: .leading, endPoint: .trailing)).frame(height: 1)
        }
    }

    private func numbers(_ l: Legend) -> some View {
        VStack(alignment: .leading, spacing: 10.5) {
            header(L.s("Career in numbers"), "number")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                ForEach(Array(l.shownStats.enumerated()), id: \.element.id) { i, s in
                    VStack(alignment: .leading, spacing: 5.5) {
                        HStack(spacing: 4.5) {
                            CountUpText(stat: s).font(.system(size: i < 2 ? 38 : 30, weight: .black, design: .rounded))
                                .foregroundStyle(i < 2 ? HOF.gold : .white)
                            if s.liveFrom != nil { Circle().fill(Theme.live).frame(width: 6.0, height: 6.0) }
                            if s.disputed == true { I20Icon("asterisk", size: 8, weight: .bold).foregroundStyle(.orange) }
                        }
                        Text(s.label).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2, reservesSpace: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12.5)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(i < 2 ? AnyShapeStyle(LinearGradient(colors: [HOF.goldSoft, DS.s1], startPoint: .topLeading, endPoint: .bottomTrailing)) : AnyShapeStyle(DS.s1)))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(i < 2 ? HOF.gold.opacity(0.3) : Theme.cardStroke))
                }
            }
        }
    }

    private func cabinet(_ l: Legend) -> some View {
        let items = l.titles.flatMap(\.items).filter { $0.count > 0 && !$0.nameEn.lowercased().hasPrefix("all trophies") }
        return VStack(alignment: .leading, spacing: 10.5) {
            HStack {
                header(L.s("Trophy cabinet"), "trophy.fill")
                Spacer()
                if let all = l.titles.flatMap(\.items).first(where: { $0.nameEn.lowercased().hasPrefix("all trophies") }) {
                    Text(L.f("%d trophies", all.count)).font(.rounded(13, .heavy)).foregroundStyle(HOF.gold)
                }
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 9) {
                    ForEach(items, id: \.nameEn) { t in TrophyTile(item: t, sport: l.sport, open: $openTrophy) }
                }
            }
            if let o = openTrophy, let t = items.first(where: { $0.nameEn == o }), !t.years.isEmpty {
                Text((L.isArabic ? t.nameAr : t.nameEn) + ": " + t.years).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                    .transition(.opacity)
            }
        }
        .animation(Theme.ease, value: openTrophy)
    }

    private func moments(_ l: Legend) -> some View {
        VStack(alignment: .leading, spacing: 10.5) {
            header(L.s("Signature moments"), "sparkles")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(l.moments.enumerated()), id: \.offset) { i, m in
                    HStack(alignment: .top, spacing: 12.5) {
                        VStack(spacing: 0) {
                            Circle().fill(HOF.gold).frame(width: 10, height: 10).padding(.top, 5.5)
                            if i < l.moments.count - 1 { Rectangle().fill(HOF.gold.opacity(0.3)).frame(width: 2).frame(maxHeight: .infinity) }
                        }
                        .frame(width: 10.5)
                        VStack(alignment: .leading, spacing: 3.0) {
                            Text(String(m.year)).font(.system(size: 19.5, weight: .black, design: .rounded)).foregroundStyle(HOF.gold).monospacedDigit()
                            Text(m.text).font(.rounded(15, .semibold)).foregroundStyle(.white.opacity(0.88)).fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(.bottom, 14.5)
                    }
                }
            }
            .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
        }
    }

    private func records(_ l: Legend) -> some View {
        VStack(alignment: .leading, spacing: 10.5) {
            header(L.s("Records held"), "medal.fill")
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(l.records.enumerated()), id: \.offset) { i, r in
                    if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    HStack(alignment: .top, spacing: 10.5) {
                        Image("trophy_medal").resizable().scaledToFit().frame(width: 23.5, height: 23.5)
                        Text(L.isArabic ? r.ar : r.en).font(.rounded(15, .semibold)).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 10)
                }
            }
            .padding(.horizontal, 12.5)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(DS.s1))
        }
    }

    private func careerPath(_ l: Legend) -> some View {
        VStack(alignment: .leading, spacing: 10.5) {
            header(L.s("Career path"), "point.topleft.down.to.point.bottomright.curvepath.fill")
            VStack(spacing: 7.5) {
                ForEach(Array(l.clubPath.enumerated()), id: \.offset) { _, c in
                    HStack(spacing: 10.5) {
                        Text(Self.monogram(c.team)).font(.rounded(13, .black)).foregroundStyle(HOF.gold)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(HOF.goldSoft))
                            .overlay(Circle().strokeBorder(HOF.gold.opacity(0.4)))
                        Text(c.team).font(.rounded(16, .bold)).lineLimit(1)
                        Spacer()
                        Text(c.years).font(.num(13, .bold)).foregroundStyle(Theme.secondary).monospacedDigit()
                    }
                    .padding(9)
                    .background(RoundedRectangle(cornerRadius: 14.5, style: .continuous).fill(DS.s1))
                }
            }
        }
    }

    static func monogram(_ team: String) -> String {
        let words = team.split(separator: " ").filter { $0.first?.isLetter == true && $0.count > 2 || $0.allSatisfy(\.isUppercase) }
        let letters = words.prefix(2).compactMap(\.first)
        return letters.isEmpty ? String(team.prefix(2)).uppercased() : String(letters).uppercased()
    }

    @ViewBuilder
    private func rivalries(_ l: Legend) -> some View {
        let ms = store.matchups.filter { $0.a == l.id || $0.b == l.id }
        if !ms.isEmpty {
            VStack(alignment: .leading, spacing: 10.5) {
                header(L.s("Rivalries"), "bolt.fill")
                ForEach(ms) { m in
                    Button { matchup = m } label: { RivalryCard(matchup: m, height: 144) }.buttonStyle(EditorialPress())
                }
            }
        }
    }

    @ViewBuilder
    private func share(_ l: Legend) -> some View {
        if let img = shareImage {
            ShareLink(item: img, preview: SharePreview(l.name, image: img)) {
                Label(L.s("Share legend card"), systemImage: "square.and.arrow.up")
                    .font(.serif(17)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 12.5)
                    .background(Capsule().fill(HOF.gold))
            }
        }
    }

    private func latestAsOf(_ l: Legend) -> String {
        let d = l.stats.map(\.asOf).max() ?? (store.file?.researchedOn ?? "")
        return LegendDate.pretty(d)
    }
}

/// Big number that counts up once when it appears (instant with Reduce Motion).
struct CountUpText: View {
    let stat: LegendStat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown: Double? = nil
    var body: some View {
        Text(text).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            .task(id: stat.value) {
                guard !reduceMotion, stat.value >= 10, stat.value == stat.value.rounded() else { shown = nil; return }
                let steps = 22
                for k in 1...steps {
                    let t = Double(k) / Double(steps)
                    shown = (stat.value * (1 - pow(1 - t, 3))).rounded()
                    try? await Task.sleep(for: .milliseconds(28))
                    if Task.isCancelled { return }
                }
                shown = nil
            }
    }
    private var text: String {
        guard let v = shown else { return stat.display }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = L.language.locale; f.maximumFractionDigits = 0
        return f.string(from: NSNumber(value: v)) ?? "\(Int(v))"
    }
}

struct TrophyTile: View {
    let item: TitleItem
    let sport: String
    @Binding var open: String?
    var body: some View {
        Button { open = open == item.nameEn ? nil : item.nameEn } label: {
            VStack(spacing: 5.5) {
                ZStack(alignment: .topTrailing) {
                    Image(TrophyArt.image(for: item.nameEn, sport: sport)).resizable().scaledToFit().frame(width: 70.5, height: 70.5)
                        .shadow(color: HOF.gold.opacity(0.35), radius: 9, y: 2)
                    Text("×\(item.count)").font(.rounded(13, .black)).foregroundStyle(.black)
                        .padding(.horizontal, 5.5).padding(.vertical, 2).background(Capsule().fill(HOF.gold)).offset(x: 9, y: -3.5)
                }
                Text(L.isArabic ? item.nameAr : item.nameEn).font(.rounded(12, .bold)).multilineTextAlignment(.center)
                    .lineLimit(2, reservesSpace: true).frame(width: 93.5)
            }
            .padding(.vertical, 10.5).padding(.horizontal, 5.5)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(LinearGradient(colors: [DS.s2, DS.night], startPoint: .top, endPoint: .bottom)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(open == item.nameEn ? HOF.gold.opacity(0.7) : Theme.cardStroke))
        }
        .buttonStyle(.plain)
    }
}

/// Share card in our style (no URL): portrait, epithet, name, top numbers, i20 wordmark.
@MainActor
enum LegendShare {
    static func render(_ l: Legend) -> Image? {
        let photo = URL(string: l.photo.url).flatMap { ImageCache.shared.cached($0) }
        let card = VStack(alignment: .leading, spacing: 9) {
            ZStack(alignment: .bottomLeading) {
                Group {
                    if let photo { Image(uiImage: photo).resizable().scaledToFill().saturation(0.25).contrast(1.12) }
                    else { DS.s2 }
                }
                .frame(width: 540, height: 504).clipped()
                LinearGradient(colors: [.clear, HOF.ink], startPoint: .center, endPoint: .bottom)
                VStack(alignment: .leading, spacing: 5.5) {
                    if let e = l.epithet { Text("“\(e)”").font(.system(size: 27, weight: .semibold, design: .serif)).italic().foregroundStyle(HOF.gold) }
                    Text(l.name).font(.system(size: 48.5, weight: .black, design: .rounded)).foregroundStyle(.white)
                }
                .padding(25.5)
            }
            HStack(spacing: 16.5) {
                ForEach(l.shownStats.prefix(3)) { s in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.display).font(.system(size: 36, weight: .black, design: .rounded)).foregroundStyle(HOF.gold)
                        Text(s.label).font(.system(size: 14.5, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.7)).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, 25.5)
            HStack {
                Text("i24 Sports · " + L.s("Hall of Fame")).font(.system(size: 16.5, weight: .heavy, design: .rounded)).foregroundStyle(Theme.brand)
                Spacer()
            }
            .padding(.horizontal, 25.5).padding(.bottom, 21.5)
        }
        .frame(width: 540)
        .background(HOF.ink)
        let r = ImageRenderer(content: card)
        r.scale = 2
        return r.uiImage.map { Image(uiImage: $0) }
    }
}

// MARK: - Quiz game

struct LegendsQuizView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(DataStore.self) private var data
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.i20Main) private var isMain

    enum Mode: String, CaseIterable, Identifiable {
        case more, guess, career, year
        var id: String { rawValue }
        var title: String {
            switch self { case .more: L.s("Who has more"); case .guess: L.s("Guess the legend"); case .career: L.s("Career path"); case .year: L.s("Year quiz") }
        }
        var icon: String {
            switch self { case .more: "arrow.up.arrow.down"; case .guess: "eye.slash.fill"; case .career: "point.topleft.down.to.point.bottomright.curvepath.fill"; case .year: "calendar" }
        }
    }

    struct Q: Identifiable {
        let id = UUID()
        let prompt: String
        var pair: (Legend, Legend, Double, Double, String)? = nil   // who-has-more: a, b, values, display label
        var options: [String] = []                                   // ids (legend modes) or years
        var subject: Legend? = nil
        var clue: [String] = []
        let answer: String
        let fact: String
    }

    @State private var mode: Mode? = nil
    @State private var qs: [Q] = []
    @State private var i = 0
    @State private var score = 0
    @State private var streak = 0
    @State private var best = 0
    @State private var picked: String?
    @State private var timeLeft: Double = 10
    @State private var timer = true
    @State private var reveal: CGFloat = 0
    @State private var result: Image?
    /// Build 10 (Q2): right/wrong per question, shown as the answers row on the result.
    @State private var answers: [Bool] = []
    @State private var daily = false

    var body: some View {
        ZStack {
            if !isMain { LinearGradient(colors: [HOF.ink, Color.black], startPoint: .top, endPoint: .bottom).ignoresSafeArea() }
            if let mode {
                if i < qs.count { game(mode) } else { results(mode) }
            } else {
                menu
            }
        }
        .overlay(alignment: .topTrailing) {
            HStack(spacing: 7.5) {
                IntroInfoButton(tip: .quiz, size: 36)
                if !isMain { CircleIconButton(systemImage: "xmark", size: 36) { dismiss() } }
            }
            .padding(.trailing, 14.5).padding(.top, 5.5)
        }
        .preferredColorScheme(.dark)
        #if DEBUG
        .task {
            if let m = UserDefaults.standard.string(forKey: "quizmode").flatMap(Mode.init(rawValue:)) {
                start(m)
                if UserDefaults.standard.bool(forKey: "quizreveal"), let q = qs.first { try? await Task.sleep(for: .seconds(2)); choose(q.answer) }
                if UserDefaults.standard.bool(forKey: "quizresult") {
                    // Q2 result screen: 7 of 10 right.
                    answers = (0..<qs.count).map { $0 % 3 != 2 }; score = answers.filter { $0 }.count * 100; i = qs.count
                }
            }
        }
        #endif
    }

    // MARK: menu

    // Build 10 (approved Q1): today's challenge on top (one mode a day, rotating), then the four modes with your
    // best score, the timer switch, and your streak / badges. Everything inline (no sheets).
    private static var todayMode: Mode { Mode.allCases[(Calendar.current.ordinality(of: .day, in: .year, for: Date()) ?? 0) % Mode.allCases.count] }
    private static func bestKey(_ m: Mode) -> String { "i20.quiz.best." + m.rawValue }
    private static var dailyStreak: Int { UserDefaults.standard.integer(forKey: "i20.quiz.dailyStreak") }
    private static var playedToday: Bool { UserDefaults.standard.string(forKey: "i20.quiz.dailyDay") == QuizDay.today }

    private var menu: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12.5) {
                if isMain {
                    MainTitle(title: L.s("Quiz"), glyph: "quiz", tint: HOF.gold, subtitle: L.f("Legends of %d sports · a new challenge every day", Set(store.all.map(\.sport)).count))
                } else {
                    Text(L.s("Legends Quiz")).font(.system(size: 36, weight: .black, design: .rounded)).padding(.top, 45)
                }
                dailyCard
                Toggle(isOn: $timer) { Label(L.s("10-second timer"), systemImage: "timer").font(.rounded(16, .bold)) }
                    .tint(HOF.gold).padding(.horizontal, 14.5).frame(height: 48.5).glassCard(radius: 18)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
                    ForEach(Mode.allCases) { m in
                        Button { start(m) } label: {
                            VStack(alignment: .leading, spacing: 7.5) {
                                I20Icon(m.icon, size: 19.5, weight: .bold).foregroundStyle(HOF.gold)
                                    .frame(width: 41.5, height: 41.5).background(Circle().fill(HOF.goldSoft))
                                // Build 10: titles and subtitles reserve two lines each so all four cards line up.
                                Text(m.title).font(.serif(19)).lineLimit(2, reservesSpace: true).minimumScaleFactor(0.8)
                                    .frame(maxWidth: .infinity, alignment: .topLeading)
                                let b = UserDefaults.standard.integer(forKey: Self.bestKey(m))
                                Text(b > 0 ? L.f("Best %d/10", b) : subtitle(m)).font(.rounded(12, .semibold)).foregroundStyle(Theme.secondary)
                                    .lineLimit(2, reservesSpace: true).frame(maxWidth: .infinity, alignment: .topLeading)
                            }
                            .frame(maxWidth: .infinity, minHeight: 135, alignment: .topLeading)
                            .padding(12.5)
                            .glassCard(radius: 21.5)
                        }
                        .buttonStyle(PressableRowStyle())
                    }
                }
                badges
            }
            .padding(.horizontal, 14.5).padding(.bottom, 36)
        }
        .scrollIndicators(.hidden)
    }

    private var dailyCard: some View {
        let m = Self.todayMode
        let faces = Array(store.all.shuffledDaily().prefix(5))
        let mins = Int(Calendar.current.startOfDay(for: Date().addingTimeInterval(86400)).timeIntervalSinceNow / 60)
        return VStack(alignment: .leading, spacing: 10.5) {
            Text(L.s("Daily 10") + " · " + Date().formatted(.dateTime.weekday(.abbreviated).month(.abbreviated).day().locale(L.language.locale))).font(.rounded(12, .heavy)).foregroundStyle(HOF.gold)
            Text(L.f("Today's challenge: %@", m.title)).font(.serif(26)).lineLimit(2).minimumScaleFactor(0.8)
            HStack(spacing: 7.5) {
                if Self.dailyStreak > 0 { Label(L.f("Streak %d days", Self.dailyStreak), systemImage: "flame.fill").font(.rounded(13, .heavy)).foregroundStyle(.orange).padding(.horizontal, 9).frame(height: 27).background(Capsule().fill(Color.orange.opacity(0.14))) }
                Label(L.f("%dh %dm left", mins / 60, mins % 60), systemImage: "clock").font(.rounded(13, .bold)).foregroundStyle(Theme.secondary).padding(.horizontal, 9).frame(height: 27).background(Capsule().fill(Color.white.opacity(0.07)))
            }
            HStack {
                HStack(spacing: -10) {
                    ForEach(faces) { l in GradedPortrait(legend: l, corner: 17).frame(width: 30.5, height: 30.5).clipShape(Circle()).overlay(Circle().strokeBorder(Color.black, lineWidth: 2)) }
                }
                Text(L.s("10 questions")).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).padding(.leading, 5.5)
                Spacer()
                Button { start(m, daily: true) } label: {
                    Label(Self.playedToday ? L.s("Play again") : L.s("Play"), systemImage: "gamecontroller.fill").font(.rounded(17, .heavy)).foregroundStyle(.black)
                        .padding(.horizontal, 16.5).frame(height: 41.5).background(Capsule().fill(HOF.gold))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14.5)
        .background(RoundedRectangle(cornerRadius: 25.5, style: .continuous).fill(LinearGradient(colors: [HOF.gold.opacity(0.28), DS.s1.opacity(0.4)], startPoint: .topLeading, endPoint: .bottomTrailing)))
        .glassCard(radius: 25.5)
    }

    private var badges: some View {
        let b: [(String, String, Bool)] = [("flame.fill", L.s("7 days in a row"), Self.dailyStreak >= 7),
                                           ("checkmark.seal.fill", L.s("Perfect 10"), Mode.allCases.contains { UserDefaults.standard.integer(forKey: Self.bestKey($0)) >= 10 }),
                                           ("bolt.fill", L.s("All four modes"), Mode.allCases.allSatisfy { UserDefaults.standard.integer(forKey: Self.bestKey($0)) > 0 }),
                                           ("crown.fill", L.s("Legend judge"), Mode.allCases.allSatisfy { UserDefaults.standard.integer(forKey: Self.bestKey($0)) >= 8 })]
        return VStack(alignment: .leading, spacing: 9) {
            HStack {
                Text(L.s("Badges")).font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary)
                Spacer()
                Text(L.f("%d of %d", b.filter(\.2).count, b.count)).font(.rounded(13, .bold)).foregroundStyle(Theme.tertiary)
            }
            HStack(spacing: 9) {
                ForEach(Array(b.enumerated()), id: \.offset) { _, x in
                    VStack(spacing: 5.5) {
                        I20Icon(x.0, size: 18, weight: .bold).foregroundStyle(x.2 ? .black : Theme.tertiary)
                            .frame(width: 46.5, height: 46.5).background(Circle().fill(x.2 ? HOF.gold : Color.white.opacity(0.07)))
                        Text(x.1).font(.rounded(11, .bold)).foregroundStyle(x.2 ? .white : Theme.tertiary).multilineTextAlignment(.center).lineLimit(2)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(12.5).glassCard(radius: 21.5)
    }

    private func subtitle(_ m: Mode) -> String {
        switch m {
        case .more: L.s("Pick the legend with the bigger number")
        case .guess: L.s("Name the blurred legend")
        case .career: L.s("Whose career path is this?")
        case .year: L.s("When did it happen?")
        }
    }

    // MARK: game

    private func game(_ m: Mode) -> some View {
        let q = qs[i]
        return VStack(spacing: 12.5) {
            topBar
            Text(q.prompt).font(.serif(22)).multilineTextAlignment(.center).lineLimit(3).minimumScaleFactor(0.8)
                .padding(.horizontal, 9)
            Group {
                switch m {
                case .more: moreCards(q)
                case .guess: guessView(q)
                case .career: careerView(q)
                case .year: yearView(q)
                }
            }
            .frame(maxHeight: .infinity)
            if picked != nil {
                VStack(spacing: 9) {
                    Text(q.fact).font(.rounded(15, .semibold)).foregroundStyle(.white.opacity(0.85)).multilineTextAlignment(.center)
                    Button { next() } label: {
                        Text(i + 1 < qs.count ? L.s("Next") : L.s("See results")).font(.serif(18)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 13.5).background(Capsule().fill(HOF.gold))
                    }
                    .buttonStyle(.plain)
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, 14.5).padding(.top, 45).padding(.bottom, 14.5)
        .animation(Theme.ease, value: picked)
        .task(id: i) {
            guard timer, picked == nil else { return }
            timeLeft = 10
            while timeLeft > 0, picked == nil, !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                timeLeft -= 0.25
            }
            if picked == nil, !Task.isCancelled { choose("__timeout__") }
        }
    }

    private var topBar: some View {
        HStack(spacing: 10.5) {
            if timer {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.12), lineWidth: 4)
                    Circle().trim(from: 0, to: max(0, timeLeft / 10)).stroke(timeLeft < 3 ? Theme.live : HOF.gold, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text("\(Int(ceil(timeLeft)))").font(.num(13, .black)).monospacedDigit()
                }
                .frame(width: 32.5, height: 32.5)
            }
            VStack(alignment: .leading, spacing: 4.5) {
                HStack {
                    Text(L.f("Question %d of %d", i + 1, qs.count)).font(.rounded(12, .bold)).foregroundStyle(Theme.secondary)
                    Spacer()
                    HStack(spacing: 3.0) {
                        Image(systemName: "flame.fill").foregroundStyle(streak >= 2 ? .orange : Theme.tertiary)
                        Text("\(streak)").monospacedDigit()
                    }
                    .font(.rounded(14, .black))
                    Text(L.f("%d pts", score)).font(.num(14, .black)).foregroundStyle(HOF.gold).monospacedDigit()
                }
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.1))
                        Capsule().fill(HOF.gold).frame(width: g.size.width * CGFloat(i + (picked == nil ? 0 : 1)) / CGFloat(max(qs.count, 1)))
                    }
                }
                .frame(height: 5.5)
            }
        }
        .padding(.trailing, 45)
    }

    private func moreCards(_ q: Q) -> some View {
        guard let p = q.pair else { return AnyView(EmptyView()) }
        let (a, b, va, vb, _) = p
        let mx = max(va, vb, 1)
        return AnyView(HStack(spacing: 10.5) {
            ForEach(0..<2, id: \.self) { k in
                let l = k == 0 ? a : b
                let v = k == 0 ? va : vb
                Button { choose(l.id) } label: {
                    ZStack(alignment: .bottom) {
                        GradedPortrait(legend: l, corner: 26)
                        LinearGradient(colors: [.clear, HOF.ink.opacity(0.95)], startPoint: .center, endPoint: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: 23.5, style: .continuous))
                        VStack(spacing: 5.5) {
                            if picked != nil {
                                Text(Self.format(v)).font(.system(size: 30.5, weight: .black, design: .rounded)).foregroundStyle(l.id == q.answer ? HOF.gold : .white)
                                    .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).frame(maxWidth: .infinity).transition(.opacity)
                                Capsule().fill(l.id == q.answer ? HOF.gold : Color.white.opacity(0.4))
                                    .frame(width: 108 * CGFloat(v / mx) * reveal, height: 5.5)
                            }
                            Text(l.name).font(.serif(18)).lineLimit(2).multilineTextAlignment(.center).minimumScaleFactor(0.7)
                            HStack(spacing: 4.5) {
                                FlagView(url: l.flagURL, height: 9)
                                if let e = l.eraText { Text(e).font(.rounded(12, .bold)).foregroundStyle(.white.opacity(0.75)) }
                            }
                        }
                        .padding(12.5)
                    }
                    .overlay(RoundedRectangle(cornerRadius: 23.5, style: .continuous).strokeBorder(borderColor(l.id, q), lineWidth: 3))
                    .scaleEffect(picked == l.id ? 1.02 : 1)
                }
                .buttonStyle(.plain)
                .disabled(picked != nil)
            }
        })
    }

    private func borderColor(_ id: String, _ q: Q) -> Color {
        guard let p = picked else { return HOF.gold.opacity(0.25) }
        if id == q.answer { return Theme.brand }
        if id == p { return Theme.live }
        return .clear
    }

    private func guessView(_ q: Q) -> some View {
        VStack(spacing: 10.5) {
            if let s = q.subject {
                GradedPortrait(legend: s, corner: 26, blur: picked == nil ? 18 : 0)
                    .frame(maxWidth: .infinity).frame(height: 270)
                    .overlay(RoundedRectangle(cornerRadius: 23.5, style: .continuous).strokeBorder(HOF.gold.opacity(0.25)))
                    .animation(.easeOut(duration: 0.5), value: picked)
            }
            optionGrid(q) { id in store.legends[id]?.name ?? id }
        }
    }

    private func careerView(_ q: Q) -> some View {
        VStack(spacing: 10.5) {
            VStack(alignment: .leading, spacing: 7.5) {
                ForEach(Array(q.clue.enumerated()), id: \.offset) { k, c in
                    HStack(spacing: 9) {
                        Text("\(k + 1)").font(.rounded(13, .black)).foregroundStyle(.black).frame(width: 23.5, height: 23.5).background(Circle().fill(HOF.gold))
                        Text(c).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                        Spacer()
                    }
                }
            }
            .padding(14.5)
            .frame(maxWidth: .infinity, minHeight: 198, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 21.5, style: .continuous).fill(DS.s1))
            optionGrid(q) { id in store.legends[id]?.name ?? id }
        }
    }

    private func yearView(_ q: Q) -> some View {
        VStack(spacing: 10.5) {
            if let s = q.subject {
                HStack(spacing: 12.5) {
                    GradedPortrait(legend: s, corner: 20).frame(width: 99, height: 126)
                    VStack(alignment: .leading, spacing: 5.5) {
                        Text(s.name).font(.serif(20))
                        Text(q.clue.first ?? "").font(.rounded(16, .semibold)).foregroundStyle(.white.opacity(0.85)).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(12.5)
                .frame(minHeight: 198)
                .background(RoundedRectangle(cornerRadius: 21.5, style: .continuous).fill(DS.s1))
            }
            optionGrid(q) { $0 }
        }
    }

    private func optionGrid(_ q: Q, label: @escaping (String) -> String) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 9), GridItem(.flexible(), spacing: 9)], spacing: 9) {
            ForEach(q.options, id: \.self) { o in
                Button { choose(o) } label: {
                    Text(label(o)).font(.rounded(16, .heavy)).lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, minHeight: 52.5)
                        .background(RoundedRectangle(cornerRadius: 16.5, style: .continuous).fill(fill(o, q)))
                        .overlay(RoundedRectangle(cornerRadius: 16.5, style: .continuous).strokeBorder(HOF.gold.opacity(picked == nil ? 0.25 : 0)))
                }
                .buttonStyle(.plain)
                .disabled(picked != nil)
            }
        }
    }

    private func fill(_ o: String, _ q: Q) -> Color {
        guard let p = picked else { return DS.s1 }
        if o == q.answer { return Theme.brand.opacity(0.55) }
        if o == p { return Theme.live.opacity(0.55) }
        return DS.night
    }

    // MARK: results

    private var correct: Int { answers.filter { $0 }.count }

    // Build 10 (approved Q2): the result inline — score ring (x/10), new best, the answers row, then share / next.
    private func results(_ m: Mode) -> some View {
        let prev = UserDefaults.standard.integer(forKey: Self.bestKey(m))
        return ScrollView {
            VStack(spacing: 14.5) {
                ZStack {
                    Circle().stroke(Color.white.opacity(0.1), lineWidth: 12)
                    Circle().trim(from: 0, to: CGFloat(correct) / CGFloat(max(qs.count, 1))).stroke(HOF.gold, style: StrokeStyle(lineWidth: 12, lineCap: .round)).rotationEffect(.degrees(-90))
                    VStack(spacing: 0) {
                        Text("\(correct)").font(.system(size: 57.5, weight: .black, design: .rounded)) + Text("/\(qs.count)").font(.system(size: 23.5, weight: .heavy, design: .rounded)).foregroundColor(Theme.secondary)
                        if correct > prev { Text(L.s("New best")).font(.rounded(13, .heavy)).foregroundStyle(HOF.gold) }
                    }
                }
                .frame(width: 162, height: 162).padding(.top, 45)
                Text(rank.title).font(.serif(30)).foregroundStyle(HOF.gold)
                Text(L.f("%d points · %@", score, m.title)).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
                HStack(spacing: 7.5) {
                    if best > 1 { Label(L.f("Best streak %d", best), systemImage: "flame.fill").font(.rounded(13, .heavy)).foregroundStyle(.orange).padding(.horizontal, 9).frame(height: 27).background(Capsule().fill(Color.orange.opacity(0.14))) }
                    if daily, Self.dailyStreak > 0 { Label(L.f("Streak %d days", Self.dailyStreak), systemImage: "calendar").font(.rounded(13, .heavy)).foregroundStyle(HOF.gold).padding(.horizontal, 9).frame(height: 27).background(Capsule().fill(HOF.goldSoft)) }
                }
                VStack(alignment: .leading, spacing: 7.5) {
                    Text(L.s("Your answers")).font(.rounded(13, .heavy)).foregroundStyle(Theme.secondary)
                    HStack(spacing: 5.5) {
                        ForEach(Array(answers.enumerated()), id: \.offset) { k, ok in
                            Text("\(k + 1)").font(.num(14, .heavy)).foregroundStyle(.black).frame(maxWidth: .infinity).frame(height: 28.5)
                                .background(RoundedRectangle(cornerRadius: 7.5, style: .continuous).fill(ok ? Color(red: 0.3, green: 0.85, blue: 0.5) : Color(red: 1, green: 0.42, blue: 0.35)))
                        }
                    }
                    .environment(\.layoutDirection, .leftToRight)
                }
                .padding(12.5).glassCard(radius: 19.5)
                if let img = result {
                    ShareLink(item: img, preview: SharePreview(rank.title, image: img)) {
                        Label(L.s("Share result"), systemImage: "square.and.arrow.up").font(.serif(17)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 13.5).background(Capsule().fill(HOF.gold))
                    }
                }
                HStack(spacing: 9) {
                    Button { start(m) } label: {
                        Text(L.s("Play again")).font(.serif(17)).frame(maxWidth: .infinity).padding(.vertical, 13.5).i20Glass(Capsule(), interactive: true)
                    }
                    Button { mode = nil } label: {
                        Text(L.s("Modes")).font(.serif(17)).frame(maxWidth: .infinity).padding(.vertical, 13.5).i20Glass(Capsule(), interactive: true)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(16.5)
        }
        .task {
            result = renderResult(m)
            let d = UserDefaults.standard
            if correct > d.integer(forKey: Self.bestKey(m)) { d.set(correct, forKey: Self.bestKey(m)) }
            if daily, d.string(forKey: "i20.quiz.dailyDay") != QuizDay.today {
                d.set(d.string(forKey: "i20.quiz.dailyDay") == QuizDay.yesterday ? d.integer(forKey: "i20.quiz.dailyStreak") + 1 : 1, forKey: "i20.quiz.dailyStreak")
                d.set(QuizDay.today, forKey: "i20.quiz.dailyDay")
            }
        }
    }

    private var rank: (title: String, art: String) {
        let pct = Double(score) / Double(max(qs.count * 10, 1))
        switch pct {
        case ..<0.3: return (L.s("Rookie"), "medal")
        case ..<0.55: return (L.s("Starter"), "cup")
        case ..<0.75: return (L.s("All-Star"), "goldenball")
        case ..<0.95: return (L.s("Legend"), "continental")
        default: return (L.s("Hall of Famer"), "worldcup")
        }
    }

    private func renderResult(_ m: Mode) -> Image? {
        let card = VStack(spacing: 12.5) {
            Image("trophy_\(rank.art)").resizable().scaledToFit().frame(height: 198)
            Text(rank.title).font(.system(size: 43.5, weight: .black, design: .rounded)).foregroundStyle(HOF.gold)
            Text("\(score) / \(qs.count * 10)").font(.system(size: 64.5, weight: .black, design: .rounded)).foregroundStyle(.white)
            Text(m.title + " · " + L.f("Best streak %d", best)).font(.system(size: 19.5, weight: .bold, design: .rounded)).foregroundStyle(.white.opacity(0.7))
            Text("i24 Sports · " + L.s("Legends Quiz")).font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(Theme.brand).padding(.top, 9)
        }
        .padding(36).frame(width: 540).background(HOF.ink)
        let r = ImageRenderer(content: card); r.scale = 2
        return r.uiImage.map { Image(uiImage: $0) }
    }

    // MARK: logic

    private func choose(_ id: String) {
        guard picked == nil, i < qs.count else { return }
        let q = qs[i]
        picked = id
        let right = id == q.answer
        answers.append(right)
        if right {
            streak += 1; best = max(best, streak)
            score += 10 + (timer ? Int(max(0, timeLeft)) / 2 : 0) - (timer ? 0 : 0)
            score = min(score, qs.count * 10)
            if data.prefs.goalHaptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }

        } else {
            streak = 0
            if data.prefs.goalHaptics { UINotificationFeedbackGenerator().notificationOccurred(.error) }
        }
        reveal = 0
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.7)) { reveal = 1 }
    }

    private func next() { picked = nil; reveal = 0; i += 1 }

    private func start(_ m: Mode, daily: Bool = false) {
        mode = m; i = 0; score = 0; streak = 0; best = 0; picked = nil; result = nil; answers = []; self.daily = daily
        qs = QuizBuilder(store: store).build(m)
    }

    static func format(_ v: Double) -> String {
        if v == v.rounded() { let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = L.language.locale; return f.string(from: NSNumber(value: v)) ?? "\(Int(v))" }
        return String(format: v < 1 ? "%.3f" : "%.1f", v)
    }
}

@MainActor
struct QuizBuilder {
    let store: LegendsStore

    /// Build 19: a mode that runs short (the Hall of Fame keeps 3 legends per sport now) is topped up with
    /// "Guess the legend" questions, so a game always has its 10 questions and never ends at 0.
    func build(_ m: LegendsQuizView.Mode, count: Int = 10) -> [LegendsQuizView.Q] {
        var out: [LegendsQuizView.Q]
        switch m {
        case .more: out = more(count)
        case .guess: out = guess(count)
        case .career: out = career(count)
        case .year: out = year(count)
        }
        if out.count < count, m != .guess {
            let used = Set(out.compactMap { $0.subject?.id })
            out += guess(count * 2).filter { !used.contains($0.answer) }.prefix(count - out.count)
        }
        return Array(out.prefix(count))
    }

    private func more(_ n: Int) -> [LegendsQuizView.Q] {
        var out: [LegendsQuizView.Q] = []
        for mu in store.matchups.shuffled() {
            guard let a = store.legends[mu.a], let b = store.legends[mu.b] else { continue }
            for r in mu.rows.shuffled() {
                guard let w = store.winner(r, mu), let sa = a.stat(r.aKey), let sb = b.stat(r.bKey) else { continue }
                let label = L.isArabic ? r.labelAr : r.labelEn
                let flip = Bool.random()
                out.append(LegendsQuizView.Q(prompt: L.f(r.higherWins ? "Who has more: %@?" : "Who has fewer: %@?", label),
                                 pair: flip ? (b, a, sb.value, sa.value, label) : (a, b, sa.value, sb.value, label),
                                 answer: w ? a.id : b.id,
                                 fact: "\(a.name) \(sa.display) · \(b.name) \(sb.display)"))
                break
            }
            if out.count >= n { break }
        }
        // Build 19: then same-sport pairs on a number both legends carry (counts only: higher is more).
        if out.count < n {
            let bySport = Dictionary(grouping: store.all, by: \.sport)
            var pairs: [(Legend, Legend, LegendStat, LegendStat)] = []
            for (_, ls) in bySport where ls.count >= 2 {
                for x in 0..<ls.count { for y in (x + 1)..<ls.count {
                    let a = ls[x], b = ls[y]
                    for sa in a.shownStats where !sa.key.lowercased().contains("era") && !sa.key.lowercased().contains("avg") {
                        if let sb = b.stat(sa.key), sb.value != 0, sb.value != sa.value, sb.labelEn == sa.labelEn { pairs.append((a, b, sa, sb)); break }
                    }
                } }
            }
            for (a, b, sa, sb) in pairs.shuffled() where out.count < n {
                let flip = Bool.random()
                out.append(LegendsQuizView.Q(prompt: L.f("Who has more: %@?", sa.label),
                                 pair: flip ? (b, a, sb.value, sa.value, sa.label) : (a, b, sa.value, sb.value, sa.label),
                                 answer: sa.value > sb.value ? a.id : b.id,
                                 fact: "\(a.name) \(sa.display) · \(b.name) \(sb.display)"))
            }
        }
        return out
    }

    private func options(for l: Legend, _ k: Int = 4) -> [String] {
        let same = store.all.filter { $0.sport == l.sport && $0.id != l.id }.shuffled()
        let other = store.all.filter { $0.sport != l.sport }.shuffled()
        return ([l.id] + (same + other).prefix(k - 1).map(\.id)).shuffled()
    }

    private func guess(_ n: Int) -> [LegendsQuizView.Q] {
        store.all.shuffled().prefix(n).map { l in
            LegendsQuizView.Q(prompt: L.s("Who is this legend?"), options: options(for: l), subject: l, answer: l.id,
                  fact: [l.epithet.map { "“\($0)”" }, l.name, l.eraText].compactMap { $0 }.joined(separator: " · "))
        }
    }

    private func career(_ n: Int) -> [LegendsQuizView.Q] {
        store.all.filter { $0.mainTeams.count >= 2 }.shuffled().prefix(n).map { l in
            LegendsQuizView.Q(prompt: L.s("Whose career path is this?"), options: options(for: l), clue: l.clubPath.map { "\($0.team)  ·  \($0.years)" }.prefix(6).map { $0 },
                  answer: l.id, fact: l.name + (l.eraText.map { " · " + $0 } ?? ""))
        }
    }

    private func year(_ n: Int) -> [LegendsQuizView.Q] {
        var out: [LegendsQuizView.Q] = []
        let pool = store.all.flatMap { l in l.moments.map { (l, $0) } }.shuffled()
        for (l, m) in pool.prefix(n) {
            var years = Set([m.year])
            for d in [-4, -2, 2, 3, 5, -6].shuffled() where years.count < 4 { years.insert(m.year + d) }
            out.append(LegendsQuizView.Q(prompt: L.s("In which year?"), options: years.sorted().map(String.init), subject: l, clue: [m.text],
                             answer: String(m.year), fact: "\(m.year): \(m.text)"))
        }
        return out
    }
}

private struct OptionalKenBurns: ViewModifier {
    let on: Bool
    func body(content: Content) -> some View {
        if on { content.kenBurns() } else { content }
    }
}


enum QuizDay {
    static func key(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; return f.string(from: d) }
    static var today: String { key(Date()) }
    static var yesterday: String { key(Date().addingTimeInterval(-86400)) }
}

extension Array where Element == Legend {
    /// Same order all day (changes at midnight): a light daily shuffle for the faces on the Daily card.
    func shuffledDaily() -> [Legend] {
        let seed = Calendar.current.ordinality(of: .day, in: .era, for: Date()) ?? 1
        return sorted { (abs($0.id.hashValue2 &+ seed) % 997) < (abs($1.id.hashValue2 &+ seed) % 997) }
    }
}

extension String {
    /// Stable (non-random) hash for daily ordering.
    var hashValue2: Int { unicodeScalars.reduce(5381) { ($0 &<< 5) &+ $0 &+ Int($1.value) } }
}


/// Build 25 (owner): the visible, tappable "Ranking: <magazine, year> · Stats: <site>" line — opens the article it came from.
struct LegendSourceLine: View {
    let list: LegendList
    var prefix: String = ""
    @Environment(\.openURL) private var openURL
    var body: some View {
        Button { if let u = list.sourceURL { openURL(u) } } label: {
            Label { Text(prefix + list.sourceLine).underline(true, color: HOF.gold.opacity(0.4)) } icon: { I20Icon("checkmark.seal.fill", size: 11, weight: .bold) }
                .font(.rounded(12, .semibold)).foregroundStyle(HOF.gold.opacity(0.9)).lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(prefix + list.sourceLine)
        .accessibilityHint(list.article)
    }
}

/// Build 25: one published list — its source line, its note, then the legends in the article's order (ties share a
/// rank). Build 26: shown as a cover rail; a cover opens the list as stories (`onPick` is kept for callers that
/// want a profile instead).
struct LegendListBlock: View {
    let list: LegendList
    var limit: Int = 10
    var onPick: ((Legend) -> Void)? = nil
    @Environment(LegendsStore.self) private var store
    @State private var story: LegendStory?
    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            LegendSourceLine(list: list)
            if let n = list.noteEn, !L.isArabic { Text(n).font(.rounded(11.5, .medium)).foregroundStyle(Theme.tertiary).fixedSize(horizontal: false, vertical: true) }
            LegendCoverRail(list: list, limit: max(limit, 10)) { i in
                if let onPick, let m = store.members(list)[safe: i] { onPick(m.0) } else { story = store.story(for: list, start: i) }
            }
        }
        .legendStory($story)
    }
}

/// Build 25 (owner): a Legends section on every league page — the league's own list, else its sport's list.
/// Build 26: a cover banner in the league's colour, the source line, and the full top 10 as a cover rail; any
/// cover (or "Stories") opens the list as stories.
struct LeagueLegendsSection: View {
    let leagueKey: String
    @Environment(LegendsStore.self) private var store
    @State private var story: LegendStory?
    var body: some View {
        if let list = store.list(forLeague: leagueKey) {
            let tint = LegendPalette.tint(league: leagueKey, sport: list.sport)
            VStack(alignment: .leading, spacing: 11) {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L.s("Hall of Fame").uppercased()).font(.system(size: 10.5, weight: .heavy)).kerning(L.isArabic ? 0 : 1.6)
                            .foregroundStyle(HOF.gold).lineLimit(1).minimumScaleFactor(0.8)
                        Text(L.f("%@ legends", list.title)).font(.system(size: 21, weight: .semibold, design: .serif)).foregroundStyle(.white)
                            .lineLimit(2).minimumScaleFactor(0.75)
                    }
                    Spacer(minLength: 6)
                    StoriesButton { story = store.story(for: list, start: 0) }
                }
                LegendSourceLine(list: list)
                LegendCoverRail(list: list, bleed: 14) { i in story = store.story(for: list, start: i) }
            }
            .padding(14)
            .background {
                ZStack {
                    RoundedRectangle(cornerRadius: 19.5, style: .continuous).fill(DS.s1)
                    RoundedRectangle(cornerRadius: 19.5, style: .continuous)
                        .fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.12), .clear], startPoint: .topLeading, endPoint: .bottom))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 19.5, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(HOF.gold.opacity(0.22)))
            .legendStory($story)
        }
    }
}
