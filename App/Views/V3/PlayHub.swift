import SwiftUI

// MARK: - Play hub (build 10)
//
// One entry point for the four games. De-duplicated: Predict used to be embedded here AND be its own screen;
// now Play is only the hub and each game is its own main screen (menu quick buttons go straight to them).

struct PlayHubView: View {
    @Environment(Router.self) private var router
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                MainTitle(title: L.s("Play"), glyph: "play", tint: DS.sky, subtitle: L.s("Just for fun · no money"), tip: .play)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    tile("predict", L.s("Predict"), L.s("Exact score 3 pts · result 1"), DS.lilac) { router.go(.predict) }
                    tile("quiz", L.s("Quiz"), L.s("4 game modes"), DS.amber) { router.go(.quiz) }
                    tile("builder", L.s("My XI"), L.s("Build & share"), DS.mint) { router.go(.myXI) }
                    tile("transfer", L.s("Transfers"), L.s("Done deals"), DS.sky) { router.go(.transfers) }
                }
            }
            .padding(.horizontal, 16).padding(.bottom, DS.S.tabBarClearance)
        }
        .scrollIndicators(.hidden)
    }

    private func tile(_ glyph: String, _ title: String, _ sub: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button { Haptics.select(); action() } label: {
            VStack(alignment: .leading, spacing: 14) {
                Glyph(name: glyph, size: 28, on: true).foregroundStyle(tint)
                    .frame(width: 52, height: 52)
                    .i20Glass(Circle(), tint: tint.opacity(0.35))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 18, weight: .bold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
                    Text(sub).font(.system(size: 12.5, weight: .medium)).foregroundStyle(DS.mist).lineLimit(2).minimumScaleFactor(0.8)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .padding(16)
            .background(CardBackground(tint: tint, radius: 24))
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }
}
