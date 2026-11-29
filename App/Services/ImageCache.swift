import SwiftUI
import UIKit
import ImageIO

/// Memory + disk image cache. Logos and headshots are fetched once and decoded off the main thread.
actor ImageCache {
    static let shared = ImageCache()

    nonisolated(unsafe) private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let dir: URL

    /// Images get their own connection pool and a large persistent HTTP cache, so data requests (scoreboards,
    /// team lists) never queue logos behind them.
    nonisolated static let session: URLSession = {
        let c = URLSessionConfiguration.default
        c.httpMaximumConnectionsPerHost = 6
        c.urlCache = URLCache(memoryCapacity: 24 * 1024 * 1024, diskCapacity: 300 * 1024 * 1024, directory: nil)
        c.requestCachePolicy = .returnCacheDataElseLoad
        c.timeoutIntervalForRequest = 12
        return URLSession(configuration: c)
    }()

    /// Background warm-up (league logos + followed crests), at most once a day, low priority.
    nonisolated static func prefetch(_ urls: [URL]) {
        let key = "i20.img.prefetchDay"
        let today = Calendar.current.startOfDay(for: Date()).timeIntervalSince1970
        guard UserDefaults.standard.double(forKey: key) != today else { return }
        UserDefaults.standard.set(today, forKey: key)
        Task.detached(priority: .background) {
            for u in urls { _ = await ImageCache.shared.image(u) }
        }
    }

    init() {
        memory.countLimit = 400
        memory.totalCostLimit = 48 * 1024 * 1024   // decoded bytes; crests/faces are ≤480 px
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("img", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    nonisolated func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    /// Decodes and downsamples in one pass with ImageIO (max 480 px: crests and faces never draw larger
    /// than ~160 pt). Rejects non-image bodies (HTML error pages) instead of handing UIKit corrupt data.
    nonisolated static func decode(_ data: Data, maxPixel: Int = 480) -> UIImage? {
        guard data.count > 64,
              let src = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              CGImageSourceGetCount(src) > 0 else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        return UIImage(cgImage: cg)
    }

    private func file(_ url: URL) -> URL {
        let h = url.absoluteString.unicodeScalars.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1.value) }
        return dir.appendingPathComponent(String(h))
    }

    func image(_ url: URL) async -> UIImage? {
        if let m = memory.object(forKey: url as NSURL) { return m }
        if let t = inFlight[url] { return await t.value }
        let path = file(url)
        let t = Task.detached(priority: .utility) { () -> UIImage? in
            if let d = try? Data(contentsOf: path), let img = ImageCache.decode(d) { return img }
            var req = URLRequest(url: url)
            req.setValue("i20Sport/1.0 (https://i20i.com)", forHTTPHeaderField: "User-Agent") // Wikimedia asks for a UA
            guard let (d, r) = try? await ImageCache.session.data(for: req),
                  (r as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                  let img = ImageCache.decode(d) else { return nil }
            try? d.write(to: path, options: .atomic)
            return img
        }
        inFlight[url] = t
        let img = await t.value
        inFlight[url] = nil
        if let img { memory.setObject(img, forKey: url as NSURL, cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4)) }
        return img
    }
}

/// AsyncImage replacement backed by ImageCache. Tries each URL in order (e.g. FotMob → ESPN),
/// and shows `placeholder` when all fail.
struct CachedImage<Placeholder: View>: View {
    let urls: [URL]
    var contentMode: ContentMode = .fit
    /// For `.fill`: which part of the picture stays in view (faces: `.top`).
    var fillAlignment: Alignment = .center
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(_ url: URL?, contentMode: ContentMode = .fit, fillAlignment: Alignment = .center, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = url.map { [$0] } ?? []
        self.contentMode = contentMode
        self.fillAlignment = fillAlignment
        self.placeholder = placeholder
    }

    init(urls: [URL], contentMode: ContentMode = .fit, fillAlignment: Alignment = .center, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = urls
        self.contentMode = contentMode
        self.fillAlignment = fillAlignment
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let image = image ?? urls.lazy.compactMap({ ImageCache.shared.cached($0) }).first {
                if contentMode == .fill {
                    // Fill without growing the layout: the picture never spills over neighbouring views.
                    Color.clear
                        .overlay(alignment: fillAlignment) {
                            Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                        }
                        .clipped()
                        .transition(.opacity)
                } else {
                    Image(uiImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .transition(.opacity)
                }
            } else {
                placeholder()
            }
        }
        .task(id: urls.first) {
            if urls.contains(where: { ImageCache.shared.cached($0) != nil }) { return }
            for u in urls {
                if let img = await ImageCache.shared.image(u) {
                    withAnimation(.easeInOut(duration: 0.2)) { image = img }
                    return
                }
            }
        }
    }
}

extension CachedImage where Placeholder == Color {
    init(_ url: URL?, contentMode: ContentMode = .fit) {
        self.init(url, contentMode: contentMode) { Color.clear }
    }
}
