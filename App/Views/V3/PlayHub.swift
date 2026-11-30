import SwiftUI

// MARK: - Play hub (build 12)
//
// Owner (build 12): Predict, Quiz and My XI live INSIDE Play. One glass switch under the title swaps the game in
// place (no new pages, no sheets). The menu row keeps four circles: Moments · Legends · Play · Transfers.
// Only the selection pill animates; the pane swaps instantly (no content cross-fade).

struct PlayHubView: View {
    @Environment(Router.self) private var router

    var body: some View {
        @Bindable var r = router
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 9) {
                MainTitle(title: L.s("Play"), glyph: "play", tint: DS.sky, subtitle: L.s("Just for fun · no money"))
                GlassSegmented(items: MainSection.playGames, selection: $r.playGame, tint: Color(hex: router.playGame.tintHex)) { $0.title }
            }
            .padding(.horizontal, 14.5).padding(.bottom, 5.5)
            Group {
                switch router.playGame {
                case .quiz: LegendsQuizView()
                case .myXI: LineupBuilderView()
                default: PredictView()
                }
            }
            .environment(\.i20PlayPane, true)
            .id(router.playGame)
            .transaction { $0.animation = nil }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct PlayPaneKey: EnvironmentKey { static let defaultValue = false }
extension EnvironmentValues {
    /// Build 12: the view is a pane inside Play, under Play's own title and switch: it drops its own big title.
    var i20PlayPane: Bool {
        get { self[PlayPaneKey.self] }
        set { self[PlayPaneKey.self] = newValue }
    }
}
