import Foundation
import Observation

/// Build 15 (perf, audit #1): one observable box per key. SwiftUI's observation tracks a whole stored property, so a
/// single `[String: Scoreboard]` on the store re-rendered every screen that read ANY key whenever one league polled.
/// With a box per key a view only re-renders when a key it actually read changes.
@MainActor
@Observable
final class SliceBox<Value> {
    var value: Value?
    init() {}
}

@MainActor
final class Slices<Value> {
    private var boxes: [String: SliceBox<Value>] = [:]
    /// Bumped when a key gains or loses its value (readers of `values` observe only this).
    private let keySet = SliceBox<Int>()

    func box(_ key: String) -> SliceBox<Value> {
        if let b = boxes[key] { return b }
        let b = SliceBox<Value>()
        boxes[key] = b
        return b
    }

    subscript(key: String) -> Value? {
        get { box(key).value }
        set {
            let b = box(key)
            let had = b.value != nil
            b.value = newValue
            if had != (newValue != nil) { keySet.value = (keySet.value ?? 0) &+ 1 }
        }
    }

    subscript(key: String, default d: @autoclosure () -> Value) -> Value {
        get { self[key] ?? d() }
        set { self[key] = newValue }
    }

    var values: [Value] {
        _ = keySet.value
        return boxes.values.compactMap { $0.value }
    }

    var keys: [String] {
        _ = keySet.value
        return boxes.compactMap { $0.value.value == nil ? nil : $0.key }
    }
}
