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
    /// Build 15 (owner): no vibration on navigation at all — switching pages, sections, tabs, days or swiping between
    /// games is silent. `select()` / `tap()` stay as call sites but do nothing; only explicit actions (`action()`:
    /// follow / unfollow) and the goal moment (`goal()`, behind its own setting) buzz.
    @MainActor static func select() {}
    @MainActor static func tap() {}
    /// An explicit action the user takes (follow a team / league).
    @MainActor static func action() { sel.selectionChanged(); sel.prepare() }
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
