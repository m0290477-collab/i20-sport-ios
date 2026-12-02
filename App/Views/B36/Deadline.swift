import Foundation

/// b36 (owner: News skeletons forever, player page stuck on skeletons): a hard deadline for one async step. The work
/// and a timer race in a task group; whichever finishes first wins and the other is cancelled. A request that hangs
/// (no bytes, a stalled TLS handshake, a URLSession that never calls back) can no longer hold a screen past it —
/// URLRequest.timeoutInterval alone only counts idle time between packets.
enum Deadline {
    /// The work's value, or nil when `seconds` pass first (the work is cancelled).
    static func run<T: Sendable>(_ seconds: Double, _ work: @escaping @Sendable () async -> T?) async -> T? {
        await withTaskGroup(of: T?.self) { g in
            g.addTask { await work() }
            g.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(0.05, seconds) * 1_000_000_000))
                return nil
            }
            let first = await g.next() ?? nil
            g.cancelAll()
            return first
        }
    }

    /// URLSession data with a hard deadline (nil on error, cancel or timeout).
    static func data(_ req: URLRequest, within seconds: Double) async -> (Data, URLResponse)? {
        await run(seconds) { try? await URLSession.shared.data(for: req) }
    }
}
