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
            MainActor.assumeIsolated { Ticker.shared.start() }
        })
        start()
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
    var body: some View {
        content(every >= 30 ? Ticker.shared.slow : Ticker.shared.now)
    }
}
