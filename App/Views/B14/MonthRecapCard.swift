import SwiftUI
import UIKit

// MARK: - Build 14: monthly team recap (owner item 5)
//
// Team page → Results: the month in one card — W·D·L, goals for and against, every result as a chip, the top
// scorer and the best moment (late winner / big night) — with a Share button that renders our own image.

/// b36 (owner IMG_9161: the recap "freezes a bit"): both months are built once, together, off the main thread and
/// kept for the session (per team and month, ~10 min for the running month); switching This month / Last month only
/// picks the other ready recap — no rebuild, no skeleton, no re-layout of the page.
@MainActor enum MonthRecapCache {
    private static var items: [String: (MonthRecap?, Date)] = [:]
    private static var running: [String: Task<MonthRecap?, Never>] = [:]
    static func key(_ league: String, _ team: String, _ month: Date) -> String { league + "#" + team + "#" + B14.monthKey(month) }
    static func cached(_ league: String, _ team: String, _ month: Date) -> MonthRecap?? {
        let k = key(league, team, month)
        guard let hit = items[k] else { return nil }
        let current = B14.monthKey(month) == B14.monthKey(Date())
        if Date().timeIntervalSince(hit.1) > (current ? 600 : 6 * 3600) { return nil }
        return .some(hit.0)
    }
    static func get(_ league: String, _ team: String, _ month: Date) async -> MonthRecap? {
        if let hit = cached(league, team, month) { return hit }
        let k = key(league, team, month)
        if let t = running[k] { return await t.value }
        let t = Task.detached(priority: .userInitiated) { await MonthRecap.build(leagueKey: league, teamId: team, month: month) }
        running[k] = t
        let r = await t.value
        running[k] = nil
        items[k] = (r, Date())
        if items.count > 40 { items = items.filter { Date().timeIntervalSince($0.value.1) < 3600 } }
        return r
    }
}

struct MonthRecapCard: View {
    let leagueKey: String
    let teamId: String
    let color: Color
    /// 0 = this month, 1 = last month.
    @State private var back = 0
    @State private var recaps: [Int: MonthRecap] = [:]
    @State private var loading = true

    private static func month(_ back: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: -back, to: Date()) ?? Date()
    }

    init(leagueKey: String, teamId: String, color: Color) {
        self.leagueKey = leagueKey; self.teamId = teamId; self.color = color
        // A revisit draws from the session cache in its first frame.
        var seed: [Int: MonthRecap] = [:]
        var known = true
        for b in [0, 1] {
            if let hit = MonthRecapCache.cached(leagueKey, teamId, Self.month(b)) { if let r = hit { seed[b] = r } } else { known = false }
        }
        _recaps = State(initialValue: seed)
        _loading = State(initialValue: !known)
        _back = State(initialValue: (seed[0]?.rows.count ?? 0) < 2 && seed[1] != nil ? 1 : 0)
    }

    var body: some View {
        let r = recaps[back] ?? recaps[1 - back]
        Group {
            if let r {
                MonthRecapView(recap: r, color: color, crest: nil, forShare: false) {
                    HStack(spacing: 5.5) {
                        ForEach([0, 1], id: \.self) { b in
                            let on = b == back
                            Button { back = b } label: {
                                Text(b == 0 ? L.s("This month") : L.s("Last month"))
                                    .font(.system(size: TypeScale.snap(12), weight: .bold))
                                    .foregroundStyle(on ? DS.night : DS.pearl)
                                    .padding(.horizontal, 9).frame(height: 25.5)
                                    .background(Capsule().fill(on ? DS.pearl : Color.white.opacity(0.10)))
                            }
                            .buttonStyle(.plain)
                            .disabled(recaps[b] == nil)
                            .opacity(recaps[b] == nil ? 0.45 : 1)
                        }
                        Spacer(minLength: 6)
                        if ProStore.shared.isPro {
                        ShareLink(item: RecapImage(recap: r, color: color),
                                  preview: SharePreview(L.f("%@ · %@", r.teamName, r.monthTitle), image: Image("BrandMark"))) {
                            HStack(spacing: 4.5) {
                                I20Icon("square.and.arrow.up", size: 12.0, weight: .bold)
                                Text(L.s("Share")).font(.system(size: TypeScale.snap(12.0), weight: .bold))
                            }
                            .foregroundStyle(DS.night)
                            .padding(.horizontal, 10.5).frame(height: 27)
                            .background(Capsule().fill(DS.mint))
                        }
                        } else {
                            // Build 44: the recap share card is Pro; the recap itself stays free.
                            Button { ProStore.shared.showPaywall(.share) } label: {
                                HStack(spacing: 4.5) {
                                    I20Icon("lock.fill", size: 11.0, weight: .bold)
                                    Text(L.s("Share")).font(.system(size: TypeScale.snap(12.0), weight: .bold))
                                }
                                .foregroundStyle(DS.night)
                                .padding(.horizontal, 10.5).frame(height: 27)
                                .background(Capsule().fill(DS.mint))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .transaction { $0.animation = nil }
            } else if loading {
                SkeletonCard(lines: 3)
            }
        }
        .task(id: leagueKey + "#" + teamId) {
            // Both months at once, off the main thread.
            async let a = MonthRecapCache.get(leagueKey, teamId, Self.month(0))
            async let p = MonthRecapCache.get(leagueKey, teamId, Self.month(1))
            let (now, prev) = await (a, p)
            guard !Task.isCancelled else { return }
            var out: [Int: MonthRecap] = [:]
            if let now { out[0] = now }
            if let prev { out[1] = prev }
            // Early in a month with fewer than 2 games: open on last month (once, before anything is drawn).
            if recaps.isEmpty, (now?.rows.count ?? 0) < 2, prev != nil { back = 1 }
            if out != recaps { recaps = out }
            loading = false
        }
    }
}

/// The card itself (on screen, and rendered for sharing with the crest pre-loaded).
struct MonthRecapView<Controls: View>: View {
    let recap: MonthRecap
    let color: Color
    let crest: UIImage?
    let forShare: Bool
    @ViewBuilder var controls: () -> Controls

    var body: some View {
        VStack(alignment: .leading, spacing: 12.5) {
            HStack(spacing: 9) {
                Group {
                    if let crest { Image(uiImage: crest).resizable().scaledToFit() }
                    else { TeamLogo(url: recap.teamLogo, size: 32.5, fallbackText: "") }
                }
                .frame(width: 34.5, height: 34.5)
                VStack(alignment: .leading, spacing: 1) {
                    Text(L.f("%@ recap", recap.monthTitle)).font(.rounded(20, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.7)
                    Text([recap.teamName, LeagueCatalog.league(recap.leagueKey)?.name(L.language)].compactMap { $0 }.joined(separator: " · "))
                        .font(.system(size: TypeScale.snap(12.0), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1).minimumScaleFactor(0.8)
                }
                Spacer(minLength: 0)
            }
            // W · D · L and goals.
            HStack(spacing: 7.5) {
                tile("\(recap.w)", L.s("Won"), DS.mint)
                if B14.hasDraws(Sport(rawValue: String(recap.leagueKey.split(separator: "/").first ?? "")) ?? .soccer) { tile("\(recap.d)", L.s("Drawn"), DS.mist) }
                tile("\(recap.l)", L.s("Lost"), DS.coralText)
                tile("\u{2066}\(recap.gf)–\(recap.ga)\u{2069}", recap.leagueKey.hasPrefix("soccer/") || recap.leagueKey.hasPrefix("hockey/") ? L.s("Goals") : L.s("Points"), DS.pearl)
            }
            // Every result. b36: a plain two-column grid of fixed-height chips (the flow layout measured all 14
            // chips' ideal widths on every pass); a chip shrinks its text to fit its half instead of growing.
            Grid(alignment: .leading, horizontalSpacing: 5.5, verticalSpacing: 5.5) {
                ForEach(Array(stride(from: 0, to: recap.rows.count, by: 2)), id: \.self) { i in
                    GridRow {
                        chip(recap.rows[i])
                        if i + 1 < recap.rows.count { chip(recap.rows[i + 1]) } else { Color.clear.frame(height: 25.5) }
                    }
                }
            }
            if recap.topScorer != nil || recap.moment != nil {
                VStack(alignment: .leading, spacing: 7.5) {
                    if let n = recap.topScorer {
                        line("figure.soccer", L.s("Top scorer"), n + (recap.topScorerLine.map { " · " + $0 } ?? ""))
                    }
                    if let m = recap.moment { line("sparkles", L.s("Moment of the month"), m) }
                }
            }
            if forShare {
                HStack {
                    Spacer()
                    Text("i24 Sports").font(.system(size: TypeScale.snap(12.0), weight: .heavy, design: .rounded)).foregroundStyle(DS.mist)
                }
            } else {
                controls()
            }
        }
        .padding(16.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: DS.R.card, style: .continuous).fill(forShare ? DS.night : Color(hex: "0C1216").opacity(0.62))
                RoundedRectangle(cornerRadius: DS.R.card, style: .continuous)
                    .fill(LinearGradient(colors: [color.opacity(0.35), .clear], startPoint: .top, endPoint: .center))
            }
        }
        .overlay(RoundedRectangle(cornerRadius: DS.R.card, style: .continuous).strokeBorder(Color.white.opacity(0.10), lineWidth: 1))
    }

    private func chip(_ r: MonthRecap.Row) -> some View {
        let c: Color = r.result == .w ? DS.mint : (r.result == .l ? DS.coralText : DS.mist)
        return HStack(spacing: 4.5) {
            Text(r.result == .w ? L.s("W") : (r.result == .l ? L.s("L") : L.s("D")))
                .font(.system(size: TypeScale.snap(12), weight: .heavy)).foregroundStyle(c)
            Text("\u{2066}\(r.gf)–\(r.ga)\u{2069}").font(.num(13, .bold)).foregroundStyle(DS.pearl)
            Text((r.home ? "" : "@ ") + r.opponent).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist)
            Spacer(minLength: 0)
        }
        .lineLimit(1).minimumScaleFactor(0.7)
        .padding(.horizontal, 8).frame(maxWidth: .infinity, minHeight: 25.5, maxHeight: 25.5, alignment: .leading)
        .background(Capsule().fill(c.opacity(0.12)))
    }

    private func tile(_ v: String, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            // b36 (owner: "1517–1583 Points" ran out of its tile): long values start smaller and shrink to fit.
            Text(v).font(.num(v.count > 6 ? 18 : 24, .heavy)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.4)
                .allowsTightening(true).frame(maxWidth: .infinity)
            Text(label).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 9).padding(.horizontal, 4)
        .background(RoundedRectangle(cornerRadius: 12.5, style: .continuous).fill(Color.white.opacity(0.06)))
    }

    private func line(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            I20Icon(symbol, size: 12.5, weight: .bold).foregroundStyle(DS.champagne)
                .frame(width: 27, height: 27).background(Circle().fill(DS.champagne.opacity(0.14)))
            VStack(alignment: .leading, spacing: 1) {
                Text(title).overlineStyle()
                Text(text).font(.system(size: TypeScale.snap(13.5), weight: .semibold)).foregroundStyle(DS.pearl).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
    }
}

/// Share item: our own image of the recap card (crest loaded first), no link.
struct RecapImage: Transferable {
    let recap: MonthRecap
    let color: Color
    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .png) { item in
            let img = await RecapImage.render(item.recap, color: item.color)
            return img?.pngData() ?? Data()
        }
    }

    @MainActor static func render(_ r: MonthRecap, color: Color) async -> UIImage? {
        var crest: UIImage?
        for u in TeamLogo.candidates(r.teamLogo) {
            if let m = ImageCache.shared.cached(u) { crest = m; break }
            if let m = await ImageCache.shared.image(u) { crest = m; break }
        }
        let view = MonthRecapView(recap: r, color: color, crest: crest, forShare: true) { EmptyView() }
            .frame(width: 342)
            .padding(14.5)
            .background(DS.ink)
            .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 3
        return renderer.uiImage
    }
}
