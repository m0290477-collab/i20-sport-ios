import Foundation
import StoreKit
import SwiftUI
import WidgetKit

// MARK: - Build 44: i24 Sports Pro (StoreKit 2)
//
// One subscription group "i24 Sports Pro" (monthly + yearly, 7-day free trial on both) and a one-time Lifetime
// (non-consumable). Family Sharing is on for all three in App Store Connect. Entitlements come only from
// StoreKit 2 verified transactions on the phone (no server, no account). The flag is mirrored to the app group so
// the widget extension can show or lock the Pro widgets.
//
// Free keeps: scores, tables, lineups, videos, basic stats, the final-score alert of one team.
// Pro: instant alerts for every team / player, more than one Live Activity, Pro widgets, head-to-head card,
// alternate app icons, the team fixtures Calendar subscription (b24 webcal feed), season recap share cards. Nothing is removed: a locked feature
// stays on screen with a gentle lock that opens the paywall.

enum ProFeature: String, Hashable, CaseIterable {
    case general, alerts, liveActivity, widgets, icons, stats, calendar, share

    var headline: String {
        switch self {
        case .general: L.pro("Get more from every game")
        case .alerts: L.pro("Instant alerts are part of Pro")
        case .liveActivity: L.pro("Pin more than one game with Pro")
        case .widgets: L.pro("This widget is part of Pro")
        case .icons: L.pro("App icons are part of Pro")
        case .stats: L.pro("Head-to-head stats are part of Pro")
        case .calendar: L.pro("Calendar sync is part of Pro")
        case .share: L.pro("Season recap cards are part of Pro")
        }
    }
}

/// Pushed detail screen (owner rule: no sheets).
struct ProRoute: Hashable { let feature: ProFeature }

@MainActor
@Observable
final class ProStore {
    static let shared = ProStore()

    static let monthlyID = "com.i20i.sport.pro.monthly"
    static let yearlyID = "com.i20i.sport.pro.yearly"
    static let lifetimeID = "com.i20i.sport.pro.lifetime"
    static let allIDs = [yearlyID, monthlyID, lifetimeID]

    private(set) var isPro: Bool = ProFlag.isPro
    private(set) var products: [Product] = []
    private(set) var loading = false
    private(set) var loadFailed = false
    private(set) var purchasing: String? = nil
    private(set) var activeProductID: String? = nil
    private(set) var trialEligible = true
    var message: String? = nil

    @ObservationIgnored weak var router: Router?
    @ObservationIgnored private var updatesTask: Task<Void, Never>?

    private init() {}

    /// Called once at launch: listens for renewals / refunds / Ask to Buy approvals and reads the entitlements.
    func start() {
        guard updatesTask == nil else { return }
        updatesTask = Task.detached(priority: .utility) {
            for await result in StoreKit.Transaction.updates {
                if case .verified(let t) = result { await t.finish() }
                await ProStore.shared.refresh()
            }
        }
        Task { @MainActor in
            await self.refresh()
            await self.loadProducts()
        }
    }

    func product(_ id: String) -> Product? { products.first { $0.id == id } }

    func loadProducts() async {
        guard !loading else { return }
        loading = true
        loadFailed = false
        do {
            let list = try await Product.products(for: Self.allIDs)
            products = list.sorted { (Self.allIDs.firstIndex(of: $0.id) ?? 9) < (Self.allIDs.firstIndex(of: $1.id) ?? 9) }
            loadFailed = list.isEmpty
        } catch {
            loadFailed = true
        }
        loading = false
        await updateTrialEligibility()
    }

    private func updateTrialEligibility() async {
        if let y = product(Self.yearlyID), let sub = y.subscription {
            trialEligible = await sub.isEligibleForIntroOffer
        }
    }

    /// Reads the current entitlements (works offline from the phone's own receipt).
    func refresh() async {
        var active: String? = nil
        for await result in StoreKit.Transaction.currentEntitlements {
            guard case .verified(let t) = result else { continue }
            guard Self.allIDs.contains(t.productID), t.revocationDate == nil else { continue }
            if let exp = t.expirationDate, exp < Date() { continue }
            if active == nil || t.productID == Self.lifetimeID { active = t.productID }
        }
        activeProductID = active
        setPro(active != nil)
        await updateTrialEligibility()
    }

    private func setPro(_ on: Bool) {
        let first = AppGroup.defaults.object(forKey: ProFlag.key) == nil
        let changed = on != isPro
        isPro = on
        AppGroup.defaults.set(on, forKey: ProFlag.key)
        if changed || first {
            WidgetCenter.shared.reloadAllTimelines()
            MatchAlerts.scheduleSync()   // the relay gets the free or the Pro alert list
        }
    }

    func buy(_ p: Product) async {
        guard purchasing == nil else { return }
        purchasing = p.id
        message = nil
        do {
            let r = try await p.purchase()
            switch r {
            case .success(let v):
                if case .verified(let t) = v {
                    await t.finish()
                    await refresh()
                } else {
                    message = L.pro("The purchase could not be verified.")
                }
            case .pending:
                message = L.pro("Waiting for approval. Pro turns on as soon as it's approved.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            message = L.pro("The purchase didn't go through. Please try again.")
        }
        purchasing = nil
    }

    func restore() async {
        message = nil
        do { try await AppStore.sync() } catch {}
        await refresh()
        if !isPro { message = L.pro("No purchases to restore on this Apple Account.") }
    }

    /// Opens the paywall as a pushed screen (inside the game card when it is open).
    func showPaywall(_ f: ProFeature) {
        Haptics.select()
        router?.push(ProRoute(feature: f))
    }
}

// MARK: - Free alert rules

enum ProRules {
    /// End-of-game alerts ("soccer.fulltime", "basketball.final", "tennis.match", "golf.finish", "mma.result" …).
    static func isFinalKind(_ k: String) -> Bool {
        let tail = k.split(separator: ".").last.map(String.init) ?? k
        return ["fulltime", "final", "match", "finish", "result"].contains(tail)
    }

    /// The one team a free phone gets alerts for: the first followed team that is not muted ("league#teamId").
    static func freeTeamKey(_ p: UserPrefs) -> String? {
        p.followedTeams.map { $0.leagueKey + "#" + $0.teamId }.first { !p.mutedTeams.contains($0) }
    }

    static func freeTeamName(_ p: UserPrefs) -> String? {
        guard let k = freeTeamKey(p) else { return nil }
        return p.followedTeams.first { $0.leagueKey + "#" + $0.teamId == k }?.displayName
    }
}
