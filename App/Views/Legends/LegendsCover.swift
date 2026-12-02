import SwiftUI
import UIKit

// Build 26 (owner, approved "magazine cover" direction): every Legends surface is an editorial cover. A legend's
// photo fills the frame (slow Ken Burns / parallax, both off with Reduce Motion), the list rank is a huge gold
// numeral, then the name, the key numbers and the list's source line ("Ranking: <magazine, year> · Stats: <site>").
// Lists open as stories (progress bars on top, tap or swipe, mirrored in Arabic). No haptics, no sounds.
// The data is never changed here: ranks, ties, unranked lists and sources come straight from legends.json.

// MARK: - Strings (Legends-only keys, all 5 languages; English is the key)

enum LX {
    /// key → [ar, tr, fr, es]
    static let t: [String: [String]] = [
        "No.": ["المرتبة", "No.", "N°", "N.º"],
        "Stories": ["قصص", "Hikâyeler", "Stories", "Historias"],
        "Open profile": ["افتح الملف", "Profili aç", "Voir le profil", "Ver perfil"],
        "Legend %d of %d": ["الأسطورة %d من %d", "Efsane %d / %d", "Légende %d sur %d", "Leyenda %d de %d"],
        "Next legend": ["الأسطورة التالية", "Sonraki efsane", "Légende suivante", "Siguiente leyenda"],
        "Previous legend": ["الأسطورة السابقة", "Önceki efsane", "Légende précédente", "Leyenda anterior"],
        "On the lists": ["في القوائم", "Listelerde", "Dans les classements", "En las listas"],
        "Tap or swipe for the next legend": ["انقر أو اسحب للأسطورة التالية", "Sonraki efsane için dokun veya kaydır",
                                             "Touchez ou balayez pour la légende suivante", "Toca o desliza para la siguiente leyenda"],
        "Selected": ["مختار", "Seçildi", "Sélection", "Seleccionado"],
        "Close": ["إغلاق", "Kapat", "Fermer", "Cerrar"],
    ]

    static func s(_ key: String) -> String {
        guard let row = t[key] else { return L.s(key) }
        switch L.language.resolved {
        case .arabic: return row[0]
        case .turkish: return row[1]
        case .french: return row[2]
        case .spanish: return row[3]
        default: return key
        }
    }

    static func f(_ key: String, _ args: CVarArg...) -> String {
        String(format: s(key), locale: L.language.locale, arguments: args)
    }
}

// MARK: - Palette (league colour, else the sport's own)

extension LegendText {
    /// Epithet in the language's quotation marks (Arabic «…», others “…”).
    static func quoted(_ s: String) -> String { L.isArabic ? "«\(s)»" : "“\(s)”" }
}

enum LegendPalette {
    static func sportHex(_ s: String) -> String {
        switch s {
        case "soccer": return "0F6E4C"
        case "basketball": return "C4521C"
        case "football": return "6B4320"
        case "hockey": return "2F5A78"
        case "baseball": return "9A2131"
        case "tennis": return "5F8A1E"
        case "boxing": return "8E1616"
        case "mma": return "741424"
        case "racing": return "B3141E"
        case "golf": return "1E6640"
        case "athletics": return "B5591D"
        case "swimming": return "0F628F"
        case "gymnastics": return "5E2C8A"
        case "cricket": return "1D5C63"      // build 30
        case "rugby": return "6B5421"
        default: return "4A4F55"
        }
    }

    /// Too-dark league colours (Libertadores #1C1C1C) give way to the sport's colour so the gradient still reads.
    private static func usable(_ hex: String) -> Bool {
        guard let v = UInt64(hex, radix: 16) else { return false }
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return max(r, g, b) > 0.22
    }

    static func tint(sport: String) -> Color { Color(hex: sportHex(sport)) }

    static func tint(league key: String, sport: String) -> Color {
        if let h = LeagueCatalog.league(key)?.colorHex, usable(h) { return Color(hex: h) }
        return tint(sport: sport)
    }

    static func tint(list: LegendList?, sport: String) -> Color {
        if let list {
            for k in list.leagues { if let h = LeagueCatalog.league(k)?.colorHex, usable(h) { return Color(hex: h) } }
            return tint(sport: list.sport)
        }
        return tint(sport: sport)
    }

    static let goldInk = LinearGradient(colors: [Color(hex: "F6E3B4"), HOF.gold, Color(hex: "B8975A")], startPoint: .top, endPoint: .bottom)
}

// MARK: - Store helpers (read-only views of the published lists)

extension LegendsStore {
    func listsContaining(_ id: String) -> [LegendList] { lists.filter { $0.entries.contains { $0.id == id } } }

    /// The list a legend is best known by: a sport-level list first (then the best rank), else any list.
    func primaryPlacement(_ id: String) -> (list: LegendList, entry: LegendList.Entry)? {
        let ls = listsContaining(id)
        let ordered = ls.filter(isSportLevel) + ls.filter { !isSportLevel($0) }
        guard let l = ordered.first, let e = l.entries.first(where: { $0.id == id }) else { return nil }
        return (l, e)
    }

    func isTied(_ list: LegendList, _ rank: Int?) -> Bool {
        guard let rank else { return false }
        return list.entries.filter { $0.rank == rank }.count > 1
    }

    func listTitle(_ list: LegendList) -> String {
        let sportName = sport(list.sport)?.name ?? list.sport
        return isSportLevel(list) ? sportName + " · " + list.genderName : list.title
    }

    /// One published list as a story, in the article's order.
    func story(for list: LegendList, start: Int = 0) -> LegendStory {
        let items = members(list).map { m in
            LegendStory.Item(legend: m.0, rank: list.ranked ? m.1.rank : nil, tied: list.ranked && isTied(list, m.1.rank), list: list, kicker: nil)
        }
        return LegendStory(key: list.id, title: listTitle(list), items: items, start: min(max(0, start), max(0, items.count - 1)),
                           tint: LegendPalette.tint(list: list, sport: list.sport))
    }

    /// Legend of the day + the featured legends, each with the list (and rank) it is best known by.
    func featuredStory(_ legends: [Legend], start: Int = 0) -> LegendStory {
        let items = legends.enumerated().map { i, l in
            let p = primaryPlacement(l.id)
            return LegendStory.Item(legend: l, rank: (p?.list.ranked ?? false) ? p?.entry.rank : nil,
                                    tied: p.map { $0.list.ranked && isTied($0.list, $0.entry.rank) } ?? false,
                                    list: p?.list, kicker: i == 0 ? L.s("Legend of the day") : L.s("Featured"))
        }
        return LegendStory(key: "featured", title: L.s("Legend of the day"), items: items, start: start, tint: nil)
    }
}

// MARK: - Motion-safe press style (no haptics)

struct EditorialPress: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduce
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduce ? 0.975 : 1)
            .opacity(configuration.isPressed ? 0.88 : 1)
            .animation(reduce ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Two-pane switch for the hub (Legends / Rivalries), same look as the app's segmented glass, no haptics.
struct LegendsTabs<T: Hashable>: View {
    let items: [T]
    @Binding var selection: T
    let title: (T) -> String
    @Namespace private var ns
    @Environment(\.accessibilityReduceMotion) private var reduce
    var body: some View {
        HStack(spacing: 4) {
            ForEach(items, id: \.self) { it in
                let on = it == selection
                Button { withAnimation(reduce ? nil : .smooth(duration: 0.24)) { selection = it } } label: {
                    Text(title(it)).font(.system(size: TypeScale.snap(15), weight: .semibold, design: .serif))
                        .foregroundStyle(on ? Color.black : Color.white.opacity(0.8))
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background {
                            if on { Capsule().fill(HOF.gold).matchedGeometryEffect(id: "pill", in: ns) }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(4)
        .background(Capsule().fill(Color.white.opacity(0.06)))
        .overlay(Capsule().strokeBorder(HOF.gold.opacity(0.18)))
    }
}

// MARK: - Cover photo

/// A legend's photo filling its frame, loaded through ImageCache at the frame's size class (decoded off the main
/// thread there). A photo too small to fill sharply sits framed on a blurred bleed of itself; no photo at all gets
/// the styled initials cover. Ken Burns runs only while `motion` is on (and never with Reduce Motion / when hot).
struct CoverPhoto: View {
    let legend: Legend
    var tint: Color
    /// Size class: 500 (rail covers) or 960 (full-screen covers, story pages).
    var maxPixel: Int = 960
    var motion = false
    var kenBurnsDuration: Double = 9
    var compact = false
    @State private var img: UIImage?
    /// Build 29: the blurred backdrop for a small photo, pre-rendered once (was a live `.blur(radius: 22)`).
    @State private var backdrop: UIImage?
    @State private var exact = false
    @State private var failed = false
    @State private var zoom = false
    @Environment(\.accessibilityReduceMotion) private var reduce

    var body: some View {
        GeometryReader { geo in
            ZStack {
                if let img {
                    photo(img, geo.size)
                } else if failed || legend.photo.url.isEmpty {
                    InitialsCover(legend: legend, tint: tint, compact: compact)
                } else {
                    LinearGradient(colors: [tint.opacity(0.55), DS.night], startPoint: .top, endPoint: .bottom)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
        .task(id: legend.id + "#\(maxPixel)") { await load() }
        .onChange(of: motion) { _, _ in drift() }
        .onAppear { drift() }
        .onDisappear { withAnimation(nil) { zoom = false } }
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private func photo(_ img: UIImage, _ size: CGSize) -> some View {
        let iw = CGFloat(img.cgImage?.width ?? 1), ih = CGFloat(img.cgImage?.height ?? 1)
        // Points each pixel covers when filling; below ~0.62 px per point a full-bleed fill looks soft.
        let fill = max(size.width / max(iw, 1), size.height / max(ih, 1))
        if 1 / fill < 0.62 {
            ZStack {
                Group {
                    if let backdrop { Image(uiImage: backdrop).resizable().scaledToFill() }
                    else { LinearGradient(colors: [tint.opacity(0.55), DS.night], startPoint: .top, endPoint: .bottom) }
                }
                    .frame(width: size.width, height: size.height).clipped()
                    .overlay(LinearGradient(colors: [tint.opacity(0.35), Color.black.opacity(0.45)], startPoint: .top, endPoint: .bottom))
                    .task(id: legend.id + "#bd\(Int(size.width))x\(Int(size.height))#\(img.hash)") {
                        backdrop = await Backdrop.make(img, key: Backdrop.key(legend.id + "#cover\(img.hash)", size, 22), size: size, blur: 22, saturation: 0.75)
                    }
                // Sharp copy: at most 1 point per 1.5 pixels (never blown up), within 80 % × 56 % of the frame.
                let fit = min(size.width * 0.8 / iw, size.height * 0.56 / ih, 1 / 1.5)
                Image(uiImage: img).resizable().interpolation(.high)
                    .frame(width: iw * fit, height: ih * fit)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(HOF.gold.opacity(0.45), lineWidth: 1))
                    .shadow(color: .black.opacity(0.55), radius: 18, y: 10)
                    .frame(width: size.width, height: size.height * 0.78, alignment: .center)
                    .frame(width: size.width, height: size.height, alignment: .top)
                    .scaleEffect(zoom ? 1.04 : 1)
            }
        } else {
            Image(uiImage: img).resizable().interpolation(.high).scaledToFill()
                .frame(width: size.width, height: size.height, alignment: .top)
                .clipped()
                .scaleEffect(zoom ? 1.09 : 1, anchor: .top)
                .saturation(0.94).contrast(1.04)
        }
    }

    private func drift() {
        guard motion, !reduce, !Heat.constrained else { withAnimation(nil) { zoom = false }; return }
        withAnimation(nil) { zoom = false }
        withAnimation(.easeInOut(duration: kenBurnsDuration)) { zoom = true }
    }

    private func load() async {
        guard let u = legend.photo.url(forPixel: maxPixel) else { failed = true; return }
        let t0 = CACurrentMediaTime()
        if let hit = ImageCache.shared.cached(u, maxPixel: maxPixel) { img = hit; exact = true; if B25Legacy.perf { PerfImg.mark(u, 0, kind: "legend\(maxPixel)") }; return }
        // First frame: a smaller copy already in memory (the rail's 500 px cover under a story page), then the sharp one.
        if img == nil {
            for p in [500, 330, 250] where p < maxPixel {
                if let su = legend.photo.url(forPixel: p), let hit = ImageCache.shared.cached(su, maxPixel: p) { img = hit; break }
            }
        }
        let x = await ImageCache.shared.image(u, maxPixel: maxPixel)
        guard !Task.isCancelled else { return }
        if let x {
            if B25Legacy.perf { PerfImg.mark(u, CACurrentMediaTime() - t0, kind: "legend\(maxPixel)") }
            withAnimation(reduce || img != nil ? nil : .easeOut(duration: 0.25)) { img = x; exact = true }
        } else if img == nil { failed = true }
    }
}

/// No photo: a typeset cover — the sport colour's gradient, fine pinstripes, the sport's mark as a watermark and
/// the legend's initials in large gold serif inside a hairline gold frame.
struct InitialsCover: View {
    let legend: Legend
    let tint: Color
    var compact = false

    private var initials: String {
        let words = legend.nameEn.split(separator: " ").filter { $0.first?.isLetter == true }
        let first = words.first?.first.map(String.init) ?? ""
        let last = words.count > 1 ? (words.last?.first.map(String.init) ?? "") : ""
        return (first + last).uppercased()
    }

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            ZStack {
                LinearGradient(colors: [tint, tint.opacity(0.55), DS.night], startPoint: .topLeading, endPoint: .bottom)
                RadialGradient(colors: [HOF.gold.opacity(0.22), .clear], center: UnitPoint(x: 0.72, y: 0.2), startRadius: 0, endRadius: max(w, h) * 0.7)
                Canvas { ctx, size in
                    var p = Path()
                    let step: CGFloat = compact ? 9 : 14
                    var x: CGFloat = -size.height
                    while x < size.width { p.move(to: CGPoint(x: x, y: size.height)); p.addLine(to: CGPoint(x: x + size.height, y: 0)); x += step }
                    ctx.stroke(p, with: .color(.white.opacity(0.035)), lineWidth: 1)
                }
                Image(systemName: HOF.sportIcon(legend.sport))
                    .font(.system(size: min(w, h) * 0.9, weight: .regular))
                    .foregroundStyle(.white.opacity(0.05))
                    .rotationEffect(.degrees(-12))
                    .offset(x: w * 0.22, y: -h * 0.08)
                Text(initials)
                    .font(.system(size: min(w * 0.44, h * 0.3), weight: .bold, design: .serif))
                    .foregroundStyle(LegendPalette.goldInk)
                    .lineLimit(1).minimumScaleFactor(0.4)
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    .padding(.horizontal, compact ? 16 : 34)
                    .frame(width: w, height: h * (compact ? 0.62 : 0.5), alignment: .center)
                    .frame(width: w, height: h, alignment: .top)
                    .environment(\.layoutDirection, .leftToRight)
                RoundedRectangle(cornerRadius: compact ? 10 : 16, style: .continuous)
                    .strokeBorder(HOF.gold.opacity(0.32), lineWidth: 1)
                    .padding(compact ? 7 : 12)
            }
        }
    }
}

// MARK: - Rank numeral

struct GoldRank: View {
    let rank: Int?
    var tied = false
    var size: CGFloat
    var showLabel = true
    var body: some View {
        if let rank {
            VStack(alignment: .leading, spacing: -size * 0.08) {
                if showLabel {
                    Text(LX.s("No.").uppercased() + (tied ? " · " + L.s("Tied") : ""))
                        .font(.system(size: max(10, size * 0.12), weight: .heavy))
                        .kerning(L.isArabic ? 0 : 1.6)
                        .foregroundStyle(HOF.gold)
                        .lineLimit(1).minimumScaleFactor(0.7)
                        .shadow(color: .black.opacity(0.6), radius: 4)
                }
                Text((tied ? "=" : "") + "\(rank)")
                    .font(.system(size: size, weight: .black, design: .serif))
                    .foregroundStyle(LegendPalette.goldInk)
                    .lineLimit(1).minimumScaleFactor(0.5)
                    .shadow(color: .black.opacity(0.45), radius: size * 0.08, y: size * 0.03)
                    .environment(\.layoutDirection, .leftToRight)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(LX.s("No.") + " \(rank)" + (tied ? ", " + L.s("Tied") : ""))
        }
    }
}

/// The key numbers in a row: big value, small label (two lines kept, never cut).
struct CoverStats: View {
    let stats: [LegendStat]
    var valueSize: CGFloat = 26
    var body: some View {
        if !stats.isEmpty {
            HStack(alignment: .top, spacing: 0) {
                ForEach(Array(stats.prefix(3).enumerated()), id: \.element.id) { i, s in
                    if i > 0 { Rectangle().fill(HOF.gold.opacity(0.28)).frame(width: 1).padding(.vertical, 3) }
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 3) {
                            Text(s.display).font(.system(size: valueSize, weight: .black, design: .rounded)).monospacedDigit()
                                .foregroundStyle(i == 0 ? AnyShapeStyle(LegendPalette.goldInk) : AnyShapeStyle(Color.white))
                                .lineLimit(1).minimumScaleFactor(0.5)
                            if s.disputed == true { Image(systemName: "asterisk").font(.system(size: 8, weight: .bold)).foregroundStyle(.orange) }
                        }
                        Text(s.label).font(.system(size: 12, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.72))
                            .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, i == 0 ? 0 : 9)
                }
            }
            .fixedSize(horizontal: false, vertical: true)   // the hairline dividers take the row's height, never the screen's
        }
    }
}

// MARK: - Rail cover card (hub lists, league pages)

struct LegendCoverCard: View {
    let legend: Legend
    let rank: Int?
    var tied = false
    let tint: Color
    var width: CGFloat = 146
    var height: CGFloat = 212
    var body: some View {
        ZStack(alignment: .bottomLeading) {
            CoverPhoto(legend: legend, tint: tint, maxPixel: 500, compact: true)
            LinearGradient(stops: [.init(color: .clear, location: 0.35), .init(color: tint.opacity(0.25), location: 0.6),
                                   .init(color: DS.night.opacity(0.94), location: 1)], startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: 1) {
                GoldRank(rank: rank, tied: tied, size: 50, showLabel: false)
                Text(legend.name).font(.system(size: TypeScale.snap(15.5), weight: .semibold, design: .serif)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.7).multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Text([legend.countryName, legend.eraText].compactMap { $0 }.joined(separator: " · "))
                    .font(.system(size: TypeScale.snap(12), weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.7))
                    .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 10).padding(.bottom, 10)
        }
        .frame(width: width, height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(HOF.gold.opacity(0.22), lineWidth: 1))
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((rank.map { LX.s("No.") + " \($0), " } ?? "") + legend.name)
        .accessibilityAddTraits(.isButton)
    }
}

/// A horizontal rail of covers for one list; tapping a cover opens the list as stories at that legend.
struct LegendCoverRail: View {
    let list: LegendList
    var limit: Int = 50
    var bleed: CGFloat = 14.5
    let open: (Int) -> Void
    @Environment(LegendsStore.self) private var store
    var body: some View {
        let tint = LegendPalette.tint(list: list, sport: list.sport)
        let ms = Array(store.members(list).prefix(limit))
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(spacing: 10) {
                ForEach(Array(ms.enumerated()), id: \.element.0.id) { i, m in
                    Button { open(i) } label: {
                        LegendCoverCard(legend: m.0, rank: list.ranked ? m.1.rank : nil, tied: list.ranked && store.isTied(list, m.1.rank), tint: tint)
                    }
                    .buttonStyle(EditorialPress())
                    // Build 27 (owner IMG_9077: covers drew late while swiping): the next three covers are fetched and
                    // decoded at the rail's size while this one is on screen.
                    .onAppear { if !B27Legacy.on { LegendCoverRail.ahead(ms.dropFirst(i + 1).prefix(3).map { $0.0 }) } }
                }
            }
            .scrollTargetLayout()
        }
        .scrollTargetBehavior(.viewAligned)
        .contentMargins(.horizontal, bleed, for: .scrollContent)
        .padding(.horizontal, -bleed)
        .frame(height: 212)
    }
}

extension LegendCoverRail {
    @MainActor static func ahead(_ ls: [Legend]) {
        let us = ls.compactMap { $0.photo.url(forPixel: 500) }.filter { ImageCache.shared.cached($0, maxPixel: 500) == nil }
        guard !us.isEmpty else { return }
        Task.detached(priority: .utility) { for u in us { _ = await ImageCache.shared.image(u, maxPixel: 500) } }
    }
}

/// "Stories" capsule that opens a list from its first legend.
struct StoriesButton: View {
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: "play.fill").font(.system(size: 10, weight: .bold))
                Text(LX.s("Stories")).font(.system(size: 13, weight: .bold, design: .rounded)).lineLimit(1)
            }
            .foregroundStyle(.black)
            .padding(.horizontal, 12).frame(height: 30)
            .background(Capsule().fill(HOF.gold))
        }
        .buttonStyle(EditorialPress())
    }
}

// MARK: - Story model + presenter

struct LegendStory: Identifiable, Equatable {
    struct Item: Equatable {
        let legend: Legend
        let rank: Int?
        let tied: Bool
        let list: LegendList?
        let kicker: String?
    }
    let key: String
    let title: String
    let items: [Item]
    var start: Int
    let tint: Color?
    var id: String { key + "#\(start)" }
}

struct LegendStoryPresenter: ViewModifier {
    @Binding var story: LegendStory?
    /// A profile presenting its own list: "Open profile" for the same legend just closes the story.
    var currentProfile: String? = nil
    @Environment(Router.self) private var router
    @Environment(LegendsStore.self) private var store
    func body(content: Content) -> some View {
        content.fullScreenCover(item: $story) { s in
            LegendStoryView(story: s) { l in
                story = nil
                guard l.id != currentProfile else { return }
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(380))
                    router.push(DetailRoute.legend(l.id))
                }
            }
            .environment(store)
            .environment(router)
            .preferredColorScheme(.dark)
        }
    }
}

extension View {
    func legendStory(_ story: Binding<LegendStory?>, currentProfile: String? = nil) -> some View {
        modifier(LegendStoryPresenter(story: story, currentProfile: currentProfile))
    }
}

// MARK: - Story viewer

/// Prefetch for the story viewer: the next two pages' 960 px photos through ImageCache; a page that drops out of
/// the window (the user jumped ahead or back) has its pending warm-up cancelled.
@MainActor
final class StoryPrefetcher {
    private var tasks: [String: Task<Void, Never>] = [:]
    func update(_ items: [LegendStory.Item], around i: Int) {
        let ahead = [i + 1, i + 2].filter { items.indices.contains($0) }.map { items[$0].legend }
        let want = Set(ahead.map(\.id))
        for (id, t) in tasks where !want.contains(id) { t.cancel(); tasks[id] = nil }
        for l in ahead where tasks[l.id] == nil {
            guard let u = l.photo.url(forPixel: 960), ImageCache.shared.cached(u, maxPixel: 960) == nil else { continue }
            tasks[l.id] = Task(priority: .utility) { [weak self] in
                try? await Task.sleep(for: .milliseconds(120))   // a fast tap-through never starts a fetch it leaves at once
                guard !Task.isCancelled else { return }
                _ = await ImageCache.shared.image(u, maxPixel: 960)
                await MainActor.run { _ = self?.tasks.removeValue(forKey: l.id) }
            }
        }
    }
    func cancelAll() { tasks.values.forEach { $0.cancel() }; tasks = [:] }
}

struct LegendStoryView: View {
    let story: LegendStory
    let onProfile: (Legend) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduce
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var phase
    @State private var index: Int
    @State private var drag: CGFloat = 0
    @State private var dragY: CGFloat = 0
    @State private var held = false
    @State private var pressStart: Date?
    @State private var prefetch = StoryPrefetcher()
    @State private var debugHold = false
    @State private var bottomChrome: CGFloat = 104
    private static let seconds: Double = 7

    init(story: LegendStory, onProfile: @escaping (Legend) -> Void) {
        self.story = story
        self.onProfile = onProfile
        _index = State(initialValue: story.start)
    }

    private var rtl: Bool { L.isRTL }
    /// +1: the next page sits to the right of the current one (LTR); Arabic mirrors it.
    private var dir: CGFloat { rtl ? -1 : 1 }
    private var paused: Bool { held || voiceOver || phase != .active || debugHold }

    private func tint(_ it: LegendStory.Item) -> Color {
        it.list.map { LegendPalette.tint(list: $0, sport: $0.sport) } ?? story.tint ?? LegendPalette.tint(sport: it.legend.sport)
    }

    var body: some View {
        GeometryReader { outer in
            let safe = outer.safeAreaInsets
            ZStack {
                GeometryReader { full in
                    let W = full.size.width
                    ZStack {
                        Color.black
                        ForEach(window, id: \.self) { i in
                            let shift = reduce ? 0 : CGFloat(i - index) * W * dir + drag
                            StoryPage(item: story.items[i], tint: tint(story.items[i]), size: full.size, safe: safe,
                                      reservedBottom: bottomChrome, active: i == index, shift: shift)
                                .offset(x: shift)
                                .opacity(reduce ? (i == index ? 1 : 0) : 1)
                                .zIndex(i == index ? 1 : 0)
                        }
                    }
                    .frame(width: full.size.width, height: full.size.height)
                    .environment(\.layoutDirection, .leftToRight)   // page geometry stays LTR; pages lay their text out RTL
                    .contentShape(Rectangle())
                    .gesture(navigation(width: W))
                }
                .ignoresSafeArea()
                VStack(spacing: 0) {
                    topChrome
                    Spacer(minLength: 0)
                    bottomBar
                }
            }
            .offset(y: max(0, dragY))
            .scaleEffect(dragY > 0 && !reduce ? 1 - min(0.08, dragY / 3000) : 1)
        }
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden()
        .environment(\.layoutDirection, rtl ? .rightToLeft : .leftToRight)
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: LX.s("Next legend")) { go(+1) }
        .accessibilityAction(named: LX.s("Previous legend")) { go(-1) }
        .accessibilityAction(.escape) { dismiss() }
        .onAppear { prefetch.update(story.items, around: index) }
        .onChange(of: index) { _, i in prefetch.update(story.items, around: i) }
        .onDisappear { prefetch.cancelAll() }
        #if DEBUG
        .task { if UserDefaults.standard.bool(forKey: "legendstoryhold") { debugHold = true } }
        #endif
    }

    private var window: [Int] { Array(max(0, index - 1)...min(story.items.count - 1, index + 1)) }

    private var topChrome: some View {
        VStack(spacing: 10) {
            StoryBars(count: story.items.count, index: index, paused: paused, seconds: Self.seconds) { go(+1, auto: true) }
            HStack(spacing: 10) {
                let item = story.items[index]
                Text((item.kicker ?? story.title).uppercased())
                    .font(.system(size: TypeScale.snap(12), weight: .heavy)).kerning(L.isArabic ? 0 : 1.3)
                    .foregroundStyle(.black).lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 9).frame(height: 24)
                    .background(Capsule().fill(HOF.gold))
                Text(LX.f("Legend %d of %d", index + 1, story.items.count))
                    .font(.system(size: TypeScale.snap(12), weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .shadow(color: .black.opacity(0.5), radius: 4)
                Spacer(minLength: 0)
                Button { dismiss() } label: {
                    Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 38, height: 38)
                        .background(Circle().fill(Color.black.opacity(0.35)))
                        .overlay(Circle().strokeBorder(Color.white.opacity(0.18)))
                }
                .buttonStyle(EditorialPress())
                .accessibilityLabel(LX.s("Close"))
            }
        }
        .padding(.horizontal, 14).padding(.top, 8)
    }

    /// Source line + profile button: fixed at the bottom (outside the swipe layer), cross-fading per legend.
    private var bottomBar: some View {
        let item = story.items[index]
        return VStack(alignment: .leading, spacing: 10) {
            if let list = item.list {
                LegendSourceLine(list: list).shadow(color: .black.opacity(0.6), radius: 3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            Button { onProfile(item.legend) } label: {
                HStack(spacing: 6) {
                    Text(LX.s("Open profile")).font(.system(size: TypeScale.snap(15), weight: .semibold, design: .serif)).lineLimit(1).minimumScaleFactor(0.8)
                    Image(systemName: rtl ? "arrow.left" : "arrow.right").font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(HOF.gold)
                .padding(.horizontal, 16).frame(height: 40)
                .background(Capsule().fill(Color.black.opacity(0.4)))
                .overlay(Capsule().strokeBorder(HOF.gold.opacity(0.6), lineWidth: 1))
            }
            .buttonStyle(EditorialPress())
        }
        .id(index)
        .transition(.opacity)
        .animation(reduce ? nil : .easeOut(duration: 0.2), value: index)
        .padding(.horizontal, 20).padding(.bottom, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { bottomChrome = $0 + 8 }
    }

    private func navigation(width W: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 0, coordinateSpace: .local)
            .onChanged { v in
                if pressStart == nil { pressStart = Date(); held = true }   // touching a story holds it
                let dx = v.translation.width, dy = v.translation.height
                if (abs(dy) > abs(dx) * 1.2 && dy > 0 && drag == 0) || dragY > 0 { dragY = max(0, dy); return }
                guard abs(dx) > abs(dy) else { return }
                // Rubber band past the first / last legend.
                let towardNext = dx * dir < 0
                let edge = (towardNext && index == story.items.count - 1) || (!towardNext && index == 0)
                drag = edge ? dx * 0.3 : dx
            }
            .onEnded { v in
                let dx = v.translation.width, dy = v.translation.height
                let long = pressStart.map { Date().timeIntervalSince($0) > 0.25 } ?? false
                pressStart = nil
                held = false
                if dragY > 0 {
                    if dy > 120 || v.predictedEndTranslation.height > 300 { dismiss(); return }
                    withAnimation(reduce ? nil : .smooth(duration: 0.25)) { dragY = 0 }
                    return
                }
                if abs(dx) < 10, abs(dy) < 10 {
                    if !long {
                        // Tap: the back third goes back, the rest goes forward (mirrored in Arabic).
                        let x = v.location.x
                        let back = rtl ? x > W * 0.67 : x < W * 0.33
                        go(back ? -1 : +1, width: W)
                    }
                    return
                }
                let p = v.predictedEndTranslation.width
                let threshold = W * 0.22
                if (dx * dir < -threshold || p * dir < -W * 0.5), index < story.items.count - 1 { go(+1, fromDrag: true, width: W) }
                else if (dx * dir > threshold || p * dir > W * 0.5), index > 0 { go(-1, fromDrag: true, width: W) }
                else { withAnimation(reduce ? nil : .smooth(duration: 0.25)) { drag = 0 } }
            }
    }

    private func go(_ step: Int, auto: Bool = false, fromDrag: Bool = false, width: CGFloat? = nil) {
        let next = index + step
        guard story.items.indices.contains(next) else {
            if step > 0 { dismiss() } else { withAnimation(reduce ? nil : .smooth(duration: 0.2)) { drag = 0 } }
            return
        }
        if reduce {
            drag = 0
            withAnimation(.easeInOut(duration: 0.2)) { index = next }
        } else {
            // Keep the on-screen position continuous: the incoming page starts where it already is, then settles.
            let W = width ?? UIScreen.main.bounds.width
            let start = (fromDrag ? drag : 0) + CGFloat(step) * W * dir
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { drag = start; index = next }
            withAnimation(.smooth(duration: auto ? 0.42 : 0.3)) { drag = 0 }
        }
    }
}

/// The progress bars (one per legend), filling for the current one; only this view re-renders while it fills.
struct StoryBars: View {
    let count: Int
    let index: Int
    let paused: Bool
    let seconds: Double
    let onDone: () -> Void
    @State private var progress: Double = 0
    var body: some View {
        HStack(spacing: 3.5) {
            ForEach(0..<count, id: \.self) { i in
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.28))
                        Capsule().fill(Color.white)
                            .frame(width: g.size.width * (i < index ? 1 : i == index ? progress : 0))
                    }
                }
                .frame(height: 2.5)
            }
        }
        .shadow(color: .black.opacity(0.3), radius: 2)
        .onChange(of: index) { _, _ in progress = 0 }
        .task(id: "\(index)-\(paused)") {
            guard !paused else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(50))
                if Task.isCancelled { return }
                progress = min(1, progress + 0.05 / seconds)
                if progress >= 1 { onDone(); return }
            }
        }
        .accessibilityHidden(true)
    }
}

/// One full-screen magazine cover (the source line and profile button sit in the viewer's fixed bottom bar).
struct StoryPage: View {
    let item: LegendStory.Item
    let tint: Color
    let size: CGSize
    let safe: EdgeInsets
    var reservedBottom: CGFloat = 104
    let active: Bool
    /// The page's horizontal offset: the photo moves at a quarter of it the other way (parallax).
    let shift: CGFloat

    var body: some View {
        let l = item.legend
        let small = size.height < 880
        ZStack(alignment: .bottom) {
            CoverPhoto(legend: l, tint: tint, maxPixel: 960, motion: active, kenBurnsDuration: 10)
                .offset(x: -shift * 0.25)
                .frame(width: size.width, height: size.height)
                .clipped()
            // Top shade for the bars, the colour wash, then night under the text.
            LinearGradient(colors: [Color.black.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                .frame(height: safe.top + 120).frame(maxHeight: .infinity, alignment: .top)
            LinearGradient(stops: [.init(color: .clear, location: 0.28), .init(color: tint.opacity(0.38), location: 0.52),
                                   .init(color: DS.night.opacity(0.9), location: 0.72), .init(color: DS.night, location: 1)],
                           startPoint: .top, endPoint: .bottom)
            VStack(alignment: .leading, spacing: small ? 7 : 9) {
                GoldRank(rank: item.rank, tied: item.tied, size: min(size.width * 0.4, size.height * (small ? 0.15 : 0.17)))
                if item.rank == nil, item.list != nil {
                    Text(LX.s("Selected").uppercased()).font(.system(size: TypeScale.snap(12), weight: .heavy)).kerning(L.isArabic ? 0 : 1.6).foregroundStyle(HOF.gold)
                }
                if let e = l.epithet {
                    Text(LegendText.quoted(e)).font(.system(size: small ? 16 : 18, weight: .semibold, design: .serif)).italic().foregroundStyle(HOF.gold)
                        .lineLimit(2).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
                }
                Text(l.name).font(.system(size: small ? 36 : 42, weight: .bold, design: .serif)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.55).fixedSize(horizontal: false, vertical: true)
                    .shadow(color: .black.opacity(0.5), radius: 8, y: 2)
                HStack(spacing: 7) {
                    FlagView(url: l.flagURL, height: 12)
                    Text([l.countryName, l.positionText, l.eraText].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: TypeScale.snap(13.5), weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.82))
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Rectangle().fill(HOF.gold.opacity(0.35)).frame(height: 1).padding(.vertical, small ? 2 : 4)
                CoverStats(stats: l.shownStats, valueSize: small ? 24 : 28)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.bottom, safe.bottom + reservedBottom + 6)
            .environment(\.layoutDirection, L.isRTL ? .rightToLeft : .leftToRight)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .accessibilityElement(children: .combine)
    }
}
