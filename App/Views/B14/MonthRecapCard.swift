import SwiftUI
import UIKit

// MARK: - Build 14: monthly team recap (owner item 5)
//
// Team page → Results: the month in one card — W·D·L, goals for and against, every result as a chip, the top
// scorer and the best moment (late winner / big night) — with a Share button that renders our own image.

struct MonthRecapCard: View {
    let leagueKey: String
    let teamId: String
    let color: Color
    /// 0 = this month, 1 = last month.
    @State private var back = 0
    @State private var recap: MonthRecap?
    @State private var loading = true
    @State private var auto = true

    private func month(_ back: Int) -> Date {
        Calendar.current.date(byAdding: .month, value: -back, to: Date()) ?? Date()
    }

    var body: some View {
        Group {
            if let r = recap {
                MonthRecapView(recap: r, color: color, crest: nil, forShare: false) {
                    HStack(spacing: 5.5) {
                        ForEach([0, 1], id: \.self) { b in
                            let on = b == back
                            Button { auto = false; back = b } label: {
                                Text(b == 0 ? L.s("This month") : L.s("Last month"))
                                    .font(.system(size: TypeScale.snap(12), weight: .bold))
                                    .foregroundStyle(on ? DS.night : DS.pearl)
                                    .padding(.horizontal, 9).frame(height: 25.5)
                                    .background(Capsule().fill(on ? DS.pearl : Color.white.opacity(0.10)))
                            }
                            .buttonStyle(.plain)
                        }
                        Spacer(minLength: 6)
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
                    }
                }
            } else if loading {
                SkeletonCard(lines: 3)
            }
        }
        .task(id: "\(leagueKey)#\(teamId)#\(back)") {
            loading = true
            var r = await MonthRecap.build(leagueKey: leagueKey, teamId: teamId, month: month(back))
            // Early in a month with no games yet: open on last month.
            if auto, back == 0, (r?.rows.count ?? 0) < 2 {
                if let prev = await MonthRecap.build(leagueKey: leagueKey, teamId: teamId, month: month(1)) { r = prev; back = 1 }
            }
            guard !Task.isCancelled else { return }
            recap = r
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
            // Every result.
            FlowRow(spacing: 5.5) {
                ForEach(recap.rows) { r in
                    let c: Color = r.result == .w ? DS.mint : (r.result == .l ? DS.coralText : DS.mist)
                    HStack(spacing: 4.5) {
                        Text(r.result == .w ? L.s("W") : (r.result == .l ? L.s("L") : L.s("D")))
                            .font(.system(size: TypeScale.snap(12), weight: .heavy)).foregroundStyle(c)
                        Text("\u{2066}\(r.gf)–\(r.ga)\u{2069}").font(.num(13, .bold)).foregroundStyle(DS.pearl)
                        Text((r.home ? "" : "@ ") + r.opponent).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                    }
                    .padding(.horizontal, 8).frame(height: 25.5)
                    .background(Capsule().fill(c.opacity(0.12)))
                    .fixedSize()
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

    private func tile(_ v: String, _ label: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.num(24, .heavy)).foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.6)
            Text(label).font(.system(size: TypeScale.snap(12), weight: .semibold)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 9)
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
