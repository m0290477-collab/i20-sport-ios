import UserNotifications
import ImageIO
import UniformTypeIdentifiers
import CoreGraphics

/// Build 41: rich alerts. The relay sends `image` (and an optional `image2` fallback) with mutable-content: the
/// picture is downloaded (https only, small), downsized and attached, so iOS shows it as the thumbnail on the right
/// and big on long-press. A crest / logo with transparency is laid on a white rounded tile (approved mockups).
/// Time-out safe: whatever happens, the original text alert is delivered (never dropped, never blank).
final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var best: UNMutableNotificationContent?
    private var task: Task<Void, Never>?
    private var done = false
    private let lock = NSLock()

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        guard let content = request.content.mutableCopy() as? UNMutableNotificationContent else { contentHandler(request.content); return }
        best = content
        let info = content.userInfo
        // Game alerts get the long-press actions even when the relay left the category out.
        if content.categoryIdentifier.isEmpty, info["eventId"] != nil, info["league"] != nil { content.categoryIdentifier = "i24.game" }
        let urls = ["image", "image2"].compactMap { (info[$0] as? String).flatMap(URL.init(string:)) }.filter { $0.scheme == "https" }
        guard !urls.isEmpty else { finish(); return }
        task = Task { [weak self] in
            for u in urls {
                if Task.isCancelled { break }
                if let a = await Self.attachment(u) { content.attachments = [a]; break }
            }
            self?.finish()
        }
    }

    override func serviceExtensionTimeWillExpire() {
        task?.cancel()
        finish()   // text-only (or whatever is attached by now)
    }

    private func finish() {
        lock.lock(); defer { lock.unlock() }
        guard !done, let best, let handler else { return }
        done = true
        handler(best)
    }

    /// Download (≤ 8 s, ≤ 4 MB), downsize to ≤ 600 px, write a temp file, wrap as an attachment.
    static func attachment(_ url: URL) async -> UNNotificationAttachment? {
        var req = URLRequest(url: url); req.timeoutInterval = 8
        req.setValue("image/*", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await URLSession.shared.data(for: req), let h = resp as? HTTPURLResponse,
              h.statusCode == 200, data.count > 64, data.count < 4_000_000 else { return nil }
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true,
                    kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 600] as CFDictionary) else { return nil }
        // Transparent square-ish picture = crest / league logo → white tile; transparent cut-out portrait (headshot) →
        // laid on a soft light backdrop at its own size (no padding, the face stays big).
        let squareish = Double(max(img.width, img.height)) / Double(max(min(img.width, img.height), 1)) < 1.15
        let out = hasAlpha(img) ? ((squareish ? tile(img) : backdrop(img)) ?? img) : img
        let opaque = !hasAlpha(out)
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let file = dir.appendingPathComponent(opaque ? "image.jpg" : "image.png")
        let type = (opaque ? UTType.jpeg : UTType.png).identifier as CFString
        guard let dst = CGImageDestinationCreateWithURL(file as CFURL, type, 1, nil) else { return nil }
        CGImageDestinationAddImage(dst, out, opaque ? [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary : nil)
        guard CGImageDestinationFinalize(dst) else { return nil }
        return try? UNNotificationAttachment(identifier: "image", url: file,
                                             options: [UNNotificationAttachmentOptionsTypeHintKey: opaque ? UTType.jpeg.identifier : UTType.png.identifier])
    }

    static func hasAlpha(_ img: CGImage) -> Bool {
        switch img.alphaInfo { case .none, .noneSkipFirst, .noneSkipLast: return false; default: return true }
    }

    static func backdrop(_ img: CGImage) -> CGImage? {
        guard let ctx = CGContext(data: nil, width: img.width, height: img.height, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 0.87, green: 0.89, blue: 0.91, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: img.width, height: img.height))
        ctx.draw(img, in: CGRect(x: 0, y: 0, width: img.width, height: img.height))
        return ctx.makeImage()
    }

    /// A transparent crest / logo centred on a white square with a margin (thumbnail reads like the mockup).
    static func tile(_ img: CGImage) -> CGImage? {
        let side = 600, pad = 0.16
        guard let ctx = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: side, height: side))
        let box = Double(side) * (1 - 2 * pad)
        let w = Double(img.width), h = Double(img.height)
        let k = min(box / max(w, 1), box / max(h, 1))
        let dw = w * k, dh = h * k
        ctx.interpolationQuality = .high
        ctx.draw(img, in: CGRect(x: (Double(side) - dw) / 2, y: (Double(side) - dh) / 2, width: dw, height: dh))
        return ctx.makeImage()
    }
}
