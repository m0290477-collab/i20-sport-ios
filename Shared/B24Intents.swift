import AppIntents
import Foundation

/// Build 24: "Open my team's live game" — Control Center, Lock Screen, the Action button (via Shortcuts) and Siri.
struct OpenMyTeamLiveIntent: AppIntent {
    static var title: LocalizedStringResource = "Open my team's live game"
    static var description = IntentDescription("Opens your team's game that is live now, or today's game.")
    static var openAppWhenRun = true
    func perform() async throws -> some IntentResult & OpensIntent {
        .result(opensIntent: OpenURLIntent(URL(string: "i20sport://myteamlive")!))
    }
}

