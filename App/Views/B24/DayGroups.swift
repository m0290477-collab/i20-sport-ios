import SwiftUI

// MARK: - Build 24 (owner IMG_9045): day sections inside a multi-day list (Upcoming / Yesterday), every league.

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

    /// "Tomorrow · Tue, Dec 1", "Day after tomorrow · Wed, Dec 2", "Thu, Dec 3" in the app language.
    static func title(_ date: Date) -> String {
        let cal = Calendar.current
        let f = DateFormatter(); f.locale = L.language.locale; f.setLocalizedDateFormatFromTemplate("EEE d MMM")
        let d = f.string(from: date)
        let diff = cal.dateComponents([.day], from: cal.startOfDay(for: Date()), to: cal.startOfDay(for: date)).day ?? 99
        let rel: String? = switch diff {
        case 0: L.s("Today"); case 1: L.s("Tomorrow"); case 2: L.s("Day after tomorrow"); case -1: L.s("Yesterday")
        default: nil
        }
        return rel.map { $0 + " · " + d } ?? d
    }
}

struct DayGroupHeader: View {
    let date: Date
    let odd: Bool
    let first: Bool
    var body: some View {
        HStack(spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5).fill(odd ? DS.champagne.opacity(0.7) : DS.mint.opacity(0.75)).frame(width: 3, height: 15)
            Text(DayGroups.title(date)).font(.rounded(13, .heavy)).foregroundStyle(DS.pearl.opacity(0.9))
                .lineLimit(1).minimumScaleFactor(0.8)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16.5).padding(.top, first ? 9 : 13).padding(.bottom, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(odd ? 0.035 : 0))
        .overlay(alignment: .top) { if !first { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5) } }
        .accessibilityAddTraits(.isHeader)
    }
}
