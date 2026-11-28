import SwiftUI
import UIKit

/// Memory + disk image cache. Logos and headshots are fetched once and decoded off the main thread.
actor ImageCache {
    static let shared = ImageCache()

    nonisolated(unsafe) private let memory = NSCache<NSURL, UIImage>()
    private var inFlight: [URL: Task<UIImage?, Never>] = [:]
    private let dir: URL

    init() {
        memory.countLimit = 600
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("img", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    nonisolated func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    private func file(_ url: URL) -> URL {
        let h = url.absoluteString.unicodeScalars.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1.value) }
        return dir.appendingPathComponent(String(h))
    }

    func image(_ url: URL) async -> UIImage? {
        if let m = memory.object(forKey: url as NSURL) { return m }
        if let t = inFlight[url] { return await t.value }
        let path = file(url)
        let t = Task.detached(priority: .utility) { () -> UIImage? in
            if let d = try? Data(contentsOf: path), let img = UIImage(data: d)?.preparingForDisplay() { return img }
            var req = URLRequest(url: url)
            req.setValue("i20Sport/1.0 (https://i20i.com)", forHTTPHeaderField: "User-Agent") // Wikimedia asks for a UA
            guard let (d, r) = try? await URLSession.shared.data(for: req),
                  (r as? HTTPURLResponse)?.statusCode ?? 200 < 400,
                  let img = UIImage(data: d) else { return nil }
            try? d.write(to: path, options: .atomic)
            return img.preparingForDisplay() ?? img
        }
        inFlight[url] = t
        let img = await t.value
        inFlight[url] = nil
        if let img { memory.setObject(img, forKey: url as NSURL) }
        return img
    }
}

/// AsyncImage replacement backed by ImageCache. Tries each URL in order (e.g. FotMob → ESPN),
/// and shows `placeholder` when all fail.
struct CachedImage<Placeholder: View>: View {
    let urls: [URL]
    var contentMode: ContentMode = .fit
    @ViewBuilder var placeholder: () -> Placeholder
    @State private var image: UIImage?

    init(_ url: URL?, contentMode: ContentMode = .fit, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = url.map { [$0] } ?? []
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    init(urls: [URL], contentMode: ContentMode = .fit, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = urls
        self.contentMode = contentMode
        self.placeholder = placeholder
    }

    var body: some View {
        Group {
            if let image = image ?? urls.lazy.compactMap({ ImageCache.shared.cached($0) }).first {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else {
                placeholder()
            }
        }
        .task(id: urls.first) {
            for u in urls {
                if let img = await ImageCache.shared.image(u) { image = img; return }
            }
        }
    }
}

extension CachedImage where Placeholder == Color {
    init(_ url: URL?, contentMode: ContentMode = .fit) {
        self.init(url, contentMode: contentMode) { Color.clear }
    }
}
