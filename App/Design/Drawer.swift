import SwiftUI

// MARK: - Build 10: inline bottom drawers (owner rule: no sheets with X anywhere)
//
// A drawer slides up from the bottom of the CURRENT screen (main screen or the game card), dims what is behind,
// closes with a pull down, a tap on the dim, or the content's own "Done". It is drawn by a host overlay that the
// root view and the game card each carry, so a drawer opened from a small button (the bell) still covers the
// whole screen. Content views close it through `@Environment(\.i20DrawerClose)`.

struct DrawerClose {
    let run: () -> Void
    func callAsFunction() { run() }
}

private struct DrawerCloseKey: EnvironmentKey { static let defaultValue = DrawerClose(run: {}) }
extension EnvironmentValues {
    var i20DrawerClose: DrawerClose {
        get { self[DrawerCloseKey.self] }
        set { self[DrawerCloseKey.self] = newValue }
    }
}

@MainActor
@Observable
final class DrawerCenter {
    static let shared = DrawerCenter()
    struct Item: Identifiable {
        let id = UUID()
        let level: Int
        let height: CGFloat          // fraction of the screen height (max)
        let content: AnyView
        let onClose: (() -> Void)?
    }
    private(set) var item: Item?
    @ObservationIgnored private var hosts: [Int] = []

    var topLevel: Int { hosts.last ?? 0 }

    func register(_ level: Int) { hosts.removeAll { $0 == level }; hosts.append(level); hosts.sort() }
    func unregister(_ level: Int) { hosts.removeAll { $0 == level }; if let i = item, i.level == level { item = nil } }

    func present<V: View>(height: CGFloat = 0.62, onClose: (() -> Void)? = nil, @ViewBuilder _ content: () -> V) {
        Haptics.select()
        let v = AnyView(content())
        withAnimation(DrawerHost.motion) { item = Item(level: topLevel, height: height, content: v, onClose: onClose) }
    }

    func close() {
        guard let i = item else { return }
        withAnimation(DrawerHost.motion) { item = nil }
        i.onClose?()
    }
}

/// Draws the drawer for its level. Root view = level 0, the game card = level 1.
struct DrawerHost: ViewModifier {
    let level: Int
    static var motion: Animation? { UIAccessibility.isReduceMotionEnabled ? .easeInOut(duration: 0.15) : .spring(response: 0.34, dampingFraction: 0.88) }
    @State private var center = DrawerCenter.shared
    @State private var drag: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .overlay {
                GeometryReader { geo in
                    ZStack(alignment: .bottom) {
                        if let item = center.item, item.level == level {
                            Color.black.opacity(0.45).ignoresSafeArea()
                                .onTapGesture { center.close() }
                                .transition(.opacity)
                                .accessibilityAddTraits(.isButton)
                                .accessibilityLabel(L.s("Close"))
                            VStack(spacing: 0) {
                                Capsule().fill(Color.white.opacity(0.35)).frame(width: 36, height: 4.5).padding(.top, 7.5).padding(.bottom, 5.5)
                                    .accessibilityHidden(true)
                                item.content
                                    .environment(\.i20DrawerClose, DrawerClose(run: { DrawerCenter.shared.close() }))
                                    .frame(maxWidth: .infinity)
                            }
                            .frame(maxWidth: .infinity)
                            .frame(maxHeight: geo.size.height * item.height + geo.safeAreaInsets.bottom, alignment: .top)
                            .padding(.bottom, geo.safeAreaInsets.bottom)
                            .background(
                                UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous)
                                    .fill(DS.night.opacity(0.96))
                                    .overlay(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous).stroke(Color.white.opacity(0.1), lineWidth: 1))
                                    .ignoresSafeArea(edges: .bottom)
                            )
                            // Build 19 (owner: the calendar grid floated over Home before / after the panel): the drawer
                            // and everything in it are one geometry group, clipped to the panel, so they move as one.
                            .geometryGroup()
                            .clipShape(UnevenRoundedRectangle(topLeadingRadius: 30, topTrailingRadius: 30, style: .continuous))
                            .offset(y: max(0, drag))
                            .gesture(DragGesture(minimumDistance: 8)
                                .onChanged { v in if v.translation.height > 0 { drag = v.translation.height } }
                                .onEnded { v in
                                    if v.translation.height > 110 || v.predictedEndTranslation.height > 260 { center.close() }
                                    withAnimation(DrawerHost.motion) { drag = 0 }
                                })
                            .transition(.move(edge: .bottom))
                            .appDirection()
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea(edges: .bottom)
                }
            }
            .onAppear { center.register(level) }
            .onDisappear { center.unregister(level) }
    }
}

extension View {
    func drawerHost(level: Int) -> some View { modifier(DrawerHost(level: level)) }
}

/// The drawer's title row: title on the reading start, an optional trailing control (never an X: pull down closes).
struct DrawerTitle: View {
    let title: String
    var subtitle: String? = nil
    var trailing: AnyView? = nil
    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(21, .heavy)).lineLimit(2)
                if let subtitle { Text(subtitle).font(.rounded(14, .semibold)).foregroundStyle(Theme.secondary).lineLimit(2) }
            }
            Spacer(minLength: 8)
            if let trailing { trailing }
        }
        .padding(.horizontal, 16.5).padding(.top, 3.5).padding(.bottom, 7.5)
    }
}
