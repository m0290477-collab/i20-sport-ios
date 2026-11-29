import SwiftUI
import UIKit

/// One toast for the whole app (Home, game page, sheets). It is drawn in its own pass-through window above
/// every sheet and cover, pinned to the bottom safe area, so it never lands on a header label or a tab and
/// never moves content. Solid dark capsule with blur; disappears after 2 s.
@MainActor
@Observable
final class ToastCenter {
    static let shared = ToastCenter()
    struct Item: Equatable { let id = UUID(); let text: String; let symbol: String }
    private(set) var item: Item?
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var hide: Task<Void, Never>?

    func show(_ text: String, symbol: String = "checkmark.circle.fill") {
        installIfNeeded()
        let reduce = UIAccessibility.isReduceMotionEnabled
        withAnimation(reduce ? nil : Theme.ease) { item = Item(text: text, symbol: symbol) }
        UIAccessibility.post(notification: .announcement, argument: text)
        hide?.cancel()
        hide = Task { [weak self] in
            var secs = 2.0
            #if DEBUG
            if UserDefaults.standard.string(forKey: "toast") != nil { secs = 90 }   // screenshot harness holds it
            #endif
            try? await Task.sleep(for: .seconds(secs))
            guard !Task.isCancelled else { return }
            withAnimation(reduce ? nil : Theme.ease) { self?.item = nil }
        }
    }

    private func installIfNeeded() {
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                .first(where: { $0.activationState == .foregroundActive }) ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return }
        let w = PassThroughWindow(windowScene: scene)
        w.windowLevel = .alert + 1
        w.backgroundColor = .clear
        let host = UIHostingController(rootView: ToastOverlay())
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false
        window = w
    }
}

private final class PassThroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let v = super.hitTest(point, with: event)
        return v == rootViewController?.view ? nil : v
    }
}

private struct ToastOverlay: View {
    var body: some View {
        VStack {
            Spacer()
            if let t = ToastCenter.shared.item {
                ToastView(text: t.text, symbol: t.symbol)
                    .id(t.id)
                    .transition(.opacity.combined(with: .move(edge: .bottom)))
                    .padding(.bottom, 14)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, L.language == .arabic ? .rightToLeft : .leftToRight)
    }
}

struct ToastView: View {
    let text: String
    var symbol: String = "checkmark.circle.fill"
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.brand)
            Text(text).font(.rounded(15, .bold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 16).padding(.vertical, 11)
        .background(Capsule().fill(.ultraThinMaterial))
        .background(Capsule().fill(Color(white: 0.10).opacity(0.92)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
        .shadow(color: .black.opacity(0.45), radius: 14, y: 4)
        .padding(.horizontal, 24)
        .fixedSize(horizontal: false, vertical: true)
    }
}
