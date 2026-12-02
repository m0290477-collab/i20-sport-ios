import SwiftUI

// MARK: - v3 shell: four sections in a floating glass tab bar

enum AppSection: String, CaseIterable, Identifiable, Hashable {
    case scores, awards, play
    var id: String { rawValue }
    var title: String {
        switch self {
        case .scores: L.s("Home")      // build 9: the Scores section is called Home
        case .awards: L.s("Awards")
        case .play: L.pick(en: "Play", ar: "العب", tr: "Oyna", fr: "Jouer", es: "Jugar")
        }
    }
    var glyph: String { self == .scores ? "home" : self == .awards ? "trophy" : rawValue }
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
