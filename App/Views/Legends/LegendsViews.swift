import SwiftUI

/// Circular face with one soft entrance and an optional gold ring for the winner.
struct LegendFace: View {
    let legend: Legend
    var size: CGFloat = 80
    var ring: Bool?
    @State private var appeared = false

    var body: some View {
        CachedImage(URL(string: legend.photo.url), contentMode: .fill, fillAlignment: .top) {
            Circle().fill(Color.white.opacity(0.1)).overlay(Text(legend.nameEn.prefix(1)).font(.title.bold()))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(ring == true ? Theme.gold : Color.white.opacity(0.18), lineWidth: ring == true ? 2.5 : 1))
        .shadow(color: ring == true ? Theme.gold.opacity(0.45) : .clear, radius: 10)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(.easeInOut(duration: 0.25)) { appeared = true } }
    }
}

struct MatchupCard: View {
    @Environment(LegendsStore.self) private var store
    let matchup: Matchup
    let large: Bool

    var body: some View {
        if let a = store.legends[matchup.a], let b = store.legends[matchup.b] {
            let edge = store.edge(matchup)
            VStack(spacing: 12) {
                HStack {
                    VStack(spacing: 8) {
                        LegendFace(legend: a, size: large ? 84 : 60, ring: edge == true)
                        Text(a.name).font(.rounded(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                    Text("VS").font(.system(size: large ? 22 : 16, weight: .black)).foregroundStyle(Theme.tertiary)
                    VStack(spacing: 8) {
                        LegendFace(legend: b, size: large ? 84 : 60, ring: edge == false)
                        Text(b.name).font(.rounded(14, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                ForEach(Array(matchup.rows.prefix(large ? 6 : 3).enumerated()), id: \.offset) { _, r in
                    MatchupRowView(matchup: matchup, row: r, a: a, b: b)
                }
                if matchup.snapshot == true {
                    Text(L.s("Documented snapshot")).font(.rounded(11, .regular)).foregroundStyle(Theme.tertiary)
                }
            }
            .card()
            .environment(\.layoutDirection, .leftToRight)
        }
    }
}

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
        VStack(spacing: 6) {
            HStack {
                value(a.stat(row.aKey), win: w == true)
                Text(L.isArabic ? row.labelAr : row.labelEn).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                value(b.stat(row.bKey), win: w == false)
            }
            GeometryReader { g in
                HStack(spacing: 3) {
                    Capsule().fill(w == true ? HOF.gold : Color.white.opacity(0.3)).frame(width: max(4, (g.size.width - 3) * CGFloat(va / total)))
                    Capsule().fill(w == false ? HOF.gold : Color.white.opacity(0.3))
                }
            }
            .frame(height: 6)
        }
        .padding(.vertical, 8).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(w == nil ? Color.clear : Theme.gold.opacity(0.08)))
    }
    private func value(_ s: LegendStat?, win: Bool) -> some View {
        HStack(spacing: 3) {
            if s?.liveFrom != nil { Circle().fill(Theme.live).frame(width: 5, height: 5) }
            Text(s?.display ?? "–").font(.system(size: 18, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                .foregroundStyle(win ? Theme.gold : .white)
            if s?.disputed == true { I20Icon("asterisk", size: 8).foregroundStyle(Theme.tertiary) }
        }
        .frame(width: 92)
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
                VStack(spacing: 16) {
                    if let a = store.legends[matchup.a], let b = store.legends[matchup.b] {
                        RivalryCard(matchup: matchup, height: 300)
                            .overlay {
                                HStack(spacing: 0) {
                                    Color.clear.contentShape(Rectangle()).onTapGesture { profile = a }
                                    Color.clear.contentShape(Rectangle()).onTapGesture { profile = b }
                                }
                            }
                        VStack(spacing: 4) {
                            ForEach(Array(matchup.rows.enumerated()), id: \.offset) { _, r in MatchupRowView(matchup: matchup, row: r, a: a, b: b) }
                        }
                        .card()
                        SourcesFooter(stats: matchup.rows.compactMap { a.stat($0.aKey) } + matchup.rows.compactMap { b.stat($0.bKey) })
                    }
                }
                .padding(14)
                .environment(\.layoutDirection, .leftToRight)
            }
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: matchup.title, leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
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
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { Text("• " + $0).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
            let dates = Set(stats.map(\.asOf)).sorted()
            Text(L.f("as of %@", dates.joined(separator: ", "))).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

// MARK: - On this day

struct OnThisDayCard: View {
    @Environment(LegendsStore.self) private var store
    @Environment(Router.self) private var router
    @State private var open: Legend?
    var body: some View {
        let events = store.onThisDay()
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(L.s("On this day"), systemImage: "calendar").font(.serif(18)).foregroundStyle(Theme.gold)
                ForEach(events.prefix(3)) { e in
                    if let l = store.legends[e.legendId] {
                        Button { open = l } label: {
                            HStack(spacing: 10) {
                                LegendFace(legend: l, size: 40, ring: nil)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.text).font(.rounded(15, .semibold)).multilineTextAlignment(.leading)
                                    Text(String(e.date.prefix(4))).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                                }
                                Spacer()
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .card()
            .pushOnSet($open) { router.push(DetailRoute.legend($0.id)) }
        }
    }
}

// MARK: - Custom compare

struct CustomCompareView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var a: String = "messi"
    @State private var b: String = "ronaldo"
    @Environment(\.i20Main) private var isMain

    var body: some View {
        MaybeNavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    if isMain {
                        MainTitle(title: L.s("Compare"), glyph: "stats", tint: DS.lilac,
                                  subtitle: L.s("Pick two legends of the same sport and see who leads."), tip: .compare)
                    }
                    HStack {
                        picker($a, exclude: b, sport: nil)
                        Text("VS").font(.serif(17)).foregroundStyle(Theme.tertiary)
                        picker($b, exclude: a, sport: store.legends[a]?.sport)
                    }
                    if let la = store.legends[a], let lb = store.legends[b], la.sport == lb.sport {
                        MatchupCard(matchup: store.customMatchup(la, lb), large: true)
                    }
                }
                .padding(14)
            }
            .background(isMain ? Color.clear : Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                if !isMain {
                    SheetHeader(title: L.s("Compare"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
                        .pinnedTopBar()
                }
            }
            .onChange(of: a) { _, new in
                // Keep both picks in the same sport.
                if store.legends[b]?.sport != store.legends[new]?.sport {
                    b = store.all.first { $0.sport == store.legends[new]?.sport && $0.id != new }?.id ?? b
                }
            }
        }
        .preferredColorScheme(.dark)
    }

    private func picker(_ sel: Binding<String>, exclude: String, sport: String?) -> some View {
        Menu {
            ForEach(store.all.filter { $0.id != exclude && (sport == nil || $0.sport == sport) }) { l in
                Button(l.name) { sel.wrappedValue = l.id }
            }
        } label: {
            VStack(spacing: 6) {
                if let l = store.legends[sel.wrappedValue] { LegendFace(legend: l, size: 70, ring: nil); Text(l.name).font(.rounded(12, .semibold)).lineLimit(1) }
                I20Icon("chevron.up.chevron.down", size: 11, weight: .regular).foregroundStyle(Theme.tertiary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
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
                    .padding(.bottom, 14)
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(store.all.enumerated()), id: \.element.id) { i, l in
                        if i > 0 { Rectangle().fill(Theme.hairline).frame(height: 1) }
                        VStack(alignment: .leading, spacing: 3) {
                            Text(l.name).font(.rounded(16, .semibold))
                            Text("\(l.photo.author) · \(l.photo.license)").font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 10)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
                .background(CardBackground(radius: 22))
            }
            .padding(.horizontal, 16).padding(.bottom, 32)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base)
        .toolbar(.hidden, for: .navigationBar)
        .safeAreaInset(edge: .top, spacing: 0) {
            SheetHeader(title: L.s("Credits & Licenses"), leading: AnyView(CircleIconButton(systemImage: "chevron.backward", size: 44) { dismiss() }))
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
