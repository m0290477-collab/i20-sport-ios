#if canImport(UIKit)
import UIKit

/// Small PNG copies of team logos in the App Group, so widgets and Live Activities
/// (which cannot make network calls for images) can draw them.
public enum LogoStore {
    static var dir: URL {
        let d = AppGroup.containerURL.appendingPathComponent("crests", isDirectory: true)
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

    /// Downloads (if needed) and stores a tiny 64 × 64 px PNG (scale 1, a few KB). Live Activities and widgets
    /// show an image only while it stays small; a full-scale render (288 px at @3x) came out as a grey square
    /// in the Dynamic Island. Returns the file name, which is all the activity attributes carry.
    @discardableResult
    public static func ensure(_ url: URL?) async -> String? {
        guard let url, let name = fileName(for: url) else { return nil }
        let path = dir.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: path.path) { return name }
        var req = URLRequest(url: url, timeoutInterval: 8)
        req.cachePolicy = .returnCacheDataElseLoad
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode ?? 200 < 400,
              let img = UIImage(data: data), img.size.width > 0 else { return nil }
        let side: CGFloat = 64
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1
        fmt.opaque = false
        let small = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: fmt).image { _ in
            let r = img.size.width / max(img.size.height, 1)
            let w = r >= 1 ? side : side * r
            let h = r >= 1 ? side / r : side
            img.draw(in: CGRect(x: (side - w) / 2, y: (side - h) / 2, width: w, height: h))
        }
        guard let png = small.pngData() else { return nil }
        try? png.write(to: path, options: .atomic)
        return name
    }
}
#endif
