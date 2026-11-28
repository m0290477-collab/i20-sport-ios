import Foundation
import Network
import Observation

/// The real network state from the system (NWPathMonitor). "Offline" in the UI means this says so,
/// never just that one request failed.
@MainActor
@Observable
final class Connectivity {
    static let shared = Connectivity()
    private(set) var isOnline = true
    @ObservationIgnored private let monitor = NWPathMonitor()

    private init() {
        monitor.pathUpdateHandler = { path in
            let online = path.status == .satisfied
            Task { @MainActor in
                if Connectivity.shared.isOnline != online { Connectivity.shared.isOnline = online }
            }
        }
        monitor.start(queue: DispatchQueue(label: "i20.connectivity"))
    }

    /// Debug screenshot harness can force the offline state.
    var isOffline: Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "offline") { return true }
        #endif
        return !isOnline
    }
}
