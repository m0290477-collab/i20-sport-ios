import SwiftUI

// MARK: - Build 11: calendar drawer (owner, IMG_8906)
//
// Calendar left the menu: the header's round glass calendar button (beside search) opens this inline drawer. It
// is our own month grid; tapping a day closes the drawer and Home shows that day's games (`Router.jumpHome`).
// No separate Calendar screen.

struct CalendarDrawer: View {
    @Environment(Router.self) private var router
    @Environment(DataStore.self) private var store
    @Environment(\.i20DrawerClose) private var close
    @State private var month: Date = Calendar.current.date(from: Calendar.current.dateComponents([.year, .month], from: Date())) ?? Date()
    @State private var picked: Date = Calendar.current.startOfDay(for: Date())

    private var cal: Calendar { var c = Calendar.current; c.locale = L.language.locale; return c }

    var body: some View {
        VStack(spacing: 5.5) {
            DrawerTitle(title: L.s("Jump to a date"))
            monthCard
        }
        .padding(.bottom, 10.5)
        .onAppear {
            // b34 (owner: date picks froze): the days around the one on show are read ahead while the drawer is open.
            DayCache.shared.prefetch(around: router.homeDate ?? Date(), leagues: Array(Set(store.prefs.homeLeagues + store.myTeamLeagues)), store: store)
            // Open on the day Home shows. Build 19 (owner recording): without animation — this ran inside the drawer's
            // slide-in transaction, so the day grid re-laid out on its own and floated over Home before the panel.
            guard let d = router.homeDate else { return }
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) {
                picked = d
                month = cal.date(from: cal.dateComponents([.year, .month], from: d)) ?? d
            }
        }
    }

    private func pick(_ d: Date) {
        Haptics.select()
        picked = d
        close()
        router.jumpHome(to: d)
    }

    private var monthCard: some View {
        VStack(spacing: 10.5) {
            HStack {
                CircleIconButton(systemImage: "chevron.backward", size: 32.5) { shift(-1) }
                Spacer()
                Text(month.formatted(.dateTime.month(.wide).year().locale(L.language.locale))).font(.rounded(19, .heavy))
                Spacer()
                CircleIconButton(systemImage: "chevron.forward", size: 32.5) { shift(1) }
            }
            let symbols = cal.veryShortStandaloneWeekdaySymbols
            let first = cal.firstWeekday - 1
            HStack(spacing: 0) {
                ForEach(0..<7, id: \.self) { i in
                    Text(symbols[(i + first) % 7]).font(.rounded(12, .heavy)).foregroundStyle(Theme.tertiary).frame(maxWidth: .infinity)
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3.5), count: 7), spacing: 5.5) {
                ForEach(Array(days().enumerated()), id: \.offset) { _, d in
                    if let d {
                        let isPicked = cal.isDate(d, inSameDayAs: picked)
                        let isToday = cal.isDateInToday(d)
                        Button { pick(d) } label: {
                            Text("\(cal.component(.day, from: d))").font(.num(16, isPicked || isToday ? .heavy : .semibold)).monospacedDigit()
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .foregroundStyle(isPicked ? Color.black : isToday ? Theme.brand : .white)
                                .background(Circle().fill(isPicked ? Theme.brand : Color.clear).frame(width: 36, height: 36))
                                .overlay(Circle().strokeBorder(isToday && !isPicked ? Theme.brand.opacity(0.6) : .clear, lineWidth: 1.5).frame(width: 36, height: 36))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    } else {
                        Color.clear.frame(height: 36)
                    }
                }
            }
            HStack(spacing: 7.5) {
                quick(L.s("Yesterday"), -1)
                quick(L.s("Today"), 0)
                quick(L.s("Tomorrow"), 1)
                quick(L.s("Next week"), 7)
            }
        }
        .padding(.horizontal, 14.5)
    }

    private func quick(_ t: String, _ off: Int) -> some View {
        Button {
            pick(cal.date(byAdding: .day, value: off, to: cal.startOfDay(for: Date())) ?? Date())
        } label: {
            Text(t).font(.rounded(13, .bold)).lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity).frame(height: 30.5)
                .background(Capsule().fill(Color.white.opacity(0.08)))
        }
        .buttonStyle(.plain)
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

}

/// Home while a calendar day is picked: that day's games for the Home leagues, grouped by league, and a control
/// back to Today. Lives inside Home's one glass card (same rows as the scoreboard).
struct HomeDayBar: View {
    @Environment(Router.self) private var router
    let date: Date
    var tint: Color = DS.emerald
    var body: some View {
        HStack(spacing: 9) {
            Button { DrawerCenter.shared.present(height: 0.66) { CalendarDrawer() } } label: {
                HStack(spacing: 7.5) {
                    Glyph(name: "calendar", size: 16.5).foregroundStyle(DS.mint)
                    Text(date.formatted(.dateTime.weekday(.wide).day().month(.wide).locale(L.language.locale)))
                        .font(.system(size: TypeScale.snap(14.5), weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                    Glyph(name: "down", size: 10.5).foregroundStyle(DS.mist)
                }
                .padding(.horizontal, 12.5).frame(height: 36)
                .contentShape(Capsule())
                .i20Glass(Capsule(), tint: tint.opacity(0.35), interactive: true)
            }
            .buttonStyle(.plain)
            Spacer(minLength: 6)
            Button { Haptics.select(); withAnimation(DS.Motion.move) { router.homeDate = nil } } label: {
                Text(L.s("Today")).font(.system(size: TypeScale.snap(13.5), weight: .semibold)).foregroundStyle(DS.night)
                    .padding(.horizontal, 14.5).frame(height: 36)
                    .background(Capsule().fill(DS.pearl))
            }
            .buttonStyle(.plain)
        }
    }
}
