import SwiftUI

/// First launch: a welcome screen, then "Customize Your Sports". Shown full screen, own design.
struct OnboardingView: View {
    @Environment(DataStore.self) private var store
    @Environment(Router.self) private var router
    @State private var step = 0
    @State private var appeared = false

    var body: some View {
        ZStack {
            if step == 0 {
                welcome.transition(.asymmetric(insertion: .opacity, removal: .move(edge: .leading).combined(with: .opacity)))
            } else {
                CustomizeView(onFinish: {
                    store.prefs.onboarded = true
                    router.showOnboarding = false
                })
                .transition(.move(edge: .trailing).combined(with: .opacity))
            }
        }
        .animation(Theme.spring, value: step)
        .preferredColorScheme(.dark)
        .fontDesign(.rounded)
        .interactiveDismissDisabled()
    }

    private var bubbleLeagues: [[LeagueDef]] {
        let keys = ["soccer/eng.1", "soccer/esp.1", "soccer/uefa.champions", "basketball/nba", "football/nfl",
                    "soccer/ita.1", "soccer/ger.1", "soccer/usa.1", "hockey/nhl", "racing/f1", "soccer/ksa.1"]
        let defs = keys.compactMap { LeagueCatalog.league($0) }
        let fill = defs.count >= 9 ? defs : Array(LeagueCatalog.all.prefix(11))
        return [Array(fill.prefix(5)), Array(fill.dropFirst(5).prefix(6))]
    }

    private var welcome: some View {
        GeometryReader { geo in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // League crests cloud
                    VStack(spacing: 12) {
                        ForEach(Array(bubbleLeagues.enumerated()), id: \.offset) { row, defs in
                            HStack(spacing: 12) {
                                ForEach(Array(defs.enumerated()), id: \.element.id) { i, l in
                                    let big = row == 0 && i == 2
                                    TeamLogo(url: l.logoURL, size: big ? 50 : 34)
                                        .frame(width: big ? 78 : 52, height: big ? 78 : 52)
                                        .background(Circle().fill(Color.black.opacity(0.45)))
                                        .overlay(Circle().strokeBorder(big ? Theme.brand : Color.white.opacity(0.08), lineWidth: big ? 3 : 1))
                                        .scaleEffect(appeared ? 1 : 0.6)
                                        .opacity(appeared ? 1 : 0)
                                        .animation(.spring(response: 0.5, dampingFraction: 0.7).delay(Double(row * 5 + i) * 0.035), value: appeared)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 36)
                    .padding(.bottom, 36)

                    HStack(spacing: 14) {
                        Image("BrandMark").resizable().scaledToFit()
                            .frame(width: 60, height: 60)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 15, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
                        VStack(alignment: .leading, spacing: 0) {
                            Text(L.s("Welcome to")).font(.rounded(19, .bold)).foregroundStyle(Theme.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 5) {
                                Text("i20").font(.system(size: 40, weight: .black, design: .rounded)).foregroundStyle(Theme.brand)
                                Text("Sport").font(.system(size: 40, weight: .heavy, design: .rounded))
                            }
                            .environment(\.layoutDirection, .leftToRight)
                        }
                    }
                    .padding(.bottom, 18)

                    Text(L.s("Fast, simple scores for the teams and leagues you love. No news. No noise."))
                        .font(.rounded(21, .semibold)).foregroundStyle(.white.opacity(0.72))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.bottom, 26)

                    VStack(alignment: .leading, spacing: 20) {
                        feature("bolt.fill", L.s("Real-time scores"), L.s("Live clock, scorers and stats in seconds."))
                        feature("rectangle.inset.filled", L.s("Live Activities"), L.s("Your games on the Lock Screen and Dynamic Island."))
                        feature("eye.slash.fill", L.s("Spoiler mode"), L.s("Hide scores until you choose to see them."))
                        feature("trophy.fill", L.s("Legends"), L.s("All-time greats, head-to-head, exact numbers."))
                    }
                }
                .padding(.horizontal, 24)
                .frame(minHeight: geo.size.height - 120, alignment: .top)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 14) {
                    Text(L.s("No account needed. Your teams and settings stay on this iPhone."))
                        .font(.rounded(14, .medium)).foregroundStyle(Theme.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button {
                        Haptics.select()
                        step = 1
                    } label: {
                        Text(L.s("Continue")).font(.rounded(20, .heavy)).foregroundStyle(.black)
                            .frame(maxWidth: .infinity).padding(.vertical, 17)
                            .background(Capsule().fill(Color.white))
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 24).padding(.top, 12).padding(.bottom, 10)
                .background(LinearGradient(colors: [.clear, .black.opacity(0.9), .black], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
            }
        }
        .background {
            LinearGradient(stops: [.init(color: Color(hex: "11A85A"), location: 0),
                                   .init(color: Color(hex: "0B5E36"), location: 0.25),
                                   .init(color: .black, location: 0.62)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .onAppear { appeared = true }
    }

    private func feature(_ icon: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .center, spacing: 16) {
            Image(systemName: icon).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.brand)
                .frame(width: 52, height: 52)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(0.09)))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rounded(19, .heavy))
                Text(text).font(.rounded(16, .medium)).foregroundStyle(Theme.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
