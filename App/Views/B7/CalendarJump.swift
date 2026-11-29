import SwiftUI

/// Calendar button for the Home header: our own month grid (not the stock picker), then that day's games.
struct CalendarJumpButton: View {
    @State private var show = false
    var body: some View {
        Button { Haptics.select(); show = true } label: {
            Image(systemName: "calendar").font(.system(size: 17, weight: .bold))
                .frame(width: 44, height: 44)
                .background(Circle().fill(Color.white.opacity(0.1)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.12)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(L.s("Jump to a date"))
        .sheet(isPresented: $show) { SheetNav { CalendarJumpView() } }
        #if DEBUG
        .task { if UserDefaults.standard.bool(forKey: "calendar") { try? await Task.sleep(for: .seconds(3)); show = true } }
        #endif
    }
}

struct CalendarJumpView: View {
    @Environment(DataStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State private var month: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var picked: Date = Calendar.current.startOfDay(for: Date())
    @State private var results: [(String, [Game])] = []
    private var knownResults: [(String, [Game])] { results.filter { LeagueCatalog.league($0.0) != nil } }
    @State private var loading = false

    private var cal: Calendar { var c = Calendar.current; c.locale = L.language.locale; return c }
    private var leagues: [String] { Array(Set(store.prefs.followedLeagues + store.myTeamLeagues)).sorted { (store.prefs.followedLeagues.firstIndex(of: $0) ?? 99) < (store.prefs.followedLeagues.firstIndex(of: $1) ?? 99) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                SheetHeader(title: L.s("Jump to a date"),
                            trailing: AnyView(CircleIconButton(systemImage: "xmark", size: 40) { dismiss() }))
                monthCard
                dayResults
            }
            .padding(.horizontal, 12).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .task(id: picked) { await load() }
        #if DEBUG
        .onAppear { if let d = UserDefaults.standard.string(forKey: "calday").flatMap(Int.init) { picked = cal.date(byAdding: .day, value: d, to: cal.startOfDay(for: Date())) ?? picked } }
        #endif
        .presentationDragIndicator(.visible)
        .preferredColorScheme(.dark)
    }

    private var monthCard: some View {
        VStack(spacing: 12) {
            HStack {
                CircleIconButton(systemImage: "chevron.backward", size: 36) { shift(-1) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(L.language.locale))).font(.rounded(19, .heavy))
                Spacer()
                CircleIconButton(systemImage: "chevron.forward", size: 36) { shift(1) }
            }
            let symbols = cal.veryShortStandaloneWeekdaySymbols
            let first = cal.firstWeekday - 1
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(symbols[(i + first) % 7]).font(.rounded(12, .heavy)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 6) {
                ForEach(Array(days().enumerated()), id: \.offset) { _, d in
                    if let d {
                        let isPicked = cal.isDate(d, inSameDayAs: picked)
                        let isToday = cal.isDateInToday(d)
                        Button { Haptics.select(); picked = d } label: {
                            Text("\(cal.component(.day, from: d))").font(.rounded(16, isPicked || isToday ? .heavy : .semibold)).monospacedDigit()
                                .frame(maxWidth: .infinity).frame(height: 40)
                                .foregroundStyle(isPicked ? Color.black : isToday ? Theme.brand : .white)
                                .background(Circle().fill(isPicked ? Theme.brand : Color.clear).frame(width: 40, height: 40))
                                .overlay(Circle().strokeBorder(isToday && !isPicked ? Theme.brand.opacity(0.6) : .clear, lineWidth: 1.5).frame(width: 40, height: 40))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 40)
                    }
                }
            }
            HStack(spacing: 8) {
                quick(L.s("Yesterday"), -1)
                quick(L.s("Today"), 0)
                quick(L.s("Tomorrow"), 1)
                quick(L.s("Next week"), 7)
            }
        }
        .card(tint: Theme.brand)
    }

    private func quick(_ t: String, _ off: Int) -> some View {
        Button {
            Haptics.select()
            let d = cal.date(byAdding: .day, value: off, to: cal.startOfDay(for: Date())) ?? Date()
            picked = d
            month = cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
        } label: {
            Text(t).font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity).frame(height: 34)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var dayResults: some View {
        Text(picked.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.language.locale)))
            .font(.rounded(20, .heavy)).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 6)
        if loading && results.isEmpty {
            SkeletonCard(lines: 4)
        } else if results.isEmpty {
            EmptyCard(title: L.s("No games for your leagues on this day")).card()
        } else {
            // Only leagues the app knows, so a header never shows a raw league key.
            ForEach(knownResults, id: \.0) { pair in
                let def = LeagueCatalog.league(pair.0)
                VStack(alignment: .leading, spacing: 0) {
                    HStack(spacing: 10) {
                        TeamLogo(url: def?.logoURL, size: 24)
                        Text(def?.name(L.language) ?? pair.0).font(.rounded(17, .heavy))
                        Spacer()
                        Text(L.f("%d games", pair.1.count)).font(.rounded(13, .semibold)).foregroundStyle(Theme.secondary)
                    }
                    .padding(.bottom, 6)
                    ForEach(pair.1) { g in
                        NavigationLink(value: g) { GameRow(game: g) }.buttonStyle(PressableRowStyle())
                        if g.id != pair.1.last?.id { Rectangle().fill(Theme.hairline).frame(height: 1) }
                    }
                }
                .card(padding: 14, tint: Color(hex: def?.colorHex ?? "333333"))
            }
        }
    }

    private func shift(_ n: Int) { Haptics.select(); month = cal.date(byAdding: .month, value: n, to: month) ?? month }

    private func days() -> [Date?] {
        guard let range = cal.range(of: .day, in: .month, for: month) else { return [] }
        let weekday = cal.component(.weekday, from: month)
        let lead = (weekday - cal.firstWeekday + 7) % 7
        var out: [Date?] = Array(repeating: nil, count: lead)
        for d in range { out.append(cal.date(byAdding: .day, value: d - 1, to: month)) }
        return out
    }

    private func load() async {
        loading = true
        let r = await store.gamesOn(picked, leagues: leagues)
        results = r
        loading = false
    }
}
