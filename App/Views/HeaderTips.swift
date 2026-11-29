import SwiftUI

/// Small capsule that confirms a header action ("Pinned to Lock Screen").
struct HeaderToast: View {
    let text: String
    var symbol: String = "checkmark.circle.fill"
    var body: some View {
        HStack(spacing: 6) {
            I20Icon(symbol, size: 12, weight: .bold).foregroundStyle(Theme.brand)
            Text(text).font(.rounded(13, .bold)).foregroundStyle(.white)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Capsule().fill(DS.s2))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.35), radius: 8, y: 3)
        .allowsHitTesting(false)
    }
}

/// One-time explanation bubble under a header button. Shown once per key; tips queue so only one
/// appears at a time (the Lock Screen tip first, then the bell on a later visit).
@MainActor
enum TipQueue {
    static let order = ["tip.la", "tip.bell"]
    static func seen(_ k: String) -> Bool { UserDefaults.standard.bool(forKey: k) }
    static func canShow(_ k: String) -> Bool {
        // Build 11 (owner): no automatic tip bubbles anywhere.
        if !k.isEmpty { return false }
        #if DEBUG
        if UserDefaults.standard.string(forKey: "screen") != nil { return UserDefaults.standard.string(forKey: "tips") == k }
        #endif
        guard !seen(k) else { return false }
        if let i = order.firstIndex(of: k) { return order[..<i].allSatisfy(seen) && !shownThisLaunch }
        return true
    }
    static var shownThisLaunch = false
    static func markSeen(_ k: String) { UserDefaults.standard.set(true, forKey: k) }
}

private struct FirstTimeTip: ViewModifier {
    let key: String
    let text: String
    let symbol: String
    let enabled: Bool
    @State private var show = false
    func body(content: Content) -> some View {
        content
            .popover(isPresented: $show, attachmentAnchor: .rect(.bounds), arrowEdge: .top) { Group {
                HStack(spacing: 8) {
                    I20Icon(symbol, size: 15, weight: .bold).foregroundStyle(Theme.brand)
                    Text(text).font(.rounded(15, .bold)).fixedSize()
                }
                .padding(.horizontal, 14).padding(.vertical, 10)
                .presentationCompactAdaptation(.popover)
                .presentationBackground(DS.s2)
                .preferredColorScheme(.dark)
            }.appDirection() }
            .task {
                guard enabled, TipQueue.canShow(key) else { return }
                try? await Task.sleep(for: .seconds(1.2))
                guard !Task.isCancelled else { return }
                TipQueue.shownThisLaunch = true
                TipQueue.markSeen(key)
                show = true
                try? await Task.sleep(for: .seconds(4))
                show = false
            }
    }
}

extension View {
    func firstTimeTip(key: String, text: String, symbol: String, enabled: Bool = true) -> some View {
        modifier(FirstTimeTip(key: key, text: text, symbol: symbol, enabled: enabled))
    }
}
