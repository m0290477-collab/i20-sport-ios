import SwiftUI

/// Legends: 27 legends across 10 sports, 12 head-to-heads (Messi vs Ronaldo pinned and live),
/// full profiles. Exact numbers only; every figure carries its as-of date and sources.
struct LegendsHomeView: View {
    @Environment(LegendsStore.self) private var legends
    @State private var sport: String? = nil
    @State private var selectedLegend: Legend?
    @State private var selectedMatchup: Matchup?

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if let pinned = legends.matchups.first(where: { $0.pinned == true }) {
                    HStack(spacing: 6) {
                        Circle().fill(Color.red).frame(width: 7, height: 7)
                        Text(L.s("Live pair")).font(.caption.weight(.bold)).foregroundStyle(Theme.secondary)
                    }
                    MatchupCard(matchup: pinned, large: true).onTapGesture { selectedMatchup = pinned }
                }

                Text(L.s("Head to Head")).font(.title3.weight(.bold)).padding(.top, 4)
                ForEach(legends.matchups.filter { $0.pinned != true }) { m in
                    MatchupCard(matchup: m, large: false).onTapGesture { selectedMatchup = m }
                }

                Text(L.s("All Legends")).font(.title3.weight(.bold)).padding(.top, 8)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip(nil, L.s("All Legends"))
                        ForEach(legends.file?.sports ?? []) { s in chip(s.id, L.isArabic ? s.ar : s.en) }
                    }
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12)], spacing: 16) {
                    ForEach(legends.all.filter { sport == nil || $0.sport == sport }) { l in
                        Button { selectedLegend = l } label: {
                            VStack(spacing: 6) {
                                LegendFace(legend: l, size: 92, ring: nil)
                                Text(l.name).font(.caption.weight(.semibold)).lineLimit(2).multilineTextAlignment(.center)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 40)
        }
        .task { await legends.refreshLive() }
        .sheet(item: $selectedLegend) { l in LegendProfileView(legendId: l.id) }
        .sheet(item: $selectedMatchup) { m in MatchupDetailView(matchup: m) }
    }

    private func chip(_ id: String?, _ title: String) -> some View {
        Button { withAnimation(.snappy) { sport = id } } label: {
            Text(title).font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(sport == id ? .black : .white)
                .background(Capsule().fill(sport == id ? Color.white : Color.white.opacity(0.12)))
        }
        .buttonStyle(.plain)
    }
}

/// Circular face with one soft entrance and an optional gold ring for the winner.
struct LegendFace: View {
    let legend: Legend
    var size: CGFloat = 80
    var ring: Bool?
    @State private var appeared = false

    var body: some View {
        CachedImage(URL(string: legend.photo.url), contentMode: .fill) {
            Circle().fill(Color.white.opacity(0.1)).overlay(Text(legend.nameEn.prefix(1)).font(.title.bold()))
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(ring == true ? Theme.gold : Color.white.opacity(0.18), lineWidth: ring == true ? 3 : 1))
        .shadow(color: ring == true ? Theme.gold.opacity(0.45) : .clear, radius: 10)
        .scaleEffect(appeared ? 1 : 0.94)
        .opacity(appeared ? 1 : 0)
        .onAppear { withAnimation(.easeOut(duration: 0.45)) { appeared = true } }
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
                    VStack(spacing: 6) {
                        LegendFace(legend: a, size: large ? 96 : 64, ring: edge == true)
                        Text(a.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                    Text("VS").font(.system(size: large ? 22 : 16, weight: .black)).foregroundStyle(Theme.tertiary)
                    VStack(spacing: 6) {
                        LegendFace(legend: b, size: large ? 96 : 64, ring: edge == false)
                        Text(b.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity)
                }
                ForEach(Array(matchup.rows.prefix(large ? 6 : 3).enumerated()), id: \.offset) { _, r in
                    MatchupRowView(matchup: matchup, row: r, a: a, b: b)
                }
                if matchup.snapshot == true {
                    Text(L.s("Documented snapshot")).font(.caption2).foregroundStyle(Theme.tertiary)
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
        HStack {
            value(a.stat(row.aKey), win: w == true)
            Text(L.isArabic ? row.labelAr : row.labelEn).font(.caption).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
            value(b.stat(row.bKey), win: w == false)
        }
        .padding(.vertical, 6).padding(.horizontal, 8)
        .background(RoundedRectangle(cornerRadius: 10).fill(w == nil ? Color.clear : Theme.gold.opacity(0.08)))
    }
    private func value(_ s: LegendStat?, win: Bool) -> some View {
        HStack(spacing: 3) {
            if s?.liveFrom != nil { Circle().fill(Color.red).frame(width: 5, height: 5) }
            Text(s?.display ?? "–").font(.system(size: 18, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                .foregroundStyle(win ? Theme.gold : .white)
            if s?.disputed == true { Image(systemName: "asterisk").font(.system(size: 8)).foregroundStyle(Theme.tertiary) }
        }
        .frame(width: 92)
    }
}

struct MatchupDetailView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let matchup: Matchup
    @State private var profile: Legend?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if let a = store.legends[matchup.a], let b = store.legends[matchup.b] {
                        let edge = store.edge(matchup)
                        HStack {
                            Button { profile = a } label: { LegendFace(legend: a, size: 120, ring: edge == true) }
                            Spacer()
                            Button { profile = b } label: { LegendFace(legend: b, size: 120, ring: edge == false) }
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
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
            .navigationTitle(matchup.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L.s("Done")) { dismiss() } } }
            .sheet(item: $profile) { LegendProfileView(legendId: $0.id) }
        }
        .preferredColorScheme(.dark)
    }
}

/// Lists every distinct source and the as-of dates behind the numbers shown.
struct SourcesFooter: View {
    let stats: [LegendStat]
    var body: some View {
        let notes = stats.compactMap { s in s.note.map { "\(s.label): \($0)" } }
        let sources = Dictionary(stats.flatMap(\.sources).map { ($0.url, $0) }, uniquingKeysWith: { a, _ in a }).values.sorted { $0.name < $1.name }
        VStack(alignment: .leading, spacing: 6) {
            Text(L.s("Sources")).font(.caption.weight(.bold))
            ForEach(notes, id: \.self) { Text("• " + $0).font(.caption2).foregroundStyle(Theme.secondary) }
            ForEach(sources, id: \.url) { s in
                if let u = URL(string: s.url) { Link(s.name, destination: u).font(.caption2) }
            }
            let dates = Set(stats.map(\.asOf)).sorted()
            Text(L.f("as of %@", dates.joined(separator: ", "))).font(.caption2).foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct LegendProfileView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let legendId: String

    var body: some View {
        NavigationStack {
            ScrollView {
                if let l = store.legends[legendId] {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(spacing: 8) {
                            LegendFace(legend: l, size: 150, ring: nil)
                            Text(l.name).font(.title.weight(.bold))
                            Text(L.isArabic ? l.countryAr : l.country).font(.subheadline).foregroundStyle(Theme.secondary)
                            // Small free-licence credit, as Wikimedia requires.
                            Link("\(L.s("Photo")): \(l.photo.author) · \(l.photo.license)", destination: URL(string: l.photo.page)!)
                                .font(.caption2).foregroundStyle(Theme.tertiary)
                        }
                        .frame(maxWidth: .infinity)

                        Text(l.bio).font(.body)

                        HStack {
                            info(L.s("Born"), l.born)
                            if let d = l.died { info(L.s("Died"), d) }
                            if let a = l.age { info(L.s("Age"), "\(a)") }
                        }

                        Text(L.s("Key Numbers")).font(.headline)
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(l.stats) { s in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 4) {
                                        Text(s.display).font(.system(size: 26, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                                        if s.liveFrom != nil { Circle().fill(Color.red).frame(width: 6, height: 6) }
                                    }
                                    Text(s.label).font(.caption).foregroundStyle(Theme.secondary)
                                    Text(s.snapshot == true ? L.s("Documented snapshot") + " · " + s.asOf : L.f("as of %@", s.asOf))
                                        .font(.caption2).foregroundStyle(Theme.tertiary)
                                    if s.disputed == true { Text(L.s("Disputed")).font(.caption2.weight(.bold)).foregroundStyle(.orange) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 14).fill(Theme.card))
                            }
                        }

                        Text(L.s("Titles")).font(.headline)
                        ForEach(l.titles, id: \.groupEn) { g in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L.isArabic ? g.groupAr : g.groupEn).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.gold)
                                ForEach(g.items, id: \.nameEn) { t in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text("\(t.count)×").font(.subheadline.weight(.bold)).monospacedDigit().frame(width: 40, alignment: .leading)
                                        VStack(alignment: .leading) {
                                            Text(L.isArabic ? t.nameAr : t.nameEn).font(.subheadline)
                                            if !t.years.isEmpty { Text(t.years).font(.caption).foregroundStyle(Theme.tertiary) }
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                        }

                        Text(L.s("Career")).font(.headline)
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(l.career, id: \.self) { c in
                                HStack { Text(c.years).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 90, alignment: .leading); Text(c.team).font(.subheadline) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()

                        Text(L.s("Records")).font(.headline)
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(l.records, id: \.en) { r in Label(L.isArabic ? r.ar : r.en, systemImage: "medal.fill").font(.subheadline) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()

                        if let p = l.live?.provider {
                            Text(L.f("Updated live from %@", p == "nhl" ? "NHL API" : p == "mlb" ? "MLB Stats API" : "ESPN"))
                                .font(.caption2).foregroundStyle(Theme.tertiary)
                        }
                        SourcesFooter(stats: l.stats)
                        if let u = URL(string: l.wiki) { Link("Wikipedia", destination: u).font(.caption) }
                    }
                    .padding(16)
                }
            }
            .background(Theme.base)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .topBarTrailing) { Button(L.s("Done")) { dismiss() } } }
        }
        .preferredColorScheme(.dark)
    }

    private func info(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.caption).foregroundStyle(Theme.tertiary)
            Text(v).font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
