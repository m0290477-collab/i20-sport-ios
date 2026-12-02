import Foundation

/// Tiny JSON disk cache in the App Group container (shared with the widget).
/// Each entry stores its own write time so callers can do stale-while-revalidate.
public actor DiskCache {
    public static let shared = DiskCache()

    private let dir: URL
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    public init(folder: String = "i20cache") {
        dir = AppGroup.containerURL.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    private struct Envelope<T: Codable>: Codable { let savedAt: Date; let value: T }

    private func url(_ key: String) -> URL {
        let safe = key.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        return dir.appendingPathComponent(safe).appendingPathExtension("json")
    }

    public func read<T: Codable>(_ type: T.Type, key: String) -> (value: T, savedAt: Date)? {
        guard let data = try? Data(contentsOf: url(key)),
              let env = try? decoder.decode(Envelope<T>.self, from: data) else { return nil }
        return (env.value, env.savedAt)
    }

    public func write<T: Codable>(_ value: T, key: String) {
        guard let data = try? encoder.encode(Envelope(savedAt: Date(), value: value)) else { return }
        try? data.write(to: url(key), options: .atomic)
        Self.memoSet(key, value)
    }

    // MARK: b39 synchronous first-frame read (owner: "everything is slow on first open")
    //
    // A screen's first frame draws its last saved data: `peek` reads the same file `read` does, synchronously,
    // once per key per session (then from memory), so a view can show cached content in the frame it is built
    // instead of a placeholder frame followed by a pop-in. The network refresh still runs as before and replaces it.
    private nonisolated(unsafe) static var memo: [String: Any] = [:]
    private nonisolated(unsafe) static var memoMiss: Set<String> = []
    private nonisolated(unsafe) static var memoOrder: [String] = []
    private static let memoLock = NSLock()
    private static let peekDecoder = JSONDecoder()

    nonisolated static func memoSet<T>(_ key: String, _ value: T) {
        memoLock.lock(); defer { memoLock.unlock() }
        if memo[key] == nil { memoOrder.append(key) }
        memo[key] = value
        memoMiss.remove(key)
        if memoOrder.count > 240 { let old = memoOrder.removeFirst(); memo[old] = nil }
    }

    /// Last saved value for `key` (any age), or nil. Synchronous; a miss is remembered until the next write.
    public nonisolated static func peek<T: Codable>(_ type: T.Type, key: String, folder: String = "i20cache") -> T? {
        memoLock.lock()
        if let v = memo[key] as? T { memoLock.unlock(); return v }
        if memoMiss.contains(key) { memoLock.unlock(); return nil }
        memoLock.unlock()
        let safe = key.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        let u = AppGroup.containerURL.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(safe).appendingPathExtension("json")
        guard let data = try? Data(contentsOf: u), let env = try? peekDecoder.decode(Envelope<T>.self, from: data) else {
            memoLock.lock(); memoMiss.insert(key); memoLock.unlock()
            return nil
        }
        memoSet(key, env.value)
        return env.value
    }

    /// b39: raw JSON payloads (relay answers kept as they came), same folder, same envelope time.
    public nonisolated static func peekRaw(_ key: String, folder: String = "i20cache") -> (data: Data, savedAt: Date)? {
        let safe = key.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        let u = AppGroup.containerURL.appendingPathComponent(folder, isDirectory: true).appendingPathComponent(safe).appendingPathExtension("raw")
        guard let data = try? Data(contentsOf: u) else { return nil }
        let at = (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
        return (data, at)
    }
    public nonisolated static func writeRaw(_ data: Data, key: String, folder: String = "i20cache") {
        let safe = key.map { $0.isLetter || $0.isNumber ? String($0) : "_" }.joined()
        let d = AppGroup.containerURL.appendingPathComponent(folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        try? data.write(to: d.appendingPathComponent(safe).appendingPathExtension("raw"), options: .atomic)
    }

    /// Drops entries older than `maxAge` (default 14 days) so the cache never grows without bound.
    public func prune(maxAge: TimeInterval = 14 * 86_400) {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.contentModificationDateKey]) else { return }
        let cutoff = Date().addingTimeInterval(-maxAge)
        for f in files {
            let m = (try? f.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast
            if m < cutoff { try? fm.removeItem(at: f) }
        }
    }
}
