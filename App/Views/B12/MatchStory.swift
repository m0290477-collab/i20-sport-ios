import SwiftUI
#if canImport(FoundationModels)
import FoundationModels
#endif

// MARK: - On-device model check (build 12)
//
// b35 (owner: the cards felt heavy): the Summary's "The story" card (lines written from the match stats) is gone.
// What stays is the one-time, off-main check of Apple's on-device model, which Search's natural-language parse reads
// through `MatchStory.modelReady`.

@MainActor
enum MatchStory {
    private(set) static var modelOn = false

    /// Called once after launch (and on return to the foreground): checks the on-device model off the main thread.
    nonisolated static func checkModel() {
        Task.detached(priority: .utility) {
            var on = false
            #if canImport(FoundationModels)
            if #available(iOS 26.0, *) {
                if case .available = SystemLanguageModel.default.availability { on = true }
            }
            #endif
            let o = on
            await MainActor.run { modelOn = o }
        }
        // The old story cache file is no longer read; remove it once.
        DispatchQueue.global(qos: .utility).async {
            let f = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("i20-stories.json")
            try? FileManager.default.removeItem(at: f)
        }
    }
}
