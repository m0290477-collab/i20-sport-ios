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
