import Foundation
import os
import QuartzCore

/// Build 16: on-device performance telemetry hooks (TestFlight / internal builds only; see App/Services/PerfRecorder.swift).
///
/// Shared code (feeds, JSON, images) reports here; the app installs the sinks at launch when the recorder is on.
/// With the recorder off (App Store builds, the widget extension) every hook is one Bool check and nothing else.
/// Intervals are also emitted as os_signpost (subsystem com.i20i.sport, Points of Interest) for Instruments.
public enum PerfHooks {
    /// Set once at launch by the app (main thread) before any hook runs.
    nonisolated(unsafe) public static var on = false
    /// (name, ms, onMain)
    nonisolated(unsafe) public static var spanSink: ((String, Double, Bool) -> Void)?
    /// (url, via "relay" | "direct" | "fast", status, bytes, ms)
    nonisolated(unsafe) public static var netSink: ((URL, String, Int, Int, Double) -> Void)?
    /// Body sampling: every Nth evaluation of a heavy screen's body is timed.
    nonisolated(unsafe) public static var bodyEvery = 4
    nonisolated(unsafe) private static var bodyTicks: [String: Int] = [:]

    public static let signposter = OSSignposter(subsystem: "com.i20i.sport", category: .pointsOfInterest)

    @inline(__always) public static func now() -> Double { CACurrentMediaTime() }

    /// Times `body` (signpost + recorder) when on; otherwise just runs it.
    @inline(__always)
    public static func span<T>(_ name: StaticString, _ body: () throws -> T) rethrows -> T {
        guard on else { return try body() }
        let state = signposter.beginInterval(name, id: signposter.makeSignpostID())
        let t0 = CACurrentMediaTime()
        defer {
            let ms = (CACurrentMediaTime() - t0) * 1000
            signposter.endInterval(name, state)
            spanSink?("\(name)", ms, Thread.isMainThread)
        }
        return try body()
    }

    /// Sampled timing of a SwiftUI body evaluation (main thread only). Counts every evaluation, times every Nth.
    @inline(__always)
    public static func body<V>(_ name: StaticString, _ build: () -> V) -> V {
        guard on, Thread.isMainThread else { return build() }
        let key = "\(name)"
        let n = (bodyTicks[key] ?? 0) &+ 1
        bodyTicks[key] = n
        guard n % max(1, bodyEvery) == 0 else { spanSink?("body." + key + "#n", 0, true); return build() }
        let state = signposter.beginInterval("body", id: signposter.makeSignpostID())
        let t0 = CACurrentMediaTime()
        let v = build()
        signposter.endInterval("body", state)
        spanSink?("body." + key, (CACurrentMediaTime() - t0) * 1000, true)
        return v
    }

    @inline(__always)
    public static func net(_ url: URL?, via: String, status: Int, bytes: Int, since t0: Double) {
        guard on, let url, let sink = netSink else { return }
        sink(url, via, status, bytes, (CACurrentMediaTime() - t0) * 1000)
    }
}
