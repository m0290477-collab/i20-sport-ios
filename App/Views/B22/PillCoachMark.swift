import SwiftUI

// MARK: - Build 22 coach mark under the header pill (owner, LiveScore reference)
//
// Once, after onboarding, on the first Home view: an emerald bubble under the top-right pill with a small arrow
// pointing up at it — "Switch what you see" / "Tap here to jump to your teams, a league, news and more" (one followed
// team: "Check out <Team>'s matches" / "Direct access to your team from the home page"). Closed by its X or by tapping
// the pill; never again (UserDefaults). The bubble's trailing edge lines up with the pill's, so in Arabic it sits
// under the pill on the left and the arrow follows. Text uses Dynamic Type styles.

@MainActor
@Observable
final class PillCoach {
    static let shared = PillCoach()
    private static let key = "b22.coach.pill.seen"
    private(set) var visible = false
    var seen: Bool { UserDefaults.standard.bool(forKey: Self.key) }

    /// Called when Home is on screen with onboarding done.
    func homeShown() {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "coach") { UserDefaults.standard.set(false, forKey: Self.key) }
        #endif
        guard !seen, !visible else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.2))
            guard !seen else { return }
            UserDefaults.standard.set(true, forKey: Self.key)   // shown once: never again, even if left open
            withAnimation(.spring(response: 0.36, dampingFraction: 0.85)) { visible = true }
        }
    }

    func dismiss() {
        UserDefaults.standard.set(true, forKey: Self.key)
        guard visible else { return }
        withAnimation(.easeOut(duration: 0.18)) { visible = false }
    }
}

/// The bubble. `arrowInset` = distance from the bubble's trailing edge to the arrow's centre (the pill's centre).
struct PillCoachBubble: View {
    @Environment(DataStore.self) private var store
    let arrowInset: CGFloat
    let onClose: () -> Void

    var body: some View {
        let teams = store.prefs.followedTeams
        let one = teams.count == 1 ? teams.first : nil
        let title = one.map { L.f("Check out %@'s matches", $0.displayName) } ?? L.s("Switch what you see")
        let text = one != nil ? L.s("Direct access to your team from the home page") : L.s("Tap here to jump to your teams, a league, news and more")
        VStack(alignment: .trailing, spacing: 0) {
            CoachArrow()
                .fill(Theme.brand)
                .frame(width: 20, height: 10)
                .padding(.trailing, max(14, arrowInset - 10))
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(.headline, design: .rounded, weight: .bold))
                    Text(text).font(.system(.subheadline, design: .rounded, weight: .medium)).opacity(0.85)
                }
                .foregroundStyle(Color.black)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.system(size: 13, weight: .bold)).foregroundStyle(Color.black)
                        .frame(width: 30, height: 30)
                        .background(Circle().fill(Color.black.opacity(0.10)))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .padding(.top, -8).padding(.trailing, -8)
                .accessibilityLabel(L.s("Close"))
            }
            .padding(.leading, 15).padding(.trailing, 12).padding(.vertical, 12)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.brand))
            .shadow(color: .black.opacity(0.35), radius: 14, y: 6)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
    }
}

/// Small upward triangle with a rounded tip.
struct CoachArrow: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.midX - 2.5, y: r.minY + 1.5))
        p.addQuadCurve(to: CGPoint(x: r.midX + 2.5, y: r.minY + 1.5), control: CGPoint(x: r.midX, y: r.minY - 1))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}
