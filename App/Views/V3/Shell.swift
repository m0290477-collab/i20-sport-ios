import SwiftUI

// MARK: - v3 shell: four sections in a floating glass tab bar

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case scores, awards
    var id: String { rawValue }
    var title: String {
        switch self {
        case .scores: L.s("Home")      // build 9: the Scores section is called Home
        case .awards: L.s("Awards")
        }
    }
    var glyph: String { self == .scores ? "home" : "trophy" }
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
