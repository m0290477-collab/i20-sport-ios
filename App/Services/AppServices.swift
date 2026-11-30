import BackgroundTasks
import Foundation
import UIKit

enum Haptics {
    /// A firm double tap when a score changes in the game you are watching.
    @MainActor static func goal() {
        let g = UIImpactFeedbackGenerator(style: .heavy)
        g.prepare()
        g.impactOccurred(intensity: 1)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { g.impactOccurred(intensity: 0.6) }
    }
    // Build 14 (audit: a new, cold generator per tap): one prepared generator of each kind, shared.
    @MainActor private static let sel: UISelectionFeedbackGenerator = { let g = UISelectionFeedbackGenerator(); g.prepare(); return g }()
    @MainActor private static let light: UIImpactFeedbackGenerator = { let g = UIImpactFeedbackGenerator(style: .light); g.prepare(); return g }()
    @MainActor static func select() { sel.selectionChanged(); sel.prepare() }
    /// Light tick for button presses.
    @MainActor static func tap() { light.impactOccurred(intensity: 0.7); light.prepare() }
}

/// BGAppRefreshTask: keeps widgets and running Live Activities fresh while the app is closed.
/// iOS decides how often this runs (typically every 15+ minutes, more when a Live Activity is up).
enum BackgroundRefresh {
    static let id = "com.i20i.sport.refresh"

    static func register() {
        BGTaskScheduler.shared.register(forTaskWithIdentifier: id, using: nil) { task in
            guard let task = task as? BGAppRefreshTask else { return }
            schedule()
            let work = Task { @MainActor in
                await DataStore.shared.backgroundRefresh()
                task.setTaskCompleted(success: true)
            }
            task.expirationHandler = { work.cancel() }
        }
    }

    static func schedule() {
        let req = BGAppRefreshTaskRequest(identifier: id)
        req.earliestBeginDate = Date().addingTimeInterval(15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }
}
