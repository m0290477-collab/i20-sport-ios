import SwiftUI

// Referee, venue and coach pages (pushed inside the game page's navigation stack).
// Only fields the free data actually has are shown; a missing photo becomes our own monogram badge.

enum InfoRef: Hashable {
    case referee(MCReferee, league: String)
    case venue(MCInfo, MCWeather?, home: String?)
    case coach(MCCoach, team: String, teamLogo: URL?, colorHex: String?)
}

struct InfoPage: View {
    let ref: InfoRef
    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                switch ref {
                case .referee(let r, let league): RefereePage(ref: r, league: league)
                case .venue(let v, let w, let home): VenuePage(info: v, weather: w, home: home)
                case .coach(let c, let team, let logo, let hex): CoachPage(coach: c, team: team, logo: logo, color: Color(hex: hex ?? "00D084"))
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 60)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(Theme.base.ignoresSafeArea())
        .pageChrome()
    }
}

/// Our monogram badge (used where the data has no photo).
struct Monogram: View {
    let name: String
    var size: CGFloat = 96
    var tint: Color = Theme.brand
    var symbol: String? = nil
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [tint.opacity(0.55), tint.opacity(0.15)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Circle().strokeBorder(tint.opacity(0.7), lineWidth: 2)
            if let symbol {
                Image(systemName: symbol).font(.system(size: size * 0.38, weight: .bold)).foregroundStyle(.white)
            } else {
                Text(name.split(separator: " ").prefix(2).compactMap(\.first).map(String.init).joined())
                    .font(.rounded(size * 0.36, .heavy)).foregroundStyle(.white)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct HeroBlock<Art: View>: View {
    let title: String
    let subtitle: String
    let tint: Color
    @ViewBuilder var art: () -> Art
    var body: some View {
        VStack(spacing: 12) {
            art()
            Text(title).font(.rounded(28, .heavy)).multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.7)
            if !subtitle.isEmpty {
                Text(subtitle).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary).multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22)
        .background(CardBackground(tint: tint, radius: 30))
    }
}

struct Fact { let title: String; let value: String; var sub: String? = nil }

struct FactGrid: View {
    let facts: [Fact]
    var body: some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                VStack(alignment: .leading, spacing: 3) {
                    Text(f.title).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(f.value).font(.rounded(20, .heavy)).monospacedDigit().lineLimit(2).minimumScaleFactor(0.6)
                    if let s = f.sub, !s.isEmpty { Text(s).font(.rounded(12, .medium)).foregroundStyle(Theme.secondary).lineLimit(2) }
                }
                .frame(maxWidth: .infinity, minHeight: 78, alignment: .topLeading)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(0.06)))
            }
        }
    }
}

struct RefereePage: View {
    let ref: MCReferee
    let league: String
    var body: some View {
        HeroBlock(title: ref.name, subtitle: [ref.country.map { L.s($0) }, L.s("Referee")].compactMap { $0 }.joined(separator: " · "), tint: Theme.gold) {
            Monogram(name: ref.name, tint: Theme.gold)
        }
        RefereeCard(ref: ref)
        let facts = refFacts
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                V2CardHeader(symbol: "chart.bar.doc.horizontal", tint: Theme.gold, title: L.s("Numbers"))
                FactGrid(facts: facts)
                Text(strictness).font(.rounded(15, .semibold)).foregroundStyle(Theme.secondary)
            }
            .card()
        }
    }
    private var refFacts: [Fact] {
        var f: [Fact] = []
        if let m = ref.matches { f.append(Fact(title: L.s("Matches"), value: "\(m)", sub: L.s("this league, recent"))) }
        if let y = ref.yellows { f.append(Fact(title: L.s("Yellows / match"), value: String(format: "%.2f", y), sub: ref.yellowsAvg.map { L.f("League avg %@", String(format: "%.2f", $0)) })) }
        if let x = ref.fouls { f.append(Fact(title: L.s("Fouls / match"), value: String(format: "%.1f", x), sub: ref.foulsAvg.map { L.f("League avg %@", String(format: "%.1f", $0)) })) }
        if let r = ref.reds { f.append(Fact(title: L.s("Red cards"), value: "\(r)")) }
        if let p = ref.penalties { f.append(Fact(title: L.s("Penalties given"), value: "\(p)")) }
        return f
    }
    private var strictness: String {
        guard let y = ref.yellows, let a = ref.yellowsAvg, a > 0 else { return L.s("Card numbers are per match in this league.") }
        let d = y / a
        if d > 1.15 { return L.s("Shows more cards than the league average.") }
        if d < 0.85 { return L.s("Lets the game flow: fewer cards than average.") }
        return L.s("Right on the league average for cards.")
    }
}

struct VenuePage: View {
    let info: MCInfo
    let weather: MCWeather?
    let home: String?
    var body: some View {
        HeroBlock(title: info.venue ?? L.s("Venue"), subtitle: [info.city, info.country.map { L.s($0) }].compactMap { $0 }.joined(separator: ", "), tint: Theme.brand) {
            StadiumArt().frame(height: 120).padding(.horizontal, 30)
        }
        let facts = venueFacts
        if !facts.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                V2CardHeader(symbol: "building.columns.fill", tint: Theme.brand, title: L.s("Stadium"))
                FactGrid(facts: facts)
            }
            .card()
        }
    }
}

extension VenuePage {
    var venueFacts: [Fact] {
        var f: [Fact] = []
        if let c = info.capacity { f.append(Fact(title: L.s("Capacity"), value: c.formatted())) }
        if let a = info.attendance { f.append(Fact(title: L.s("Attendance"), value: a.formatted(), sub: info.capacity.map { L.f("%d%% full", Int(Double(a) / Double(max($0, 1)) * 100)) })) }
        if let s = info.surface { f.append(Fact(title: L.s("Surface"), value: L.s(s.capitalized))) }
        if let h = home { f.append(Fact(title: L.s("Home of"), value: h)) }
        if let w = weather {
            f.append(Fact(title: L.s("Weather"), value: "\(Int(w.temp.rounded()))°C", sub: [w.desc.map { L.s($0) }, w.humidity.map { L.f("Humidity %d%%", $0) }].compactMap { $0 }.joined(separator: " · ")))
            if let wind = w.wind { f.append(Fact(title: L.s("Wind"), value: String(format: "%.0f m/s", wind))) }
        }
        return f
    }
}

/// Our own stadium drawing (no photo in the free data).
struct StadiumArt: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let bowl = Path(ellipseIn: CGRect(x: 0, y: h * 0.18, width: w, height: h * 0.78))
            ctx.fill(bowl, with: .linearGradient(Gradient(colors: [Color.white.opacity(0.22), Color.white.opacity(0.06)]), startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
            for i in 0..<5 {
                let inset = CGFloat(i) * w * 0.035
                let r = CGRect(x: inset, y: h * 0.18 + inset * 0.55, width: w - inset * 2, height: h * 0.78 - inset * 1.1)
                ctx.stroke(Path(ellipseIn: r), with: .color(.white.opacity(0.12)), lineWidth: 1)
            }
            let pitch = CGRect(x: w * 0.27, y: h * 0.42, width: w * 0.46, height: h * 0.3)
            ctx.fill(Path(roundedRect: pitch, cornerRadius: 6), with: .linearGradient(Gradient(colors: [Theme.brand.opacity(0.9), Theme.brand.opacity(0.55)]), startPoint: CGPoint(x: 0, y: pitch.minY), endPoint: CGPoint(x: 0, y: pitch.maxY)))
            ctx.stroke(Path(roundedRect: pitch, cornerRadius: 6), with: .color(.white.opacity(0.7)), lineWidth: 1)
            var mid = Path(); mid.move(to: CGPoint(x: pitch.midX, y: pitch.minY)); mid.addLine(to: CGPoint(x: pitch.midX, y: pitch.maxY))
            ctx.stroke(mid, with: .color(.white.opacity(0.7)), lineWidth: 1)
            ctx.stroke(Path(ellipseIn: CGRect(x: pitch.midX - pitch.height * 0.18, y: pitch.midY - pitch.height * 0.18, width: pitch.height * 0.36, height: pitch.height * 0.36)), with: .color(.white.opacity(0.7)), lineWidth: 1)
            for x in [w * 0.12, w * 0.88] {
                var m = Path(); m.move(to: CGPoint(x: x, y: h * 0.32)); m.addLine(to: CGPoint(x: x, y: 0))
                ctx.stroke(m, with: .color(.white.opacity(0.35)), lineWidth: 2)
                ctx.fill(Path(ellipseIn: CGRect(x: x - 5, y: -2, width: 10, height: 6)), with: .color(Theme.gold.opacity(0.9)))
            }
        }
        .accessibilityHidden(true)
    }
}

struct CoachPage: View {
    let coach: MCCoach
    let team: String
    let logo: URL?
    let color: Color
    var body: some View {
        HeroBlock(title: coach.name, subtitle: [L.s("Head coach"), team].joined(separator: " · "), tint: color) {
            ZStack(alignment: .bottomTrailing) {
                CachedImage(urls: coach.id.flatMap { URL(string: "https://images.fotmob.com/image_resources/playerimages/\($0).png") }.map { [$0] } ?? [],
                            contentMode: .fill, fillAlignment: .top) { Monogram(name: coach.name, size: 110, tint: color) }
                    .frame(width: 110, height: 110)
                    .background(Circle().fill(color.opacity(0.25)))
                    .clipShape(Circle())
                    .overlay(Circle().strokeBorder(color, lineWidth: 2.5))
                if let logo { TeamLogo(url: logo, size: 34).padding(4).background(Circle().fill(Color(white: 0.12))) }
            }
        }
        let facts = coachFacts
        VStack(alignment: .leading, spacing: 12) {
            V2CardHeader(symbol: "person.text.rectangle.fill", tint: color, title: L.s("Profile"))
            FactGrid(facts: facts)
        }
        .card()
    }
}

extension CoachPage {
    var coachFacts: [Fact] {
        var f: [Fact] = []
        if let a = coach.age { f.append(Fact(title: L.s("Age"), value: "\(a)")) }
        if let c = coach.country { f.append(Fact(title: L.s("Nationality"), value: L.s(c))) }
        f.append(Fact(title: L.s("Team"), value: team))
        return f
    }
}

/// Tappable row used on the game page for referee / venue / coach.
struct InfoLinkRow: View {
    let ref: InfoRef
    let symbol: String
    let title: String
    let value: String
    var tint: Color = Theme.secondary
    var body: some View {
        NavigationLink(value: ref) {
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 10, style: .continuous).fill(tint.opacity(0.18)).frame(width: 36, height: 36)
                    .overlay(Image(systemName: symbol).font(.system(size: 15, weight: .bold)).foregroundStyle(tint))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.rounded(12, .semibold)).foregroundStyle(Theme.tertiary)
                    Text(value).font(.rounded(16, .bold)).lineLimit(1).minimumScaleFactor(0.75)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.system(size: 13, weight: .heavy)).foregroundStyle(Theme.tertiary)
            }
            .frame(minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }
}
