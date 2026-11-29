import SwiftUI

/// Legends: 27 legends across 10 sports, 12 head-to-heads (Messi vs Ronaldo pinned and live),
/// full profiles. Exact numbers only; every figure carries its as-of date and sources.
struct LegendsHomeLegacy: View {
    @Environment(LegendsStore.self) private var legends
    @State private var sport: String? = nil
    @State private var selectedLegend: Legend?
    @State private var selectedMatchup: Matchup?
    @State private var showCompare = false
    @State private var showQuiz = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                OnThisDayCard()
                HStack(spacing: 10) {
                    Button { showCompare = true } label: { Label(L.s("Compare"), systemImage: "arrow.left.arrow.right").frame(maxWidth: .infinity).card(padding: 12) }
                    Button { showQuiz = true } label: { Label(L.s("Legends Quiz"), systemImage: "questionmark.bubble").frame(maxWidth: .infinity).card(padding: 12) }
                }
                .buttonStyle(.plain).font(.rounded(15, .semibold))
                if let pinned = legends.matchups.first(where: { $0.pinned == true }) {
                    HStack(spacing: 6) {
                        Circle().fill(Theme.live).frame(width: 7, height: 7)
                        Text(L.s("Live pair")).font(.rounded(12, .bold)).foregroundStyle(Theme.secondary)
                    }
                    MatchupCard(matchup: pinned, large: true).onTapGesture { selectedMatchup = pinned }
                }

                Text(L.s("Head to Head")).font(.rounded(20, .bold)).padding(.top, 4)
                ForEach(legends.matchups.filter { $0.pinned != true }) { m in
                    MatchupCard(matchup: m, large: false).onTapGesture { selectedMatchup = m }
                }

                Text(L.s("All Legends")).font(.rounded(20, .bold)).padding(.top, 8)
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
                                Text(l.name).font(.rounded(12, .semibold)).lineLimit(2).multilineTextAlignment(.center)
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
        .sheet(isPresented: $showCompare) { CustomCompareView() }
        .sheet(isPresented: $showQuiz) { LegendsQuizView() }
    }

    private func chip(_ id: String?, _ title: String) -> some View {
        Button { withAnimation(Theme.ease) { sport = id } } label: {
            Text(title).font(.rounded(15, .semibold))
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
                SheetHeader(title: matchup.title, trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
            }
            .fontDesign(.rounded)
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
        VStack(alignment: .leading, spacing: 6) {
            ForEach(notes, id: \.self) { Text("• " + $0).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true) }
            let dates = Set(stats.map(\.asOf)).sorted()
            Text(L.f("as of %@", dates.joined(separator: ", "))).font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct LegendProfileLegacy: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let legendId: String
    @State private var showCredits = false

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
            ScrollView {
                if let l = store.legends[legendId] {
                    VStack(alignment: .leading, spacing: 16) {
                        VStack(spacing: 8) {
                            LegendFace(legend: l, size: 132, ring: nil)
                                .padding(.top, 8)
                            // Photo credit (licence requirement): its own small line, the only tap target for credits here.
                            Button { showCredits = true } label: {
                                HStack(spacing: 4) {
                                    Image(systemName: "camera").font(.system(size: 10, weight: .bold))
                                    Text(L.s("Photo credit")).font(.rounded(11, .semibold))
                                }
                                .foregroundStyle(Theme.tertiary)
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L.s("Photo credit"))
                            Text(l.name).font(.rounded(28, .bold)).multilineTextAlignment(.center)
                            // Country: plain text (no national-team pages yet), never a hidden credits button.
                            Text(L.isArabic ? l.countryAr : l.country).font(.rounded(15, .medium)).foregroundStyle(Theme.secondary)
                        }
                        .frame(maxWidth: .infinity)

                        Text(l.bio).font(.rounded(17, .regular))

                        HStack {
                            info(L.s("Born"), LegendDate.pretty(l.born))
                            if let d = l.died { info(L.s("Died"), LegendDate.pretty(d)) }
                            if let a = l.age { info(L.s("Age"), "\(a)") }
                        }

                        Text(L.s("Key Numbers")).font(.rounded(18, .heavy))
                        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                            ForEach(l.stats) { s in
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack(spacing: 5) {
                                        Text(s.display).font(.rounded(24, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                                        if s.liveFrom != nil { Circle().fill(Theme.live).frame(width: 6, height: 6) }
                                    }
                                    Text(s.label).font(.rounded(13, .medium)).foregroundStyle(Theme.secondary)
                                        .lineLimit(2, reservesSpace: true)
                                    Text(s.snapshot == true ? L.s("Documented snapshot") + " · " + s.asOf : L.f("as of %@", s.asOf))
                                        .font(.rounded(11, .regular)).foregroundStyle(Theme.tertiary)
                                    if s.disputed == true { Text(L.s("Disputed")).font(.rounded(11, .bold)).foregroundStyle(.orange) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
                                .padding(12)
                                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.card))
                            }
                        }

                        Text(L.s("Titles")).font(.rounded(18, .heavy))
                        ForEach(l.titles, id: \.groupEn) { g in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(L.isArabic ? g.groupAr : g.groupEn).font(.rounded(15, .semibold)).foregroundStyle(Theme.gold)
                                ForEach(g.items, id: \.nameEn) { t in
                                    HStack(alignment: .firstTextBaseline) {
                                        Text("\(t.count)×").font(.rounded(15, .bold)).monospacedDigit().frame(width: 40, alignment: .leading)
                                        VStack(alignment: .leading) {
                                            Text(L.isArabic ? t.nameAr : t.nameEn).font(.rounded(15, .regular))
                                            if !t.years.isEmpty { Text(t.years).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary) }
                                        }
                                    }
                                }
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .card()
                        }

                        Text(L.s("Career")).font(.rounded(18, .heavy))
                        VStack(alignment: .leading, spacing: 8) {
                            ForEach(l.career, id: \.self) { c in
                                HStack { Text(c.years).font(.caption.monospacedDigit()).foregroundStyle(Theme.secondary).frame(width: 90, alignment: .leading); Text(c.team).font(.rounded(15, .regular)) }
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()

                        Text(L.s("Records")).font(.rounded(18, .heavy))
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(l.records, id: \.en) { r in Label(L.isArabic ? r.ar : r.en, systemImage: "medal.fill").font(.rounded(15, .regular)) }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card()

                        Text(L.s("Timeline")).font(.rounded(18, .heavy))
                        LegendTimeline(legend: l).id("timeline")
                        SourcesFooter(stats: l.stats)
                    }
                    .padding(16)
                }
            }
            #if DEBUG
            .task {
                if UserDefaults.standard.string(forKey: "tab") == "timeline" {
                    try? await Task.sleep(for: .seconds(2))
                    proxy.scrollTo("timeline", anchor: .top)
                }
            }
            #endif
            }
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: "", trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
            }
            .fontDesign(.rounded)
            .sheet(isPresented: $showCredits) { NavigationStack { CreditsView() } }
        }
        .preferredColorScheme(.dark)
    }

    private func info(_ k: String, _ v: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
            Text(v).font(.rounded(15, .semibold)).monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: - Timeline slider (year by year)

struct LegendTimeline: View {
    @Environment(LegendsStore.self) private var store
    let legend: Legend
    @State private var index = 0
    @State private var dragging = false
    @State private var didInit = false

    var body: some View {
        let entries = store.timeline(for: legend)
        if entries.isEmpty { EmptyView() } else {
            let i = min(max(index, 0), entries.count - 1)
            let e = entries[i]
            // Fixed layout: the lines area is as tall as the busiest year, so nothing below moves while scrubbing.
            let maxLines = max(1, entries.map(\.lines.count).max() ?? 1)
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(String(e.year)).font(.system(size: 34, weight: .heavy)).fontWidth(.condensed).monospacedDigit()
                        .id("y\(i)")
                        .transition(.opacity)
                    Spacer()
                    Label("\(e.titlesSoFar)", systemImage: "trophy.fill").font(.rounded(18, .heavy)).foregroundStyle(Theme.gold)
                        .monospacedDigit()
                }
                VStack(alignment: .leading, spacing: 6) {
                    ForEach(e.lines, id: \.self) { Text($0).font(.rounded(15, .medium)).lineLimit(1).minimumScaleFactor(0.8) }
                }
                .id("l\(i)")
                .transition(.opacity)
                .frame(maxWidth: .infinity, minHeight: CGFloat(maxLines) * 24, alignment: .topLeading)
                .clipped()
                ScrubBar(index: $index, count: entries.count, dragging: $dragging)
                HStack {
                    Text(String(entries.first?.year ?? 0)); Spacer(); Text(String(entries.last?.year ?? 0))
                }
                .font(.rounded(13, .medium)).foregroundStyle(Theme.tertiary).monospacedDigit()
            }
            // While the finger is down every step is instant (no stacked fades); a tap-step crossfades.
            .animation(dragging ? nil : .easeInOut(duration: 0.18), value: i)
            .environment(\.layoutDirection, .leftToRight)
            .card()
            #if DEBUG
            .onAppear {
                guard !didInit else { return }
                didInit = true
                if UserDefaults.standard.string(forKey: "tab") == "timeline", let k = entries.firstIndex(where: { $0.year == 2021 }) { index = k }
            }
            #endif
        }
    }
}

/// Year scrubber: gold fill, round thumb, a tick per step, haptic on every step.
struct ScrubBar: View {
    @Binding var index: Int
    let count: Int
    @Binding var dragging: Bool
    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width - 28
            let frac = count > 1 ? CGFloat(index) / CGFloat(count - 1) : 0
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12)).frame(height: 6).padding(.horizontal, 14)
                Capsule().fill(Theme.gold).frame(width: max(6, w * frac + 6), height: 6).padding(.leading, 14)
                Circle().fill(Color.white).frame(width: 28, height: 28)
                    .shadow(color: .black.opacity(0.35), radius: 4, y: 1)
                    .offset(x: w * frac)
            }
            .frame(height: 32)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in
                    dragging = true
                    let f = min(max((v.location.x - 14) / max(w, 1), 0), 1)
                    let n = Int((f * CGFloat(count - 1)).rounded())
                    if n != index { index = n; Haptics.select() }
                }
                .onEnded { _ in dragging = false })
        }
        .frame(height: 32)
        .accessibilityElement()
        .accessibilityLabel(L.s("Timeline"))
        .accessibilityAdjustableAction { dir in
            switch dir {
            case .increment: index = min(index + 1, count - 1)
            case .decrement: index = max(index - 1, 0)
            default: break
            }
        }
    }
}

// MARK: - On this day

struct OnThisDayCard: View {
    @Environment(LegendsStore.self) private var store
    @State private var open: Legend?
    var body: some View {
        let events = store.onThisDay()
        if !events.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Label(L.s("On this day"), systemImage: "calendar").font(.rounded(18, .heavy)).foregroundStyle(Theme.gold)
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
            .sheet(item: $open) { LegendProfileView(legendId: $0.id) }
        }
    }
}

// MARK: - Custom compare

struct CustomCompareView: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var a: String = "messi"
    @State private var b: String = "ronaldo"

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 14) {
                    HStack {
                        picker($a, exclude: b, sport: nil)
                        Text("VS").font(.rounded(17, .black)).foregroundStyle(Theme.tertiary)
                        picker($b, exclude: a, sport: store.legends[a]?.sport)
                    }
                    if let la = store.legends[a], let lb = store.legends[b], la.sport == lb.sport {
                        MatchupCard(matchup: store.customMatchup(la, lb), large: true)
                    }
                }
                .padding(14)
            }
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: L.s("Compare"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
            }
            .fontDesign(.rounded)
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
                Image(systemName: "chevron.up.chevron.down").font(.rounded(11, .regular)).foregroundStyle(Theme.tertiary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Quiz (no money, just fun)

struct LegendsQuizLegacy: View {
    @Environment(LegendsStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var questions: [LegendsStore.QuizQuestion] = []
    @State private var index = 0
    @State private var score = 0
    @State private var picked: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                if index < questions.count {
                    let q = questions[index]
                    Text("\(index + 1) / \(questions.count)").font(.rounded(12, .regular)).foregroundStyle(Theme.tertiary)
                    Text(q.prompt).font(.rounded(20, .bold)).multilineTextAlignment(.center)
                    HStack(spacing: 16) {
                        ForEach(q.options) { l in
                            Button {
                                guard picked == nil else { return }
                                picked = l.id
                                if l.id == q.answerId { score += 1; UINotificationFeedbackGenerator().notificationOccurred(.success) }
                                else { UINotificationFeedbackGenerator().notificationOccurred(.error) }
                            } label: {
                                VStack(spacing: 8) {
                                    LegendFace(legend: l, size: 110, ring: picked == nil ? nil : l.id == q.answerId)
                                    Text(l.name).font(.rounded(15, .semibold)).lineLimit(1)
                                }
                                .opacity(picked == nil || l.id == q.answerId ? 1 : 0.4)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    if picked != nil {
                        Text(q.detail).font(.rounded(15, .regular)).foregroundStyle(Theme.secondary).transition(.opacity)
                        Button(L.s("Next")) { withAnimation(Theme.ease) { picked = nil; index += 1 } }
                            .font(.rounded(18, .heavy)).foregroundStyle(.black).padding(.horizontal, 28).padding(.vertical, 10).background(Capsule().fill(.white))
                    }
                } else if !questions.isEmpty {
                    Image(systemName: "crown.fill").font(.system(size: 50)).foregroundStyle(Theme.gold)
                    Text("\(score) / \(questions.count)").font(.system(size: 48, weight: .heavy)).monospacedDigit()
                    Button(L.s("Play again")) { start() }
                        .font(.rounded(18, .heavy)).foregroundStyle(.black).padding(.horizontal, 28).padding(.vertical, 10).background(Capsule().fill(.white))
                }
                Spacer()
            }
            .padding(20)
            .animation(Theme.ease, value: picked)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.base)
            .toolbar(.hidden, for: .navigationBar)
            .safeAreaInset(edge: .top, spacing: 0) {
                SheetHeader(title: L.s("Legends Quiz"), trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 44) { dismiss() }))
            }
            .fontDesign(.rounded)
            .onAppear { if questions.isEmpty { start() } }
        }
        .preferredColorScheme(.dark)
    }

    private func start() { questions = store.quiz(count: 10); index = 0; score = 0; picked = nil }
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
        .fontDesign(.rounded)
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
