import SwiftUI
import WidgetKit

// Build 44: Pro widgets (large, per-team, StandBy). A free phone sees a calm "Part of Pro" card in the widget's
// place (tap opens the paywall in the app); nothing is removed from the gallery. Pro state is the flag the app
// mirrors to the app group from its StoreKit 2 entitlements.

struct ProWidgetGate<Content: View>: View {
    @Environment(\.widgetFamily) private var family
    /// Families of this widget that need Pro (nil = every family).
    let families: [WidgetFamily]?
    @ViewBuilder var content: () -> Content

    var body: some View {
        if ProFlag.isPro || !(families?.contains(family) ?? true) {
            content()
        } else {
            ProWidgetLockView()
        }
    }
}

struct ProWidgetLockView: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        VStack(spacing: family == .systemSmall ? 6 : 10) {
            Text(L.pro("PRO"))
                .font(.system(size: family == .systemSmall ? 13 : 16, weight: .black, design: .rounded))
                .foregroundStyle(Color(red: 0.047, green: 0.063, blue: 0.075))
                .padding(.horizontal, 9).padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color(red: 0.29, green: 0.89, blue: 0.66)))
            Text(L.pro("i24 Sports Pro"))
                .font(.system(size: family == .systemSmall ? 14 : 18, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(L.pro("Unlock in the app"))
                .font(.system(size: family == .systemSmall ? 11.5 : 13.5, weight: .medium, design: .rounded))
                .foregroundStyle(Color.white.opacity(0.7))
                .multilineTextAlignment(.center)
                .lineLimit(2).minimumScaleFactor(0.7)
        }
        .padding(8)
        .widgetURL(URL(string: "i20sport://pro"))
        .containerBackground(for: .widget) {
            LinearGradient(colors: [Color(red: 0.03, green: 0.20, blue: 0.14), Color(red: 0.047, green: 0.063, blue: 0.075)], startPoint: .top, endPoint: .bottom)
        }
        .environment(\.layoutDirection, L.isArabic ? .rightToLeft : .leftToRight)
    }
}
