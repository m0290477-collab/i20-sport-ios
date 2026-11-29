import UIKit
import Vision

// MARK: - Build 10: face-aware framing for round player photos (owner: "cropped too tight, the face fills the circle")
//
// Vision finds the face on the already downsampled picture; the crop is a square that shows head and shoulders,
// with the face at ~47% of the circle's height and the eyes a little above the centre. No face found: a top-centre
// square with 15% padding. Results (the framed picture and its crop rectangle) are cached, so each photo is
// analysed once per launch; the crop rectangles also persist on disk for the next launch.

enum FaceCrop {
    private static let images = NSCache<NSURL, UIImage>()
    private static let lock = NSLock()
    nonisolated(unsafe) private static var rects: [String: CGRect] = loadRects()
    nonisolated(unsafe) private static var dirty = 0

    private static func key(_ url: URL, _ px: Int) -> String { url.absoluteString + "#\(px)" }

    static func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        images.object(forKey: nsKey(url, maxPixel))
    }

    private static func nsKey(_ url: URL, _ px: Int) -> NSURL {
        NSURL(string: url.absoluteString + "#face\(px)") ?? (url as NSURL)
    }

    /// The framed copy of `img` (computed off the main thread, then cached).
    static func framed(_ img: UIImage, url: URL, maxPixel: Int) async -> UIImage {
        if let hit = images.object(forKey: nsKey(url, maxPixel)) { return hit }
        let k = key(url, maxPixel)
        let known = lock.withLock { rects[k] }
        let result: (UIImage, CGRect) = await Task.detached(priority: .utility) { () -> (UIImage, CGRect) in
            let r = known ?? cropRect(img)
            return (render(img, r) ?? img, r)
        }.value
        images.setObject(result.0, forKey: nsKey(url, maxPixel))
        if known == nil {
            let save = lock.withLock { () -> Bool in rects[k] = result.1; dirty += 1; return dirty % 10 == 1 }
            if save { saveRects() }
        }
        return result.0
    }

    /// Square crop in image points (top-left origin). The crop may extend past the picture (transparent padding).
    static func cropRect(_ img: UIImage) -> CGRect {
        let W = img.size.width, H = img.size.height
        guard W > 0, H > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        if let cg = img.cgImage {
            let req = VNDetectFaceRectanglesRequest()
            let handler = VNImageRequestHandler(cgImage: cg, orientation: .up, options: [:])
            if (try? handler.perform([req])) != nil,
               let face = (req.results ?? []).max(by: { $0.boundingBox.width * $0.boundingBox.height < $1.boundingBox.width * $1.boundingBox.height }) {
                let b = face.boundingBox                     // normalised, bottom-left origin
                let fw = b.width * W, fh = b.height * H
                let fx = b.minX * W, fyTop = (1 - b.maxY) * H
                // Face ≈ 47% of the circle; never zoom in past the picture's shorter side × 1.15.
                var side = max(fh, fw) / 0.47
                side = min(side, min(W, H) * 1.15)
                let eyesY = fyTop + fh * 0.42
                let x = fx + fw / 2 - side / 2
                let y = eyesY - side * 0.44                  // eyes a little above the centre
                return CGRect(x: x, y: y, width: side, height: side)
            }
        }
        // No face: top-centre square, 15% padding around it.
        let s = min(W, H)
        let pad = s * 0.15
        return CGRect(x: (W - s) / 2 - pad, y: -pad * 0.4, width: s + 2 * pad, height: s + 2 * pad)
    }

    private static func render(_ img: UIImage, _ r: CGRect) -> UIImage? {
        guard r.width > 1, r.height > 1 else { return nil }
        let side = min(r.width, 600)
        let scale = side / r.width
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
        return renderer.image { _ in
            img.draw(in: CGRect(x: -r.minX * scale, y: -r.minY * scale, width: img.size.width * scale, height: img.size.height * scale))
        }
    }

    // MARK: crop rectangles on disk

    private static var file: URL {
        (FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first ?? URL(fileURLWithPath: NSTemporaryDirectory()))
            .appendingPathComponent("i20-facecrops.json")
    }

    private static func loadRects() -> [String: CGRect] {
        guard let d = try? Data(contentsOf: file), let m = try? JSONDecoder().decode([String: [Double]].self, from: d) else { return [:] }
        var out: [String: CGRect] = [:]
        for (k, v) in m where v.count == 4 { out[k] = CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) }
        return out
    }

    static func saveRects() {
        lock.lock()
        let m = rects.mapValues { [Double($0.minX), Double($0.minY), Double($0.width), Double($0.height)] }
        lock.unlock()
        if let d = try? JSONEncoder().encode(m) { try? d.write(to: file, options: .atomic) }
    }
}
