#if canImport(UIKit)
import UIKit

/// Small PNG copies of team logos in the App Group, so widgets and Live Activities
/// (which cannot make network calls for images) can draw them.
public enum LogoStore {
    static var dir: URL {
        let d = AppGroup.containerURL.appendingPathComponent("logos", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    public static func fileName(for url: URL?) -> String? {
        guard let url else { return nil }
        let h = url.absoluteString.unicodeScalars.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1.value) }
        return "\(h).png"
    }

    public static func image(named name: String?) -> UIImage? {
        guard let name else { return nil }
        return UIImage(contentsOfFile: dir.appendingPathComponent(name).path)
    }

    /// Downloads (if needed) and stores a 96 px version. Returns the file name.
    @discardableResult
    public static func ensure(_ url: URL?) async -> String? {
        guard let url, let name = fileName(for: url) else { return nil }
        let path = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: path.path) { return name }
        guard let (data, _) = try? await URLSession.shared.data(from: url), let img = UIImage(data: data) else { return nil }
        let size = CGSize(width: 96, height: 96)
        let renderer = UIGraphicsImageRenderer(size: size)
        let small = renderer.image { _ in
            let r = img.size.width / max(img.size.height, 1)
            let w = r >= 1 ? size.width : size.height * r
            let h = r >= 1 ? size.width / r : size.height
            img.draw(in: CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h))
        }
        try? small.pngData()?.write(to: path, options: .atomic)
        return name
    }
}
#endif
