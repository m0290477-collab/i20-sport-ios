import SwiftUI

// MARK: - Play section (v3 tab): Predict with friends, plus the other games (Legends Quiz, My XI, Transfers).

struct PlayHubView: View {
    var body: some View {
        PredictView(embedded: true)
    }
}

/// "Play" title and the games row at the top of the Play tab.
struct PlayGamesRow: View {
    @Environment(Router.self) private var router
    @Binding var showQuiz: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            SectionTitle(overline: L.s("Just for fun · no money"), title: (L.isArabic ? "العب" : "Play"))
            HStack(spacing: 10) {
                tile("quiz", L.s("Legends Quiz"), L.s("4 game modes"), DS.champagne) { showQuiz = true }
                tile("builder", L.s("My XI"), L.s("Build & share"), DS.mint) { router.tool = .builder }
                tile("transfer", L.s("Transfers"), L.s("Done deals"), DS.sky) { router.tool = .transfers }
            }
        }
    }

    private func tile(_ glyph: String, _ title: String, _ sub: String, _ tint: Color, action: @escaping () -> Void) -> some View {
        Button { Haptics.select(); action() } label: {
            VStack(alignment: .leading, spacing: 10) {
                Glyph(name: glyph, size: 26).foregroundStyle(tint)
                    .frame(width: 44, height: 44)
                    .background(Circle().fill(tint.opacity(0.14)))
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.75)
                    Text(sub).font(.system(size: 12, weight: .medium)).foregroundStyle(DS.slate).lineLimit(1).minimumScaleFactor(0.75)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
            .background(CardBackground(tint: tint, radius: 20))
        }
        .buttonStyle(PressableRowStyle())
    }
}
