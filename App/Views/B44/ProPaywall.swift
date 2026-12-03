import SwiftUI
import StoreKit

// MARK: - Build 44: i24 Sports Pro paywall (pushed screen, no sheet) + gentle locks
//
// App Store guideline 3.1.2: the paywall shows each plan's name, length and price, the trial terms, the auto-renew
// statement, Restore purchases, Manage subscription, and working Terms of Use / Privacy Policy links (our own
// pages on i24i.com, opened in the in-app browser like Settings → About).

struct ProPaywallPage: View {
    let route: ProRoute
    @Environment(\.dismiss) private var dismiss
    @State private var selected: String = ProStore.yearlyID
    @State private var showManage = false
    private var pro: ProStore { ProStore.shared }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                HStack {
                    CircleIconButton(systemImage: "chevron.backward", size: 39.5) { dismiss() }
                        .accessibilityLabel(L.s("Back"))
                    Spacer()
                }
                header
                if pro.isPro { activeCard }
                features
                if !pro.isPro {
                    plans
                    if !pro.products.isEmpty { cta }
                }
                if let m = pro.message {
                    Text(m).font(.rounded(13.5, .semibold)).foregroundStyle(DS.champagne)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity)
                }
                links
                Text(L.pro("Payment is charged to your Apple Account when you confirm the purchase, or when the free trial ends. Subscriptions renew automatically at the same price unless cancelled at least 24 hours before the end of the current period. Manage or cancel any time in your Apple Account settings. Lifetime is a one-time purchase."))
                    .font(.rounded(11.5, .medium)).foregroundStyle(DS.mist.opacity(0.8))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 6)
            }
            .padding(.horizontal, 18)
            .padding(.top, 6)
            .padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(LinearGradient(colors: [Color(hex: "0E3B2C"), DS.night, DS.night], startPoint: .top, endPoint: .bottom).ignoresSafeArea())
        .toolbar(.hidden, for: .navigationBar)
        .manageSubscriptionsSheet(isPresented: $showManage)
        .task {
            if pro.products.isEmpty { await pro.loadProducts() }
            await pro.refresh()
        }
    }

    // MARK: parts

    private var header: some View {
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                Text(L.pro("PRO"))
                    .font(.system(size: 17, weight: .black, design: .rounded)).foregroundStyle(DS.night)
                    .frame(width: 54, height: 54)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(LinearGradient(colors: [DS.mint, DS.emerald], startPoint: .topLeading, endPoint: .bottomTrailing)))
                    .shadow(color: DS.emerald.opacity(0.45), radius: 14)
                Text(L.pro("i24 Sports Pro"))
                    .font(.rounded(28, .heavy)).foregroundStyle(DS.pearl)
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .environment(\.layoutDirection, .leftToRight)
            Text(route.feature.headline)
                .font(.rounded(15, .semibold)).foregroundStyle(DS.mist)
                .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    private var activeCard: some View {
        VStack(spacing: 6) {
            HStack(spacing: 8) {
                I20Icon("checkmark.seal.fill", size: 18, weight: .bold).foregroundStyle(DS.mint)
                Text(L.pro("Pro is active")).font(.rounded(18, .bold)).foregroundStyle(DS.pearl)
            }
            Text(L.pro("Thank you for supporting i24 Sports.")).font(.rounded(13.5, .medium)).foregroundStyle(DS.mist)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(DS.emerald.opacity(0.14)))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(DS.mint.opacity(0.4)))
    }

    private struct Item: Identifiable {
        let id: ProFeature
        let symbol: String
        let title: String
        let sub: String
    }

    private var items: [Item] {
        [
            Item(id: .alerts, symbol: "bell.badge.fill", title: L.pro("Instant alerts for every team and player"),
                 sub: L.pro("Goals, cards, subs, VAR and line-ups the moment they happen")),
            Item(id: .liveActivity, symbol: "iphone", title: L.pro("Several live games on the Lock Screen"),
                 sub: L.pro("Live Activities and the Dynamic Island for more than one game")),
            Item(id: .widgets, symbol: "square.grid.2x2.fill", title: L.pro("Pro widgets"), sub: L.pro("Large, team and StandBy widgets")),
            Item(id: .stats, symbol: "chart.bar.fill", title: L.pro("Head-to-head stats"), sub: L.pro("Every previous meeting between the two teams")),
            Item(id: .calendar, symbol: "calendar.badge.plus", title: L.pro("Fixtures in your Calendar"), sub: L.pro("Your teams' upcoming games added to Calendar")),
            Item(id: .share, symbol: "square.and.arrow.up", title: L.pro("Season recap cards"), sub: L.pro("Share your team's month in one picture")),
            Item(id: .icons, symbol: "app.badge", title: L.pro("App icons"), sub: L.pro("Pick your own app icon")),
            Item(id: .general, symbol: "person.2.fill", title: L.pro("Family Sharing"), sub: L.pro("Up to five family members with one purchase")),
        ]
    }

    private var features: some View {
        VStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.element.id) { i, it in
                if i > 0 { Rectangle().fill(Color.white.opacity(0.08)).frame(height: 1).padding(.leading, 60) }
                let hot = it.id == route.feature && it.id != .general
                HStack(spacing: 12) {
                    I20Icon(it.symbol, size: 15, weight: .bold)
                        .foregroundStyle(hot ? DS.night : DS.mint)
                        .frame(width: 34, height: 34)
                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(hot ? DS.mint : Color.white.opacity(0.07)))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(it.title).font(.rounded(15.5, .semibold)).foregroundStyle(DS.pearl)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(it.sub).font(.rounded(12.5, .medium)).foregroundStyle(DS.mist)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
            }
        }
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(Color.white.opacity(0.06)))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.1)))
    }

    @ViewBuilder
    private var plans: some View {
        if pro.products.isEmpty {
            if pro.loading {
                ProgressView().tint(DS.mint).frame(height: 90)
            } else {
                VStack(spacing: 10) {
                    Text(L.pro("Pro isn't available right now. Please try again later."))
                        .font(.rounded(14, .semibold)).foregroundStyle(DS.mist).multilineTextAlignment(.center)
                    Button { Task { await pro.loadProducts() } } label: {
                        Text(L.pro("Try again")).font(.rounded(15, .bold)).foregroundStyle(DS.night)
                            .padding(.horizontal, 18).frame(height: 40)
                            .background(Capsule().fill(DS.mint))
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 8)
            }
        } else {
            VStack(spacing: 10) {
                HStack(spacing: 10) {
                    if let m = pro.product(ProStore.monthlyID) {
                        planCard(m, title: L.pro("Monthly"), price: L.proF("%@ per month", m.displayPrice), badge: nil)
                    }
                    if let y = pro.product(ProStore.yearlyID) {
                        planCard(y, title: L.pro("Yearly"), price: L.proF("%@ per year", y.displayPrice), badge: saveText)
                    }
                }
                if let l = pro.product(ProStore.lifetimeID) {
                    planCard(l, title: L.pro("Lifetime"), price: l.displayPrice + " · " + L.pro("One payment"), badge: nil)
                }
            }
        }
    }

    private var saveText: String? {
        guard let y = pro.product(ProStore.yearlyID), let m = pro.product(ProStore.monthlyID) else { return nil }
        let yd = NSDecimalNumber(decimal: y.price).doubleValue
        let md = NSDecimalNumber(decimal: m.price).doubleValue
        guard md > 0 else { return nil }
        let pct = Int((1 - yd / (md * 12)) * 100)
        return pct >= 5 ? L.proF("Save %d%%", pct) : nil
    }

    private func planCard(_ p: Product, title: String, price: String, badge: String?) -> some View {
        let on = selected == p.id
        return Button {
            selected = p.id
            Haptics.select()
        } label: {
            VStack(spacing: 4) {
                Text(title).font(.rounded(17, .bold)).foregroundStyle(DS.pearl)
                Text(price).font(.rounded(13.5, .semibold)).foregroundStyle(DS.pearl.opacity(0.85))
                    .lineLimit(1).minimumScaleFactor(0.7)
                if let badge {
                    Text(badge).font(.rounded(12.5, .bold)).foregroundStyle(DS.mint)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 14)
            .padding(.horizontal, 8)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(on ? DS.emerald.opacity(0.14) : Color.white.opacity(0.06)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(on ? DS.mint : Color.white.opacity(0.1), lineWidth: on ? 2 : 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var selectedProduct: Product? { pro.product(selected) ?? pro.products.first }

    private var hasTrial: Bool {
        guard pro.trialEligible, let p = selectedProduct, let sub = p.subscription, let intro = sub.introductoryOffer else { return false }
        return intro.paymentMode == .freeTrial
    }

    private var ctaTitle: String {
        guard let p = selectedProduct else { return L.pro("Subscribe") }
        if p.type == .nonConsumable { return L.pro("Buy once") }
        return hasTrial ? L.pro("Start 7-day free trial") : L.pro("Subscribe")
    }

    private var termsLine: String {
        guard let p = selectedProduct else { return "" }
        if p.type == .nonConsumable { return L.proF("%@ once. No subscription.", p.displayPrice) }
        let yearly = p.id == ProStore.yearlyID
        if hasTrial {
            return yearly ? L.proF("7 days free, then %@ per year.", p.displayPrice) : L.proF("7 days free, then %@ per month.", p.displayPrice)
        }
        return yearly ? L.proF("Renews at %@ per year until cancelled.", p.displayPrice) : L.proF("Renews at %@ per month until cancelled.", p.displayPrice)
    }

    private var cta: some View {
        VStack(spacing: 8) {
            Button {
                guard let p = selectedProduct else { return }
                Task { await pro.buy(p) }
            } label: {
                ZStack {
                    if pro.purchasing != nil {
                        ProgressView().tint(DS.night)
                    } else {
                        Text(ctaTitle).font(.rounded(18, .bold)).foregroundStyle(DS.night)
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(DS.emerald))
            }
            .buttonStyle(.plain)
            .disabled(selectedProduct == nil || pro.purchasing != nil)
            Text(termsLine).font(.rounded(13, .semibold)).foregroundStyle(DS.pearl.opacity(0.85))
                .multilineTextAlignment(.center)
            if selectedProduct?.isFamilyShareable == true {
                Text(L.pro("Family Sharing included")).font(.rounded(12, .medium)).foregroundStyle(DS.mist)
            }
        }
    }

    private var links: some View {
        VStack(spacing: 10) {
            HStack(spacing: 18) {
                linkButton(L.pro("Restore purchases")) { Task { await pro.restore() } }
                linkButton(L.pro("Manage subscription")) { showManage = true }
            }
            HStack(spacing: 18) {
                linkButton(L.s("Terms of Use")) { openSite("terms") }
                linkButton(L.s("Privacy Policy")) { openSite("privacy") }
            }
        }
        .padding(.top, 4)
    }

    private func linkButton(_ t: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(t).underline().font(.rounded(13, .semibold)).foregroundStyle(DS.mist)
        }
        .buttonStyle(.plain)
    }

    private func openSite(_ page: String) {
        Haptics.select()
        if let u = URL(string: "https://i24i.com/" + page + (L.isArabic ? "?lang=ar" : "")) { InAppBrowser.open(u) }
    }
}

// MARK: - Gentle lock: the card stays on screen, softened, with one "Unlock Pro" pill

struct ProLockModifier: ViewModifier {
    let feature: ProFeature
    @ViewBuilder
    func body(content: Content) -> some View {
        if ProStore.shared.isPro {
            content
        } else {
            content
                .blur(radius: 7)
                .allowsHitTesting(false)
                .overlay { ProLockPill(feature: feature) }
                .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        }
    }
}

extension View {
    /// Build 44: shows the view softened with an "Unlock Pro" pill unless Pro is active.
    func proLock(_ f: ProFeature) -> some View { modifier(ProLockModifier(feature: f)) }
}

struct ProLockPill: View {
    let feature: ProFeature
    var body: some View {
        Button { ProStore.shared.showPaywall(feature) } label: {
            HStack(spacing: 7) {
                I20Icon("lock.fill", size: 13, weight: .bold)
                Text(L.pro("Unlock Pro")).font(.rounded(14, .bold))
            }
            .foregroundStyle(DS.night)
            .padding(.horizontal, 14)
            .frame(height: 36)
            .background(Capsule().fill(DS.mint))
        }
        .buttonStyle(.plain)
        .accessibilityHint(L.pro("Part of Pro"))
    }
}

/// Small lock next to a locked control.
struct ProMiniLock: View {
    var body: some View {
        I20Icon("lock.fill", size: 10.5, weight: .bold)
            .foregroundStyle(DS.night)
            .frame(width: 19, height: 19)
            .background(Circle().fill(DS.mint))
            .accessibilityLabel(L.pro("Part of Pro"))
    }
}

/// Alerts screen and bell drawer: what free alerts include and what Pro adds (nothing is switched off silently).
struct ProAlertsBanner: View {
    @Environment(DataStore.self) private var store
    var onOpen: () -> Void = {}
    var body: some View {
        if !ProStore.shared.isPro {
            let team = ProRules.freeTeamName(store.prefs)
            let line = team.map { L.proF("Free alerts: the final score of %@. Pro adds goals, cards, subs, VAR and line-ups for every team and player.", $0) }
                ?? L.pro("Free alerts: the final score of your first team. Pro adds goals, cards, subs, VAR and line-ups for every team and player.")
            Button {
                onOpen()
                ProStore.shared.showPaywall(.alerts)
            } label: {
                HStack(alignment: .top, spacing: 11) {
                    Text(L.pro("PRO"))
                        .font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(DS.night)
                        .padding(.horizontal, 7).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(DS.mint))
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.pro("Instant alerts are part of Pro")).font(.rounded(15, .bold)).foregroundStyle(DS.pearl)
                        Text(line).font(.rounded(13, .medium)).foregroundStyle(DS.mist)
                            .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                        Text(ProStore.shared.trialEligible ? L.pro("Try Pro free for 7 days") : L.pro("Unlock Pro"))
                            .font(.rounded(13.5, .bold)).foregroundStyle(DS.mint)
                    }
                    Spacer(minLength: 0)
                }
                .padding(13)
                .background(RoundedRectangle(cornerRadius: 19.5, style: .continuous).fill(DS.emerald.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 19.5, style: .continuous).strokeBorder(DS.mint.opacity(0.3)))
            }
            .buttonStyle(.plain)
        }
    }
}

/// Settings: the Pro row (status, opens the paywall / plan screen).
struct ProSettingsRow: View {
    var body: some View {
        Button { ProStore.shared.showPaywall(.general) } label: {
            HStack(spacing: 10.5) {
                Text(L.pro("PRO"))
                    .font(.system(size: 11, weight: .black, design: .rounded)).foregroundStyle(DS.night)
                    .frame(width: 32.5, height: 32.5)
                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.mint))
                VStack(alignment: .leading, spacing: 2) {
                    Text(L.pro("i24 Sports Pro")).font(.rounded(16, .semibold))
                    Text(ProStore.shared.isPro ? L.pro("Active") : (ProStore.shared.trialEligible ? L.pro("Try Pro free for 7 days") : L.pro("Unlock Pro")))
                        .font(.rounded(13, .medium)).foregroundStyle(Theme.secondary).lineLimit(1)
                }
                Spacer()
                I20Icon("chevron.forward", size: 12.0, weight: .bold).foregroundStyle(Theme.tertiary)
            }
            .padding(12.5)
            .contentShape(Rectangle())
        }
        .buttonStyle(PressableRowStyle())
    }
}
