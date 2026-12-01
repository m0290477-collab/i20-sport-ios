import SwiftUI

// MARK: - Build 24 (owner IMG_9045): day sections inside a multi-day list (Upcoming / Yesterday), every league.
// Build 25 (owner IMG_9065): the day header was tiny grey text and every day looked the same. Each day is now its own
// section: a large two-line banner in the day's own colour, the whole section tinted with a coloured leading strip,
// and the rows show the time only (no repeated date).

enum DayGroups {
    /// Local-day index per game (0 = first day in the list, 1 = the next day that has games …).
    static func indices(_ games: [Game]) -> [Int] {
        let cal = Calendar.current
        var out: [Int] = []; var last: Date?; var n = -1
        for g in games {
            let d = cal.startOfDay(for: g.date)
            if d != last { n += 1; last = d }
            out.append(n)
        }
        return out
    }

    /// Days from today (local), e.g. 1 = tomorrow, -1 = yesterday.
    static func offset(_ date: Date) -> Int {
        let cal = Calendar.current
        return cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 0
    }

    /// Strong, rotating day colours, all bright enough for dark text on them and for a visible tint on the dark cards:
    /// teal, amber, violet, coral, blue, lime, rose.
    static let palette: [Color] = [
        Color(hex: "2DD4BF"),   // teal
        Color(hex: "FBBF24"),   // amber
        Color(hex: "A78BFA"),   // violet
        Color(hex: "FF8A65"),   // coral
        Color(hex: "60A5FA"),   // blue
        Color(hex: "A3E635"),   // lime
        Color(hex: "F472B6"),   // rose
    ]

    /// The same calendar day gets the same colour in every league card (tomorrow is always teal, the day after amber …).
    static func color(_ date: Date) -> Color {
        let o = abs(offset(date))
        let i = ((max(o, 1) - 1) % palette.count + palette.count) % palette.count
        return palette[i]
    }

    /// Big line: "Tomorrow" / "Day after tomorrow" / "Yesterday" / "Today", otherwise the weekday ("Thursday").
    static func name(_ date: Date) -> String {
        switch offset(date) {
        case 0: return L.s("Today")
        case 1: return L.s("Tomorrow")
        case 2: return L.s("Day after tomorrow")
        case -1: return L.s("Yesterday")
        default:
            let f = DateFormatter(); f.locale = L.language.locale; f.setLocalizedDateFormatFromTemplate("EEEE")
            return f.string(from: date)
        }
    }

    /// Second line: the full date ("Tuesday, December 1"; for a weekday title "December 3").
    static func date(_ date: Date) -> String {
        let named = (-1...2).contains(offset(date))
        let f = DateFormatter(); f.locale = L.language.locale
        f.setLocalizedDateFormatFromTemplate(named ? "EEEE d MMMM" : "d MMMM")
        return f.string(from: date)
    }

    /// One line (accessibility / older callers): "Tomorrow · Tuesday, December 1".
    static func title(_ d: Date) -> String { name(d) + " · " + date(d) }
}

/// The day banner that opens a day section.
struct DayGroupHeader: View {
    let date: Date
    let first: Bool
    var body: some View {
        let c = DayGroups.color(date)
        VStack(alignment: .leading, spacing: 1) {
            Text(DayGroups.name(date))
                .font(.system(size: 21, weight: .heavy, design: .rounded))
                .lineLimit(1).minimumScaleFactor(0.75)
            Text(DayGroups.date(date))
                .font(.system(size: 15, weight: .bold, design: .rounded))
                .opacity(0.78)
                .lineLimit(1).minimumScaleFactor(0.8)
        }
        .foregroundStyle(DS.night)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 15).padding(.vertical, 9.5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(LinearGradient(colors: [c, c.opacity(0.82)], startPoint: .leading, endPoint: .trailing))
        )
        .padding(.horizontal, 10.5).padding(.top, first ? 6 : 14).padding(.bottom, 6)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(DayGroups.title(date))
        .accessibilityAddTraits(.isHeader)
    }
}

/// The whole day section carries its colour: a visible tint and a solid strip on the leading edge.
struct DaySectionTint: ViewModifier {
    let date: Date?
    func body(content: Content) -> some View {
        if let date {
            let c = DayGroups.color(date)
            content
                .background(c.opacity(0.16))
                .overlay(alignment: .leading) { Rectangle().fill(c).frame(width: 5) }
        } else {
            content
        }
    }
}
