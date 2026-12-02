import SwiftUI

// MARK: - Build 34 (owner: "فخم"): Awards — every year's football award winners
//
// Gold / champagne accents, serif headings, a row of year chips, a hero card (the year's highest-ranked award: its
// winner and the real trophy photo, large), then the rest of that year's awards as one list in prestige order. Every award row shows the real trophy photo
// (Wikimedia Commons, cached by ImageCache) or a neutral placeholder — never an invented picture or a symbol.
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
    @State private var year: Int?
    @State private var loading = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14.5) {
                MainTitle(title: L.s("Awards"), glyph: "trophy", tint: AwardsLook.gold, subtitle: L.s("Every year's winners · football"))
                if !store.years.isEmpty { AwardsYearChips(years: store.years, selected: $year) }
                AwardsYearBody(year: year, wins: year.flatMap { y in store.byYear[y]?.filter { $0.year == y } }, loading: loading, failed: store.failed,
                               retry: { Task { await start() } })
                Text(L.s("Sources: Wikipedia and Wikidata. Photos: Wikimedia Commons, free licences."))
                    .font(.system(size: TypeScale.snap(11.5), weight: .medium)).foregroundStyle(DS.slate)
                    .padding(.horizontal, 4).padding(.top, 4)
            }
            .padding(.horizontal, 14.5).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
        .task { await start() }
        .task(id: year) { await loadYear() }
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
        loading = store.byYear[y] == nil
        await store.load(year: y)
        loading = false
        // neighbours ahead (both sides), so the next chip opens at once
        await store.prefetch(around: y)
    }
}

// MARK: year chips

struct AwardsYearChips: View {
    let years: [Int]
    @Binding var selected: Int?
    var body: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal) {
                LazyHStack(spacing: 7.5) {
                    ForEach(years, id: \.self) { y in chip(y).id(y) }
                }
                .padding(.horizontal, 2).padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)
            .onChange(of: selected) { _, y in if let y { withAnimation(DS.Motion.move) { proxy.scrollTo(y, anchor: .center) } } }
        }
        .frame(height: 40)
    }

    private func chip(_ y: Int) -> some View {
        let on = selected == y
        return Button {
            Haptics.tap()
            withAnimation(DS.Motion.move) { selected = y }
        } label: {
            Text(String(y))
                .font(.serif(15.5, on ? .bold : .medium))
                .foregroundStyle(on ? AwardsLook.ink : DS.pearl.opacity(0.86))
                .padding(.horizontal, 14).frame(height: 34)
                .background { if on { Capsule().fill(AwardsLook.foil) } else { Capsule().fill(Color.white.opacity(0.06)) } }
                .overlay(Capsule().strokeBorder(on ? Color.clear : AwardsLook.gold.opacity(0.22), lineWidth: 1))
                .contentShape(Capsule())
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
}

struct AwardsYearBody: View {
    let year: Int?
    let wins: [AwardWin]?
    let loading: Bool
    let failed: Bool
    let retry: () -> Void

    private var groups: [AwardGroup] {
        guard let wins else { return [] }
        var order: [String] = [], by: [String: [AwardWin]] = [:], meta: [String: AwardMeta] = [:]
        for w in wins {
            if by[w.award.id] == nil { order.append(w.award.id); meta[w.award.id] = w.award }
            by[w.award.id, default: []].append(w)
        }
        return order.compactMap { id in meta[id].map { AwardGroup(award: $0, wins: by[id] ?? []) } }
    }

    var body: some View {
        let g = groups
        if let hero = g.first {
            // Owner: one list in prestige order (the relay's order); the hero is the highest-ranked award given that year.
            AwardHeroCard(group: hero)
            AwardList(groups: Array(g.dropFirst()))
        } else if wins != nil && !loading {
            AwardsNote(text: L.s("No awards for this year yet"), retry: nil)
        } else if failed && year == nil {
            AwardsNote(text: L.s("Awards could not load"), retry: retry)
        } else {
            HStack(spacing: 9) {
                ProgressView().tint(AwardsLook.gold)
                Text(L.s("Loading")).font(.system(size: TypeScale.snap(13.5), weight: .medium)).foregroundStyle(DS.mist)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 48)
        }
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

// MARK: hero

struct AwardHeroCard: View {
    let group: AwardGroup
    @Environment(Router.self) private var router

    private var win: AwardWin? { group.wins.first }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.isArabic ? L.s("Award of the year") : L.s("Award of the year").uppercased())
                .font(.overline).tracking(L.isArabic ? 0 : 1.2).foregroundStyle(AwardsLook.gold)
            HStack(alignment: .bottom, spacing: 12) {
                portrait
                TrophyPhoto(url: group.award.trophy, side: 148, radius: 22)
            }
            Text(group.award.title).font(.serif(25, .bold)).foregroundStyle(AwardsLook.foil).lineLimit(2).minimumScaleFactor(0.75)
            if let win { AwardWinnerLine(win: win, big: true) }
            ForEach(group.wins.dropFirst(), id: \.id) { AwardWinnerLine(win: $0, big: false) }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 27, style: .continuous)
                .fill(RadialGradient(colors: [AwardsLook.gold.opacity(0.22), AwardsLook.ink.opacity(0.0)], center: .topTrailing, startRadius: 10, endRadius: 320))
        }
        .glassCard(tint: AwardsLook.deep.opacity(0.18), radius: 27)
        .overlay(RoundedRectangle(cornerRadius: 27, style: .continuous).strokeBorder(AwardsLook.rim, lineWidth: 1))
    }

    @ViewBuilder private var portrait: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        let p = win?.player
        let pic = ZStack {
            shape.fill(Color.white.opacity(0.06))
            if let p, !p.photos.isEmpty {
                CachedImage(urls: p.photos, contentMode: .fill, fillAlignment: .top, maxPixel: 600) { Color.clear }.plainFraming()
            }
        }
        .frame(maxWidth: .infinity).frame(height: 190)
        .clipShape(shape)
        .overlay(shape.strokeBorder(AwardsLook.rim, lineWidth: 1))
        if let ref = p?.ref {
            Button { Haptics.tap(); router.push(ref) } label: { pic }
                .buttonStyle(.plain)
                .accessibilityLabel(p?.name.text ?? "").accessibilityHint(L.s("Opens the player"))
        } else {
            pic.accessibilityHidden(true)
        }
    }
}

// MARK: sections and rows

/// The year's other awards, one card, in prestige order.
struct AwardList: View {
    let groups: [AwardGroup]
    var body: some View {
        if !groups.isEmpty {
            VStack(spacing: 0) {
                ForEach(Array(groups.enumerated()), id: \.element.id) { i, g in
                    if i > 0 { Rectangle().fill(DS.separator).frame(height: 1).padding(.leading, 78) }
                    AwardRow(group: g)
                }
            }
            .padding(.vertical, 5)
            .glassCard(radius: 23.5)
        }
    }
}

struct AwardRow: View {
    let group: AwardGroup
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TrophyPhoto(url: group.award.trophy, side: 54)
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(group.award.title).font(.serif(15.5, .semibold)).foregroundStyle(AwardsLook.gold).lineLimit(2)
                    Spacer(minLength: 4)
                    if let s = group.wins.first?.season {
                        Text(s).font(.num(11.5, .semibold)).foregroundStyle(DS.slate)
                    }
                }
                ForEach(group.wins, id: \.id) { AwardWinnerLine(win: $0, big: false) }
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

/// Player name (a link when he has an id) and a line with club(s) and nation.
struct AwardWinnerLine: View {
    let win: AwardWin
    let big: Bool
    @Environment(Router.self) private var router

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            name
            if !win.clubs.isEmpty || win.nation != nil { detail }
        }
    }

    @ViewBuilder private var name: some View {
        let t = Text(win.player.name.text)
            .font(big ? .serif(20, .semibold) : .system(size: TypeScale.snap(15), weight: .semibold))
            .foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
        if let ref = win.player.ref {
            Button { Haptics.tap(); router.push(ref) } label: {
                HStack(spacing: 5) {
                    t
                    Glyph(name: "chev", size: big ? 13 : 11).foregroundStyle(AwardsLook.gold.opacity(0.7))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L.s("Opens the player"))
        } else { t }
    }

    private var detail: some View {
        HStack(spacing: 6) {
            if let n = win.nation {
                if let f = n.flag {
                    CachedImage(f, contentMode: .fit, maxPixel: 120) { Color.clear }
                        .frame(width: 18, height: 12).clipShape(RoundedRectangle(cornerRadius: 2))
                }
                Text(n.name.text).lineLimit(1)
            }
            if win.nation != nil && !win.clubs.isEmpty { Text("·") }
            ForEach(Array(win.clubs.prefix(2).enumerated()), id: \.offset) { i, c in
                if i > 0 { Text("/") }
                AwardClubLabel(club: c)
            }
        }
        .font(.system(size: TypeScale.snap(12.5), weight: .medium))
        .foregroundStyle(DS.mist)
    }
}

struct AwardClubLabel: View {
    let club: AwardClub
    @Environment(Router.self) private var router
    var body: some View {
        if let ref = club.ref {
            Button { Haptics.tap(); router.push(ref) } label: {
                Text(club.name.text).lineLimit(1).underline(false).foregroundStyle(DS.pearl.opacity(0.9))
            }
            .buttonStyle(.plain)
        } else {
            Text(club.name.text).lineLimit(1)
        }
    }
}
