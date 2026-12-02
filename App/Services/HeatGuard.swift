import Foundation
import SwiftUI
import Observation
import UIKit

/// Build 14 (owner: "the phone got hot"): one place that says how much background work the app may do.
enum Heat {
    /// Low Power Mode, or the device is already warm (thermal state serious or worse).
    static var constrained: Bool {
        ProcessInfo.processInfo.isLowPowerModeEnabled || hot
    }
    /// Polling multiplier: 1 normally, 2 when fair or Low Power, 4 when serious, 8 when critical.
    static var factor: Double {
        switch ProcessInfo.processInfo.thermalState {
        case .critical: return 8
        case .serious: return 4
        case .fair: return 2
        default: return ProcessInfo.processInfo.isLowPowerModeEnabled ? 2 : 1
        }
    }
    /// Thermal state serious or critical: no prefetch, no Vision, no glows, clocks tick every 5 s.
    static var hot: Bool {
        let t = ProcessInfo.processInfo.thermalState
        return t == .serious || t == .critical
    }
}

/// Build 14: the one shared clock every ticking label reads (live clocks, kick-off countdowns), instead of a
/// TimelineView per label. Ticks once a second in the foreground (every 5 s when Low Power or hot), stops in the
/// background. Only views that read `now` re-render, and only views on screen exist to read it.
@MainActor
@Observable
final class Ticker {
    static let shared = Ticker()
    private(set) var now = Date()
    /// Changes every 30 s (for countdowns far from kick-off).
    private(set) var slow = Date()
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []

    private init() {
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Ticker.shared.stop() }
        })
        observers.append(nc.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if Ticker.shared.users > 0 { Ticker.shared.now = Date(); Ticker.shared.slow = Date(); Ticker.shared.start() } }
        })
    }

    /// Build 14 (audit): the clock only runs while a ticking label is on screen.
    /// b37 (owner IMG_9165, frozen countdown): one entry per label, so an extra onDisappear (pager / lazy stack
    /// replaying appear-disappear out of order) can no longer count a visible label out and stop the clock.
    @ObservationIgnored private var holders = Set<UUID>()
    var users: Int { holders.count }
    func retain(_ id: UUID) {
        guard holders.insert(id).inserted else { return }
        if holders.count == 1 { now = Date(); slow = Date(); if UIApplication.shared.applicationState != .background { start() } }
    }
    func release(_ id: UUID) {
        guard holders.remove(id) != nil else { return }
        if holders.isEmpty { stop() }
    }

    func start() {
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                let step: Double = Heat.constrained ? 5 : 1
                // Land on whole seconds so every label changes in the same frame.
                let frac = Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1)
                try? await Task.sleep(for: .milliseconds(Int((step - frac) * 1000)))
                guard let self, !Task.isCancelled else { return }
                let d = Date()
                self.now = d
                if d.timeIntervalSince(self.slow) >= 30 { self.slow = d }
            }
        }
    }

    func stop() { task?.cancel(); task = nil }
}

/// A label that ticks with the shared clock. `every` ≥ 30 follows the 30 s clock.
struct Ticking<Content: View>: View {
    var every: Double = 1
    @ViewBuilder var content: (Date) -> Content
    @State private var token = UUID()
    var body: some View {
        content(every >= 30 ? Ticker.shared.slow : Ticker.shared.now)
            .onAppear { Ticker.shared.retain(token) }
            .onDisappear { Ticker.shared.release(token) }
    }
}

/// Build 14 (audit): whether the game page a view sits in is the one on show (neighbours in the pager are alive but
/// not on show). On-device writing (match story, key angle) runs only on the page on show.
private struct PageCurrentKey: EnvironmentKey { static let defaultValue = true }
extension EnvironmentValues {
    var i20PageCurrent: Bool {
        get { self[PageCurrentKey.self] }
        set { self[PageCurrentKey.self] = newValue }
    }
}
