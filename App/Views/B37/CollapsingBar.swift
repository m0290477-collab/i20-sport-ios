import SwiftUI

/// b37 (owner recording 00:31: "the bar is messed up everywhere" — the Follow row half-cut under the Dynamic Island,
/// the tab strip slipping under the status bar, a back button coming and going): ONE top-bar behaviour for the
/// pushed pages, driven only by the scroll offset — no hide / show toggles, no animations deciding state.
///
/// • `CollapsingTopBar` sits in the scroll view's top safe-area inset (always fully below the status bar / island):
///   the back button is always there; the small crest + title and the solid backdrop fade in with the offset.
/// • A page's pinned tab strip pins directly under it (pinned section headers respect the inset), never hides.
/// • `.fadesBeforeTopBar(...)` fades a header row (action buttons, chips) out as it nears the bar, so nothing is
///   ever drawn under the island; computed from the row's own on-screen position (visualEffect, no state).

/// The page's scroll offset, read only by the bar (the page body never re-renders for it).
@MainActor
@Observable
final class ScrollTrack {
    var y: CGFloat = 0
    /// The bar's bottom edge on screen (global y), measured from the bar itself.
    var barBottom: CGFloat = 100
}

struct CollapsingTopBar: View {
    let track: ScrollTrack
    var icon: String = "chevron.backward"
    var title: String = ""
    var crest: URL? = nil
    var crestFallback: String = ""
    /// Offset where the compact title starts to show, and over how many points it fades in.
    var start: CGFloat = 90
    var length: CGFloat = 56
    let onBack: () -> Void

    static let height: CGFloat = 50

    var body: some View {
        let p = min(1, max(0, (track.y - start) / length))
        HStack(spacing: 9) {
            CircleIconButton(systemImage: icon, size: 36) { onBack() }
                .accessibilityLabel(L.s("Back"))
            if !title.isEmpty {
                HStack(spacing: 7) {
                    if crest != nil || !crestFallback.isEmpty { TeamLogo(url: crest, size: 24, fallbackText: crestFallback) }
                    Text(title).font(.rounded(16, .heavy)).foregroundStyle(DS.pearl).lineLimit(1).minimumScaleFactor(0.8)
                }
                .opacity(p)
                .offset(y: (1 - p) * 6)
                .accessibilityHidden(p < 0.5)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12.5)
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background {
            // b42 (owner IMG_9194: "Coby White 37 pts", "Last month", "Share" ghosted under the title bar): the bar's
            // backdrop turns solid within the first 24 pt of scrolling (blurred material under a fully opaque night
            // fill), so nothing scrolling beneath ever shows through it.
            let solid = min(1, max(0, track.y / 24))
            ZStack {
                Rectangle().fill(.ultraThinMaterial).opacity(solid)
                DS.night.opacity(solid)
            }
            .overlay(alignment: .bottom) { Rectangle().fill(Color.white.opacity(0.08 * p)).frame(height: 0.5) }
            .ignoresSafeArea(edges: .top)
            .allowsHitTesting(false)
        }
        .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY.rounded() } action: { track.barBottom = $0 }
    }
}

extension View {
    /// Fades this row out over `distance` points as its top edge reaches the top bar's bottom edge.
    func fadesBeforeTopBar(_ track: ScrollTrack, distance: CGFloat = 30) -> some View {
        modifier(FadeBeforeTopBar(track: track, distance: distance))
    }

    /// Feeds the page's scroll offset to the bar (one value, no page re-render).
    func tracksScroll(_ track: ScrollTrack) -> some View {
        onScrollGeometryChange(for: CGFloat.self) { ($0.contentOffset.y + $0.contentInsets.top).rounded() } action: { _, y in track.y = y }
    }
}

private struct FadeBeforeTopBar: ViewModifier {
    let track: ScrollTrack
    let distance: CGFloat
    func body(content: Content) -> some View {
        let bar = track.barBottom
        content.visualEffect { c, g in
            let top = g.frame(in: .global).minY
            return c.opacity(Double(min(1, max(0, (top - bar) / distance))))
        }
    }
}
