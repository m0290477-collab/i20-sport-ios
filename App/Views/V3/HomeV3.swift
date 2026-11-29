import SwiftUI

// MARK: - Home v3: greeting, day strip, live-now carousel, league cards

/// "SATURDAY 28 NOVEMBER" / "Good afternoon" / "2 games live now · 3 more today".
struct HomeGreeting: View {
    let live: Int
    let later: Int
    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        switch h {
        case 5..<12: return L.s("Good morning")
        case 12..<18: return L.s("Good afternoon")
        default: return L.s("Good evening")
        }
    }
    private var dateLine: String {
        let f = DateFormatter()
        f.locale = L.language.locale
        f.setLocalizedDateFormatFromTemplate("EEEEdMMMM")
        return f.string(from: Date())
    }
    private var summary: String? {
        var parts: [String] = []
        if live > 0 { parts.append(live == 1 ? L.s("1 game live now") : L.f("%d games live now", live)) }
        if later > 0 {
            if live > 0 { parts.append(later == 1 ? L.s("1 more today") : L.f("%d more today", later)) }
            else { parts.append(later == 1 ? L.s("1 game later today") : L.f("%d games later today", later)) }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(dateLine).overlineStyle()
            Text(greeting).font(.system(size: 30, weight: .bold)).foregroundStyle(DS.pearl)
            if let summary {
                HStack(spacing: 6) {
                    if live > 0 { LiveDot(size: 7, breathing: true) }
                    Text(summary).font(.system(size: 15.5, weight: .medium)).foregroundStyle(DS.mist)
                }
                .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 6)
        .padding(.top, 4)
    }
}

/// Yesterday · Today · Upcoming as three soft date tiles (day name over the date), plus the calendar jump.
struct DayStrip: View {
    @Binding var day: DayTab
    private func label(_ d: DayTab) -> (String, String) {
        let cal = Calendar.current
        let f = DateFormatter(); f.locale = L.language.locale
        switch d {
        case .yesterday:
            let y = cal.date(byAdding: .day, value: -1, to: Date()) ?? Date()
            f.setLocalizedDateFormatFromTemplate("EEE")
            return (f.string(from: y), "\(cal.component(.day, from: y))")
        case .today:
            return (L.s("Today"), "\(cal.component(.day, from: Date()))")
        case .upcoming:
            let a = cal.date(byAdding: .day, value: 1, to: Date()) ?? Date()
            let b = cal.date(byAdding: .day, value: 7, to: Date()) ?? Date()
            return (L.s("Upcoming"), "\(cal.component(.day, from: a))–\(cal.component(.day, from: b))")
        }
    }
    var body: some View {
        HStack(spacing: 8) {
            ForEach(DayTab.allCases) { d in
                let on = d == day
                let t = label(d)
                Button {
                    guard d != day else { return }
                    withAnimation(DS.Motion.move) { day = d }
                    Haptics.select()
                } label: {
                    VStack(spacing: 2) {
                        Text(t.0).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(on ? DS.night.opacity(0.7) : DS.slate)
                            .lineLimit(1).minimumScaleFactor(0.7)
                        Text(t.1).font(.num(19, .bold)).foregroundStyle(on ? DS.night : DS.pearl).monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity).frame(height: 58)
                    .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? AnyShapeStyle(DS.pearl) : AnyShapeStyle(Color.white.opacity(0.05))))
                    .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? Color.clear : DS.hairline))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(d.title)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
            CalendarJumpButton()
        }
    }
}

/// "Live now ● 2" header (the badge filters the list to live games) + a sideways carousel of live cards.
struct LiveNowSection: View {
    let games: [Game]
    @Binding var liveOnly: Bool
    var open: (Game) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Text(L.s("Live now")).font(.system(size: 20, weight: .semibold)).foregroundStyle(DS.pearl)
                Button {
                    withAnimation(DS.Motion.move) { liveOnly.toggle() }
                    Haptics.select()
                } label: {
                    HStack(spacing: 5) {
                        LiveDot(size: 6, breathing: !liveOnly)
                        Text("\(games.count)").font(.num(14, .bold)).monospacedDigit()
                            .contentTransition(.numericText())
                        if liveOnly { Glyph(name: "close", size: 12) }
                    }
                    .foregroundStyle(liveOnly ? DS.night : DS.coralText)
                    .padding(.horizontal, 10).frame(height: 28)
                    .background(Capsule().fill(liveOnly ? DS.coral : DS.coral.opacity(0.16)))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(liveOnly ? L.s("Show all games") : L.f("Show only live games, %d live", games.count))
                Spacer()
            }
            .padding(.horizontal, 6)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 12) {
                    ForEach(games) { g in
                        Button { Haptics.select(); open(g) } label: { LiveCard(game: g) }
                            .buttonStyle(PressableRowStyle())
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.viewAligned)
            .contentMargins(.horizontal, 6, for: .scrollContent)
        }
    }
}

/// One live game: both team colours as quiet halos, coral minute pill, crests, big rounded score, progress.
struct LiveCard: View {
    @Environment(DataStore.self) private var store
    let game: Game
    private var lc: Color { Color(hex: TeamColor.usable(game.leftSide?.colorHex, game.leftSide?.altColorHex)) }
    private var rc: Color { Color(hex: TeamColor.usable(game.rightSide?.colorHex, game.rightSide?.altColorHex)) }
    private var progress: Double? {
        switch game.sport {
        case .soccer:
            guard let s = game.clockSeconds, s > 0 else { return nil }
            return min(1, s / ((game.period ?? 1) > 2 ? 7200 : 5400))
        case .basketball, .football: return game.period.map { min(1, Double($0) / 4) }
        case .hockey: return game.period.map { min(1, Double($0) / 3) }
        case .baseball: return game.period.map { min(1, Double($0) / 9) }
        default: return nil
        }
    }
    var body: some View {
        let hidden = store.scoreHidden(game)
        VStack(spacing: 12) {
            HStack {
                Text(LeagueCatalog.league(game.leagueKey)?.name(L.language) ?? "")
                    .font(.system(size: 12.5, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
                Spacer(minLength: 6)
                LiveCapsule(text: GameText.status(game), size: 13, breathing: true)
            }
            HStack(spacing: 0) {
                side(game.leftSide)
                HStack(spacing: 8) {
                    Text(hidden ? "–" : (game.leftSide?.score ?? "0"))
                    Text("–").foregroundStyle(DS.slate).font(.num(26, .medium))
                    Text(hidden ? "–" : (game.rightSide?.score ?? "0"))
                }
                .font(.num(40, .bold)).monospacedDigit().foregroundStyle(DS.pearl)
                .lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText())
                .frame(minWidth: 104)
                side(game.rightSide)
            }
            .environment(\.layoutDirection, .leftToRight)
            if let p = progress {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.08))
                        Capsule().fill(LinearGradient(colors: [DS.coral.opacity(0.15), DS.coral], startPoint: .leading, endPoint: .trailing))
                            .frame(width: max(4, geo.size.width * p))
                    }
                }
                .frame(height: 3)
                .environment(\.layoutDirection, .leftToRight)
                .accessibilityHidden(true)
            }
        }
        .padding(16)
        .frame(width: 300)
        .background {
            let shape = RoundedRectangle(cornerRadius: DS.R.card, style: .continuous)
            ZStack {
                shape.fill(DS.s1)
                shape.fill(RadialGradient(colors: [lc.opacity(0.30), .clear], center: .init(x: 0, y: 0), startRadius: 0, endRadius: 220))
                shape.fill(RadialGradient(colors: [rc.opacity(0.30), .clear], center: .init(x: 1, y: 0), startRadius: 0, endRadius: 220))
            }
            .overlay(shape.strokeBorder(DS.hairline))
        }
    }
    private func side(_ c: Competitor?) -> some View {
        VStack(spacing: 6) {
            TeamLogo(url: c?.logoURL, size: 40, fallbackText: c?.abbreviation ?? "")
            Text(c?.abbreviation ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(DS.mist).lineLimit(1)
        }
        .frame(maxWidth: .infinity)
    }
}

/// League card: header row (logo, name, round, live count, chevron) and the games under it.
struct V3LeagueCard<Content: View>: View {
    let title: String
    var logo: URL? = nil
    var glyph: String? = nil
    var glyphTint: Color = DS.champagne
    var subtitle: String? = nil
    var live: Int = 0
    var action: () -> Void
    @ViewBuilder var content: Content
    var body: some View {
        VStack(spacing: 0) {
            Button(action: { Haptics.select(); action() }) {
                HStack(spacing: 10) {
                    if let glyph {
                        Glyph(name: glyph, size: 20).foregroundStyle(glyphTint)
                            .frame(width: 32, height: 32).background(Circle().fill(glyphTint.opacity(0.14)))
                    } else {
                        TeamLogo(url: logo, size: 26).frame(width: 32, height: 32)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        Text(title).font(.system(size: 17, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                        if let subtitle, !subtitle.isEmpty {
                            Text(subtitle).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.slate).lineLimit(1)
                        }
                    }
                    Spacer(minLength: 6)
                    if live > 0 {
                        HStack(spacing: 4) {
                            LiveDot(size: 6)
                            Text(L.f("%d live", live)).font(.num(12.5, .semibold)).foregroundStyle(DS.coralText)
                        }
                    }
                    Glyph(name: "chev", size: 16).foregroundStyle(DS.slate)
                }
                .padding(.horizontal, DS.S.cardPad).padding(.top, 14).padding(.bottom, 8)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            VStack(spacing: 0) { content }
                .padding(.horizontal, 12).padding(.bottom, 4)
        }
        .background(CardBackground(radius: DS.R.card))
    }
}

/// League / My Teams page title: logo + big name + live count.
struct BoardTitle: View {
    let title: String
    var logo: URL? = nil
    var glyph: String? = nil
    var live: Int = 0
    var body: some View {
        HStack(spacing: 12) {
            if let glyph {
                Glyph(name: glyph, size: 26).foregroundStyle(DS.champagne)
                    .frame(width: 44, height: 44).background(Circle().fill(DS.champagne.opacity(0.14)))
            } else {
                TeamLogo(url: logo, size: 36).frame(width: 44, height: 44).background(Circle().fill(Color.white.opacity(0.06)))
            }
            Text(title).font(.system(size: 28, weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.7)
            Spacer(minLength: 6)
            if live > 0 { LiveCapsule(text: L.f("%d live", live), size: 13) }
        }
        .padding(.horizontal, 6).padding(.top, 4)
    }
}
