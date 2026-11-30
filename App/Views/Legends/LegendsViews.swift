import SwiftUI

/// One comparison row; the winning side is gold.
struct MatchupRowView: View {
    @Environment(LegendsStore.self) private var store
    let matchup: Matchup
    let row: MatchupRow
    let a: Legend
    let b: Legend
    var body: some View {
        let w = store.winner(row, matchup)
        let va = a.stat(row.aKey)?.value ?? 0, vb = b.stat(row.bKey)?.value ?? 0
        let total = max(va + vb, 0.0001)
        VStack(spacing: 5) {
            HStack {
                value(a.stat(row.aKey), win: w == true)
                Text(L.isArabic ? row.labelAr : row.labelEn).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                value(b.stat(row.bKey), win: w == false)
            }
            GeometryReader { g in
                HStack(spacing: 2.5) {
                    Capsule().fill(w == true ? HOF.gold : Color.white.opacity(0.3)).frame(width: max(4, (g.size.width - 3) * CGFloat(va / total)))
                    Capsule().fill(w == false ? HOF.gold : Color.white.opacity(0.3))
                }
            }
            .frame(height: 5)
        }
        .padding(.vertical, 6.5).padding(.horizontal, 6.5)
        .background(RoundedRectangle(cornerRadius: 8).fill(w == nil ? Color.clear : Theme.gold.opacity(0.08)))
    }
    private func value(_ s: LegendStat?, win: Bool) -> some View {
        HStack(spacing: 2.5) {
            if s?.liveFrom != nil { Circle().fill(Theme.live).frame(width: 4, height: 4) }
            Text(s?.display ?? "–").font(.system(size: 14.5, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                .foregroundStyle(win ? Theme.gold : .white)
            if s?.disputed == true { I20Icon("asterisk", size: 6.5).foregroundStyle(Theme.tertiary) }
        }
        .frame(width: 73.5)
    }
}

struct MatchupDetailView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @Environment(Router.self) private var router
    let matchup: Matchup
    @State private var profile: Legend?

    var body: some View {
        MaybeNavigationStack {
            ScrollView {
                VStack(spacing: 13) {
                    if let a = store.legends[matchup.a], let b = store.legends[matchup.b] {
                        RivalryCard(matchup: matchup, height: 240)
                            .overlay {
                                HStack(spacing: 0) {
                                    Color.clear.contentShape(Rectangle()).onTapGesture { profile = a }
                                    Color.clear.contentShape(Rectangle()).onTapGesture { profile = b }
                                }
                            }
                        VStack(spacing: 3) {
                            ForEach(Array(matchup.rows.enumerated()), id: \.offset) { _, r in MatchupRowView(matchup: matchup, row: r, a: a, b: b) }
                        }
                        .card()
                        SourcesFooter(stats: matchup.rows.compactMap { a.stat($0.aKey) } + matchup.rows.compactMap { b.stat($0.bKey) })
                    }
                }
                .padding(11)
                .environment(\.layoutDirection, .leftToRight)
            }
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: matchup.title, leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 35) { dismiss() }))
                    .pinnedTopBar()
            }
            .pushOnSet($profile) { router.push(DetailRoute.legend($0.id)) }
        }
        .preferredColorScheme(.dark)
    }
}

/// Lists every distinct source and the as-of dates behind the numbers shown.
struct SourcesFooter: View {
    let stats: [LegendStat]
    var body: some View {
        let notes = stats.compactMap { s in s.note.map { "\(s.label): \($0)" } }
        VStack(alignment: .leading, spacing: 5) {
            ForEach(notes, id: \.self) { Text("• " + $0).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
            let dates = Set(stats.map(\.asOf)).sorted()
            Text(L.f("as of %@", dates.joined(separator: ", "))).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - Credits & Licenses (photo credits required by the free licences)

struct CreditsView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Text(L.s("Legend photos are used under their free licences. Each photo's author and licence are listed below."))
                    .font(.rounded(14, .medium)).foregroundStyle(Theme.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .card(padding: 14)
                    .padding(.bottom, 11)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(store.all.enumerated()), id: \.element.id) { i, l in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(l.name).font(.rounded(16, .semibold))
                            Text("\(l.photo.author) · \(l.photo.license)").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 13).padding(.vertical, 5)
                .background(CardBackground(radius: 17.5))
                // Build 11: trophy photos in the trophy cabinets (cropped, set on a dark tile).
                Text(L.s("Trophy photos (cropped)")).font(.rounded(17, .heavy)).padding(.top, 17.5).padding(.bottom, 6.5).padding(.horizontal, 3)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(TrophyPhotos.credits.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 2.5) {
                            Text(c.title).font(.rounded(16, .semibold))
                            Text("\(c.author) · \(c.license)").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                    }
                }
                .padding(.horizontal, 13).padding(.vertical, 5)
                .background(CardBackground(radius: 17.5))
                // Build 14: match-day weather forecast (free licence, attribution required).
                Text(L.s("Weather forecast")).font(.rounded(17, .heavy)).padding(.top, 17.5).padding(.bottom, 6.5).padding(.horizontal, 3)
                VStack(alignment: .leading, spacing: 2.5) {
                    Text("Open-Meteo.com").font(.rounded(16, .semibold))
                    Text("CC BY 4.0").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 13).padding(.vertical, 13)
                .background(CardBackground(radius: 17.5))
            }
            .padding(.horizontal, 13).padding(.bottom, 25.5)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: L.s("Credits & Licenses"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 35) { dismiss() }))
                .background(Theme.base)
        }
    }
}

/// "1987-06-24" → "24 June 1987" in the app language.
enum LegendDate {
    static func pretty(_ iso: String) -> String {
        let p = DateFormatter(); p.dateFormat = "yyyy-MM-dd"; p.locale = Locale(identifier: "en_US_POSIX")
        guard let d = p.date(from: iso) else { return iso }
        let f = DateFormatter(); f.locale = L.language.locale; f.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        return f.string(from: d)
    }
}
