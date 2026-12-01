import SwiftUI
import UIKit

/// One toast for the whole app (Home, game page, sheets). It is drawn in its own pass-through window above
/// every sheet and cover. Build 25: it rises at the BOTTOM, centred (Build 9-24 dropped it under the header, where it
/// covered the day picker), never moves content and disappears after 1.8 s.
@MainActor
@Observable
final class ToastCenter {
    static let shared = ToastCenter()
    struct Item: Equatable { let id = UUID(); let text: String; let symbol: String; var anchor: ToastAnchor = .trailing }
    private(set) var item: Item?
    @ObservationIgnored private var window: UIWindow?
    @ObservationIgnored private var hide: Task<Void, Never>?

    /// `anchor`: where the triggering control is (header buttons: `.trailing`; a centred control: `.center`).
    func show(_ text: String, symbol: String = "checkmark.circle.fill", anchor: ToastAnchor = .trailing) {
        installIfNeeded()
        let reduce = UIAccessibility.isReduceMotionEnabled
        withAnimation(reduce ? nil : Theme.ease) { item = Item(text: text, symbol: symbol, anchor: anchor) }
        UIAccessibility.post(notification: .announcement, argument: text)
        hide?.cancel()
        hide = Task { [weak self] in
            var secs = 1.8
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
        // Build 25 (owner IMG_9058: a toast under the header sat on the day picker and hid "Today"): every toast now
        // rises from the BOTTOM, centred, above the home indicator and clear of the weak-connection pill (28.5 pt + 9),
        // so it never covers the header, the day picker or a pinned tab strip, in any of the 5 languages.
        VStack {
            Spacer()
            if let t = ToastCenter.shared.item {
                ToastView(text: t.text, symbol: t.symbol, compact: false)
                    .id(t.id)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .padding(.horizontal, 10.5)
                    .transition(.opacity.combined(with: .move(edge: .bottom)).combined(with: .scale(scale: 0.96, anchor: .bottom)))
                    .padding(.bottom, 46)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .allowsHitTesting(false)
        .preferredColorScheme(.dark)
        .environment(\.layoutDirection, L.language == .arabic ? .rightToLeft : .leftToRight)
    }
}

enum ToastAnchor: Sendable { case leading, center, trailing }

struct ToastView: View {
    let text: String
    var symbol: String = "checkmark.circle.fill"
    var compact = false
    var body: some View {
        HStack(spacing: 7.5) {
            I20Icon(symbol, size: 12.5, weight: .bold).foregroundStyle(Theme.brand)
            Text(text).font(.rounded(15, .bold)).foregroundStyle(.white).lineLimit(2).multilineTextAlignment(.leading)
        }
        .padding(.horizontal, 14.5).padding(.vertical, 10)
        .background(Capsule().fill(Color(red: 0.11, green: 0.135, blue: 0.15)))   // solid: no blur pass (perf)
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14)))
        .shadow(color: .black.opacity(0.45), radius: 12.5, y: 4)
        .padding(.horizontal, compact ? 0 : 24)
        .fixedSize(horizontal: compact, vertical: true)
    }
}
