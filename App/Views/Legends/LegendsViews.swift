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
        VStack(spacing: 5.5) {
            HStack {
                value(a.stat(row.aKey), win: w == true)
                Text(L.isArabic ? row.labelAr : row.labelEn).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                value(b.stat(row.bKey), win: w == false)
            }
            GeometryReader { g in
                HStack(spacing: 3.0) {
                    Capsule().fill(w == true ? HOF.gold : Color.white.opacity(0.3)).frame(width: max(4, (g.size.width - 3) * CGFloat(va / total)))
                    Capsule().fill(w == false ? HOF.gold : Color.white.opacity(0.3))
                }
            }
            .frame(height: 5.5)
        }
        .padding(.vertical, 7.5).padding(.horizontal, 7.5)
        .background(RoundedRectangle(cornerRadius: 9).fill(w == nil ? Color.clear : Theme.gold.opacity(0.08)))
    }
    private func value(_ s: LegendStat?, win: Bool) -> some View {
        HStack(spacing: 3.0) {
            if s?.liveFrom != nil { Circle().fill(Theme.live).frame(width: 4.5, height: 4.5) }
            Text(s?.display ?? "–").font(.system(size: TypeScale.snap(16.5), weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                .foregroundStyle(win ? Theme.gold : .white)
            if s?.disputed == true { I20Icon("asterisk", size: 7.5).foregroundStyle(Theme.tertiary) }
        }
        .frame(width: 82.5)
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
                VStack(spacing: 14.5) {
                    if let a = store.legends[matchup.a], let b = store.legends[matchup.b] {
                        RivalryCard(matchup: matchup, height: 270)
                            .overlay {
                                HStack(spacing: 0) {
                                    Color.clear.contentShape(Rectangle()).onTapGesture { profile = a }
                                    Color.clear.contentShape(Rectangle()).onTapGesture { profile = b }
                                }
                            }
                        VStack(spacing: 3.5) {
                            ForEach(Array(matchup.rows.enumerated()), id: \.offset) { _, r in MatchupRowView(matchup: matchup, row: r, a: a, b: b) }
                        }
                        .card()
                        SourcesFooter(stats: matchup.rows.compactMap { a.stat($0.aKey) } + matchup.rows.compactMap { b.stat($0.bKey) })
                    }
                }
                .padding(12.5)
                .environment(\.layoutDirection, .leftToRight)
            }
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: matchup.title, leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }))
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
        VStack(alignment: .leading, spacing: 5.5) {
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
                    .padding(.bottom, 12.5)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(store.all.enumerated()), id: \.element.id) { i, l in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 3.0) {
                            Text(l.name).font(.rounded(16, .semibold))
                            Text("\(l.photo.author) · \(l.photo.license)").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                    }
                }
                .padding(.horizontal, 14.5).padding(.vertical, 5.5)
                .background(CardBackground(radius: 19.5))
                // Build 24 (owner): the published lists the Legends come from.
                Text(L.s("Legends rankings")).font(.rounded(17, .heavy)).padding(.top, 19.5).padding(.bottom, 7.5).padding(.horizontal, 3.5)
                VStack(alignment: .leading, spacing: 0) {
                    // Build 25: every published list, each line opening the article it came from.
                    ForEach(Array(store.lists.enumerated()), id: \.element.id) { i, list in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 3.0) {
                            Text((store.sport(list.sport)?.name ?? list.sport) + " · " + (store.isSportLevel(list) ? list.genderName : list.title)).font(.rounded(16, .semibold))
                            LegendSourceLine(list: list)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                    }
                }
                .padding(.horizontal, 14.5).padding(.vertical, 5.5)
                .background(CardBackground(radius: 19.5))
                // Build 11: trophy photos in the trophy cabinets (cropped, set on a dark tile).
                Text(L.s("Trophy photos (cropped)")).font(.rounded(17, .heavy)).padding(.top, 19.5).padding(.bottom, 7.5).padding(.horizontal, 3.5)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(TrophyPhotos.credits.enumerated()), id: \.element.id) { i, c in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 3.0) {
                            Text(c.title).font(.rounded(16, .semibold))
                            Text("\(c.author) · \(c.license)").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 9)
                    }
                }
                .padding(.horizontal, 14.5).padding(.vertical, 5.5)
                .background(CardBackground(radius: 19.5))
                // Build 14: match-day weather forecast (free licence, attribution required).
                Text(L.s("Weather forecast")).font(.rounded(17, .heavy)).padding(.top, 19.5).padding(.bottom, 7.5).padding(.horizontal, 3.5)
                VStack(alignment: .leading, spacing: 3.0) {
                    Text("Open-Meteo.com").font(.rounded(16, .semibold))
                    Text("CC BY 4.0").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 14.5).padding(.vertical, 14.5)
                .background(CardBackground(radius: 19.5))
            }
            .padding(.horizontal, 14.5).padding(.bottom, 28.5)
        }
        .scrollIndicators(.hidden)
        .modifier(DebugScrollY())
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: L.s("Credits & Licenses"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }))
                .background(Theme.base)
        }
    }
}

/// "1987-06-24" → "24 June 1987" in the app language.
enum LegendDate {
    // Perf-rocket4: shared formatters (the MCDate pattern — set up once, never mutated after). This helper
    // allocated two DateFormatters per call. The display formatter is keyed by locale, so a language switch
    // still formats in the new language.
    nonisolated(unsafe) private static let isoDay: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()
    nonisolated(unsafe) private static var prettyByLocale: [String: DateFormatter] = [:]
    private static func prettyFmt(_ locale: Locale) -> DateFormatter {
        if let f = prettyByLocale[locale.identifier] { return f }
        let f = DateFormatter(); f.locale = locale; f.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        prettyByLocale[locale.identifier] = f
        return f
    }
    static func pretty(_ iso: String) -> String {
        guard let d = isoDay.date(from: iso) else { return iso }
        return prettyFmt(L.language.locale).string(from: d)
    }
}

/// Perf-rocket4: one shared decimal NumberFormatter per app locale (same pattern as LegendDate above).
/// CountUpText.text allocated one per access — on every step of its count-up animation — and the quiz
/// answer formatter did the same per call. Integral values format identically with maximumFractionDigits 0.
enum LegendNum {
    nonisolated(unsafe) private static var byLocale: [String: NumberFormatter] = [:]
    static func decimal(_ locale: Locale) -> NumberFormatter {
        if let f = byLocale[locale.identifier] { return f }
        let f = NumberFormatter(); f.numberStyle = .decimal; f.locale = locale; f.maximumFractionDigits = 0
        byLocale[locale.identifier] = f
        return f
    }
}
