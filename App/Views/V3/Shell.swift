import SwiftUI

// MARK: - v3 shell: four sections in a floating glass tab bar

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case scores, moments, legends, play
    var id: String { rawValue }
    var title: String {
        switch self {
        case .scores: L.s("Home")      // build 9: the Scores section is called Home
        case .moments: L.s("Moments")
        case .legends: L.s("Legends")
        case .play: (L.isArabic ? "العب" : "Play")
        }
    }
    var glyph: String { self == .scores ? "home" : rawValue }
}

/// Big section title used by Moments and Play ("Moments", with an overline above).
struct SectionTitle: View {
    let overline: String?
    let title: String
    var trailing: AnyView? = nil
    var body: some View {
        HStack(alignment: .bottom) {
            VStack(alignment: .leading, spacing: 2) {
                if let overline { Text(overline).overlineStyle() }
                Text(title).font(.system(size: 32, weight: .bold)).foregroundStyle(DS.pearl)
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.top, 8)
    }
}

extension View {
    /// Pinned list section header on a solid night background, edge to edge (rows never show through).
    func solidStickyHeader() -> some View {
        self.textCase(nil)
            .padding(.horizontal, DS.S.margin)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DS.night)
            .listRowInsets(EdgeInsets())
    }
}
