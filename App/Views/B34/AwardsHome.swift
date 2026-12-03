import SwiftUI

// MARK: - Build 34 (owner: "فخم"): Awards — every year's football award winners
//
// b35 (owner: "like a magazine page", very light): plain serif year chips, the year as a big serif headline, then the
// year's awards in prestige order as text entries between hairlines (award in small caps, winner in serif bold, a grey
// nation · club line, the same round photo the player page shows). No hero, no cards, no gold blocks.
// A player / club with a source id opens its page in-app (router.push); one without an id is plain text.

enum AwardsLook {
    static let gold = Color(hex: "E9CF95")
    static let deep = Color(hex: "B8913F")
    static let ink = Color(hex: "1B160C")
    static var foil: LinearGradient {
        LinearGradient(colors: [Color(hex: "F6E7BF"), gold, deep], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
    static var rim: LinearGradient {
        LinearGradient(colors: [gold.opacity(0.75), gold.opacity(0.12), deep.opacity(0.55)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

/// The real trophy photo, or a neutral placeholder (a soft champagne panel, no symbol) when none exists.
struct TrophyPhoto: View {
    let url: URL?
    var side: CGFloat = 54
    var radius: CGFloat = 13
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        ZStack {
            shape.fill(LinearGradient(colors: [Color.white.opacity(0.09), AwardsLook.gold.opacity(0.06)], startPoint: .top, endPoint: .bottom))
            // b35 (owner: blank dark squares): the neutral champagne trophy until (and unless) the real photo draws.
            if let url {
                CachedImage(url, contentMode: .fit, maxPixel: side > 120 ? 600 : 180) { TrophyGlyph(side: side) }
                    .padding(side * 0.06)
            } else {
                TrophyGlyph(side: side)
            }
        }
        .frame(width: side, height: side)
        .clipShape(shape)
        .overlay(shape.strokeBorder(AwardsLook.rim, lineWidth: 1))
        .accessibilityHidden(true)
    }
}

/// The neutral trophy mark (champagne, no award's real design).
struct TrophyGlyph: View {
    let side: CGFloat
    var body: some View {
        Image(systemName: "trophy.fill").font(.system(size: side * 0.42, weight: .regular))
            .foregroundStyle(AwardsLook.gold.opacity(0.55))
            .frame(width: side, height: side)
    }
}

struct AwardsHomeView: View {
    @State private var store = AwardsStore.shared
    /// The chip selected.
    @State private var year: Int?
    /// The year whose rows are on the page (b35: the old list stays, dimmed, until the picked year's rows are in).
    @State private var shown: Int?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                MainTitle(title: L.s("Awards"), glyph: "trophy", tint: AwardsLook.gold, subtitle: L.s("Every year's winners · football"))
                    .padding(.bottom, 10)
                if !store.years.isEmpty { AwardsYearChips(years: store.years, selected: $year).padding(.bottom, 6) }
                AwardsPage(year: shown, wins: rows, pending: year != shown, failed: store.failed && store.years.isEmpty,
                           retry: { Task { await start() } })
                Text(L.s("Sources: Wikipedia and Wikidata. Photos: Wikimedia Commons, free licences."))
                    .font(.system(size: TypeScale.snap(11.5), weight: .medium)).foregroundStyle(DS.slate)
                    .padding(.top, 18)
            }
            .padding(.horizontal, 18).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .task { await start() }
        .task(id: year) { await loadYear() }
        .onChange(of: year.flatMap { store.byYear[$0] }) { _, w in if w != nil, shown != year { shown = year } }
    }

    /// Only the shown year's own rows.
    private var rows: [AwardWin]? {
        guard let y = shown else { return nil }
        return store.byYear[y]?.filter { $0.year == y }
    }

    private func start() async {
        // b35 (owner: no year chip selected and a wrong year flashed): the saved index picks this year's chip at once.
        store.indexFromDisk()
        if year == nil { year = store.preferredYear }
        await store.loadIndex()
        if let y = year, !store.years.contains(y) { year = nil }
        if year == nil {
            #if DEBUG
            if let y = UserDefaults.standard.string(forKey: "awardsyear").flatMap(Int.init), store.years.contains(y) { year = y; return }
            #endif
            year = store.preferredYear
        }
    }

    private func loadYear() async {
        guard let y = year else { return }
        if store.byYear[y] != nil { shown = y }
        await store.load(year: y)
        guard year == y else { return }
        if store.byYear[y] != nil { shown = y }
        // neighbours ahead (both sides), then the winners' pages, so a chip or a name opens at once
        await store.prefetch(around: y)
        let refs = (store.byYear[y] ?? []).prefix(6).compactMap { $0.player.ref }
        await PlayerLoader.warm(refs, limit: 6)
    }
}

// MARK: year chips

/// Plain serif years; the selected one bold with a hairline under it (no pills, no gradients).
struct AwardsYearChips: View {
    let years: [Int]
    @Binding var selected: Int?
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 18) {
                    ForEach(years, id: \.self) { y in chip(y).id(y) }
                }
                .padding(.horizontal, 2)
            }
            .scrollIndicators(.hidden)
            .onAppear { if let y = selected { proxy.scrollTo(y, anchor: .center) } }
            .onChange(of: selected) { _, y in if let y { withAnimation(DS.Motion.move) { proxy.scrollTo(y, anchor: .center) } } }
        }
        .frame(height: 34)
    }

    private func chip(_ y: Int) -> some View {
        let on = selected == y
        return Button {
            Haptics.tap()
            selected = y
        } label: {
            Text(String(y))
                .font(.serif(15.5, on ? .bold : .regular))
                .foregroundStyle(on ? DS.pearl : DS.mist)
                .frame(height: 30)
                .overlay(alignment: .bottom) { if on { Rectangle().fill(AwardsLook.gold).frame(height: 1.5) } }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: one year

/// One award with its winner(s) that year (shared awards list every name).
struct AwardGroup: Identifiable {
    let award: AwardMeta
    let wins: [AwardWin]
    var id: String { award.id }

    static func of(_ wins: [AwardWin]) -> [AwardGroup] {
        var order: [String] = [], by: [String: [AwardWin]] = [:], meta: [String: AwardMeta] = [:]
        for w in wins {
            if by[w.award.id] == nil { order.append(w.award.id); meta[w.award.id] = w.award }
            by[w.award.id, default: []].append(w)
        }
        return order.compactMap { id in meta[id].map { AwardGroup(award: $0, wins: by[id] ?? []) } }
    }
}

/// b35 (owner: "like a magazine page", very light): the year as a big serif headline, then each award as a text
/// entry between hairlines — no cards, no gold blocks, no hero.
struct AwardsPage: View {
    let year: Int?
    let wins: [AwardWin]?
    let pending: Bool
    let failed: Bool
    let retry: () -> Void

    var body: some View {
        if let year, let wins {
            VStack(alignment: .leading, spacing: 0) {
                Text(String(year)).font(.serif(44, .bold)).foregroundStyle(DS.pearl).padding(.top, 8).padding(.bottom, 4)
                let groups = AwardGroup.of(wins)
                if groups.isEmpty {
                    Text(L.s("No awards for this year yet")).font(.serif(17, .regular)).foregroundStyle(DS.mist).padding(.vertical, 24)
                }
                ForEach(groups) { g in
                    Rectangle().fill(DS.separator).frame(height: 0.5)
                    AwardEntry(group: g)
                }
            }
            .opacity(pending ? 0.45 : 1)
            .allowsHitTesting(!pending)
        } else if failed {
            AwardsNote(text: L.s("Awards could not load"), retry: retry)
        } else {
            AwardsSkeleton()
        }
    }
}

/// Fixed-height loading shape (headline + entries), so nothing moves when the rows arrive.
struct AwardsSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SkeletonBlock(width: 110, height: 38).padding(.top, 12).padding(.bottom, 10)
            ForEach(0..<7, id: \.self) { i in
                Rectangle().fill(DS.separator).frame(height: 0.5)
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 7) {
                        SkeletonBlock(width: 90, height: 9)
                        SkeletonBlock(width: i % 2 == 0 ? 150 : 120, height: 15)
                        SkeletonBlock(width: 100, height: 9)
                    }
                    Spacer()
                    Circle().fill(Color.white.opacity(0.07)).frame(width: AwardEntry.avatar, height: AwardEntry.avatar)
                }
                .frame(height: AwardEntry.rowHeight)
            }
        }
        .accessibilityHidden(true)
    }
}

/// One award: its name in small caps, then each winner (serif name, a grey nation · club line, round avatar).
struct AwardEntry: View {
    let group: AwardGroup
    static let avatar: CGFloat = 42
    static let rowHeight: CGFloat = 76

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(L.isArabic ? group.award.title : group.award.title.uppercased())
                    .font(.system(size: TypeScale.snap(11.5), weight: .semibold)).tracking(L.isArabic ? 0 : 1.1)
                    .foregroundStyle(AwardsLook.gold).lineLimit(1).minimumScaleFactor(0.8)
                Spacer(minLength: 4)
                if let s = LeagueSeason.display(group.wins.first?.season) { Text(s).font(.num(12, .medium)).foregroundStyle(DS.slate) }
            }
            ForEach(group.wins, id: \.id) { AwardWinnerRow(win: $0) }
        }
        .padding(.vertical, 12)
        .frame(minHeight: Self.rowHeight)
    }
}

/// A winner line: tap opens his page (by source id) with the same photo and club; no id = plain text.
struct AwardWinnerRow: View {
    let win: AwardWin
    @State private var photos: [URL]
    @Environment(Router.self) private var router

    init(win: AwardWin) {
        self.win = win
        _photos = State(initialValue: AwardPhotos.known(win.player))
    }

    private var club: String? { win.clubs.first?.name.text }

    var body: some View {
        if let ref = win.player.link(photo: photos.first, club: club) {
            // b36: the read starts with the tap (the page joins it), and rows on screen read ahead lightly.
            Button { Haptics.tap(); Task { await PlayerLoader.get(ref) }; router.push(ref) } label: { content }
                .buttonStyle(.plain)
                .accessibilityHint(L.s("Opens the player"))
                .task(id: ref.id) {
                    try? await Task.sleep(for: .milliseconds(700))
                    if !Task.isCancelled { PlayerLoader.prefetch(ref) }
                }
        } else {
            content
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(win.player.name.text).font(.serif(19, .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                if let line = detail { Text(line).font(.system(size: TypeScale.snap(12.5), weight: .regular)).foregroundStyle(DS.mist).lineLimit(1) }
            }
            Spacer(minLength: 6)
            AwardAvatar(name: win.player.name.text, photos: photos)
        }
        .contentShape(Rectangle())
        .task(id: win.player.key) { let u = await AwardPhotos.urls(win.player); if u != photos { photos = u } }
    }

    private var detail: String? {
        let parts: [String?] = [win.nation?.name.text] + win.clubs.prefix(2).map { Optional($0.name.text) }
        let t = parts.compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
        return t.isEmpty ? nil : t
    }
}

/// b35 (owner: one photo per player): the same chain the player page draws (the app's player photo resolver, which
/// includes ESPN's headshot for his id); the free Wikimedia photo only when that chain has nothing.
@MainActor
enum AwardPhotos {
    static func known(_ p: AwardPlayer) -> [URL] {
        let k = PlayerPhotos.knownURLs(name: p.name.m["en"] ?? p.name.text, espn: p.espnHeadshot)
        if !k.isEmpty { return k }
        return p.espnHeadshot.map { [$0] } ?? (p.photo.map { [$0] } ?? [])
    }
    static func urls(_ p: AwardPlayer) async -> [URL] {
        var u = await PlayerPhotos.shared.urls(name: p.name.m["en"] ?? p.name.text, espn: p.espnHeadshot)
        if u.isEmpty, let e = p.espnHeadshot { u = [e] }
        if let w = p.photo, !u.contains(w) { u.append(w) }
        return u
    }
}

struct AwardAvatar: View {
    let name: String
    let photos: [URL]
    var body: some View {
        PPFace(urls: photos, name: name, size: AwardEntry.avatar)
            .accessibilityHidden(true)
    }
}

struct AwardsNote: View {
    let text: String
    let retry: (() -> Void)?
    var body: some View {
        VStack(spacing: 12) {
            Text(text).font(.serif(17, .semibold)).foregroundStyle(DS.pearl)
            if let retry {
                Button(action: retry) {
                    Text(L.s("Try again")).font(.system(size: TypeScale.snap(14), weight: .semibold)).foregroundStyle(AwardsLook.ink)
                        .padding(.horizontal, 18).frame(height: 38).background(Capsule().fill(AwardsLook.foil))
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity).padding(.vertical, 36)
        .glassCard(radius: 23.5)
    }
}
