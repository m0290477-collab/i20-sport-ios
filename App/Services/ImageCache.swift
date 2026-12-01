import SwiftUI
import UIKit
import ImageIO
import CoreImage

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
        // Build 9: the decoded-file cache below is the disk cache (~200 MB, trimmed); the HTTP cache stays small so
        // the same bytes are not stored twice.
        c.urlCache = URLCache(memoryCapacity: 8 * 1024 * 1024, diskCapacity: 24 * 1024 * 1024, directory: nil)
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

    /// Scroll-ahead warm-up (rows about to appear, the next game's crests): no daily gate, utility priority,
    /// still one in-flight request per URL.
    nonisolated static func warm(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task.detached(priority: .utility) { for u in urls.prefix(24) where ImageCache.shared.cached(u) == nil { _ = await ImageCache.shared.image(u) } }
    }

    /// Build 14 (league-page scroll, owner: NHL Upcoming hitched most): decode-ahead of a whole list's crests at the
    /// size its rows draw them (≤ 48 pt → 160 px), right when the list's data is in. A week of NHL fixtures brings
    /// all 32 crests at once; without this each one was fetched / decoded while its row scrolled in and swapped in
    /// with a fade mid-scroll. Already-decoded crests cost one memory lookup; four decodes run at a time.
    nonisolated static func warmCrests(_ logos: [URL?], maxPixel: Int = 160) {
        var seen = Set<URL>()
        let lists: [[URL]] = logos.compactMap { $0 }.filter { seen.insert($0).inserted }.map { TeamLogo.candidates($0) }
            .filter { l in !l.contains { ImageCache.shared.cached($0, maxPixel: maxPixel) != nil } }
        guard !lists.isEmpty else { return }
        Task.detached(priority: .utility) {
            await withTaskGroup(of: Void.self) { group in
                for w in 0..<4 {
                    group.addTask {
                        var i = w
                        while i < lists.count {
                            for u in lists[i] { if await ImageCache.shared.image(u, maxPixel: maxPixel) != nil { break } }
                            i += 4
                        }
                    }
                }
            }
        }
    }

    /// Build 12: disk warm-up from our photo mirror at a size class (Legends portraits), utility priority, one at a time.
    nonisolated static func warm(_ urls: [URL], maxPixel: Int) {
        guard !urls.isEmpty else { return }
        Task.detached(priority: .utility) {
            for u in urls.prefix(240) where ImageCache.shared.cached(u, maxPixel: maxPixel) == nil { await ImageCache.shared.toDisk(u, maxPixel: maxPixel) }
        }
    }

    /// Keeps the on-disk image files under ~200 MB (oldest first out).
    func trimDisk(limit: Int = 200 * 1024 * 1024) {
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys) else { return }
        var items = files.compactMap { u -> (URL, Date, Int)? in
            guard let v = try? u.resourceValues(forKeys: Set(keys)) else { return nil }
            return (u, v.contentModificationDate ?? .distantPast, v.fileSize ?? 0)
        }
        var total = items.reduce(0) { $0 + $1.2 }
        guard total > limit else { return }
        items.sort { $0.1 < $1.1 }
        for (u, _, size) in items where total > limit * 8 / 10 {
            try? FileManager.default.removeItem(at: u); total -= size
            ImageCache.diskLock.lock(); ImageCache.diskNames.remove(u.lastPathComponent); ImageCache.diskLock.unlock()
        }
    }

    init() {
        memory.countLimit = 400
        memory.totalCostLimit = 96 * 1024 * 1024   // decoded bytes; crests/faces ≤480 px, legend portraits at display size × 3
        dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("img", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let d = dir
        DispatchQueue.global(qos: .utility).async {
            let names = (try? FileManager.default.contentsOfDirectory(atPath: d.path)) ?? []
            ImageCache.diskLock.lock(); ImageCache.diskNames.formUnion(names); ImageCache.diskLock.unlock()
        }
    }

    nonisolated func cached(_ url: URL) -> UIImage? { memory.object(forKey: url as NSURL) }

    /// Decodes and downsamples in one pass with ImageIO (max 480 px: crests and faces never draw larger
    /// than ~160 pt). Rejects non-image bodies (HTML error pages) instead of handing UIKit corrupt data.
    nonisolated static func decode(_ data: Data, maxPixel: Int = 480) -> UIImage? {
        PerfHooks.span("image.decode") { decodeCore(data, maxPixel: maxPixel) }
    }
    nonisolated private static func decodeCore(_ data: Data, maxPixel: Int) -> UIImage? {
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

    /// Build 10: Wikimedia now serves thumbnails only at its standard widths (250, 330, 500, 960, 1280, 1920 px);
    /// any other width ("/480px-") answers HTTP 400, which left stadium and referee photos blank. The request
    /// uses the next standard width up; the cache key stays the original URL.
    nonisolated static func fetchURL(_ url: URL) -> URL {
        let s = url.absoluteString
        guard s.contains("wikimedia.org/"), s.contains("/thumb/"),
              let r = s.range(of: #"/(\d+)px-"#, options: .regularExpression) else { return url }
        let w = Int(s[r].dropFirst().dropLast(3)) ?? 500
        let std = [250, 330, 500, 960, 1280, 1920]
        guard !std.contains(w) else { return url }
        let pick = std.first { $0 >= w } ?? 1920
        return URL(string: s.replacingCharacters(in: r, with: "/\(pick)px-")) ?? url
    }

    /// Build 29: `upload.wikimedia.org/wikipedia/<proj>/a/ab/File.jpg` (an original) → its thumbnail at the next
    /// standard width at or above `maxPixel`. Nil for thumbs, SVG/GIF/TIFF and other hosts.
    nonisolated static func wikiThumb(_ url: URL, maxPixel: Int) -> URL? {
        let s = url.absoluteString
        guard s.hasPrefix("https://upload.wikimedia.org/wikipedia/"), !s.contains("/thumb/"), url.query == nil else { return nil }
        let ext = url.pathExtension.lowercased()
        guard ["jpg", "jpeg", "png", "webp"].contains(ext) else { return nil }
        let parts = url.path.split(separator: "/")   // wikipedia, <proj>, a, ab, File.jpg
        guard parts.count == 5, parts[2].count == 1, parts[3].count == 2 else { return nil }
        let w = [250, 330, 500, 960, 1280, 1920].first { $0 >= maxPixel } ?? 1920
        let name = String(parts[4])
        return URL(string: "https://upload.wikimedia.org/wikipedia/\(parts[1])/thumb/\(parts[2])/\(parts[3])/\(name)/\(w)px-\(name)")
    }

    /// Build 12: our photo mirror on the relay for any Wikimedia-hosted image (s ≤ 480 px for faces and rows,
    /// l ≤ 1280 px for hero portraits). Nil for every other host.
    nonisolated static func mirrorURL(_ url: URL, maxPixel: Int) -> URL? {
        let s = url.absoluteString
        guard s.hasPrefix("https://upload.wikimedia.org/") || s.hasPrefix("https://thumb.wikimedia.org/") else { return nil }
        var allowed = CharacterSet.alphanumerics; allowed.insert(charactersIn: "-._~")
        guard let q = s.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        // Build 27 (owner: Legends / photos slow): a copy resized on the server to the bucket the view draws
        // (w = 120…960 px, JPEG ~q78: Puskás cover 395 KB → 39 KB at 500 px); the relay falls back to its s / l copy.
        if let w = mirrorBucket(maxPixel) { return URL(string: RelayHost.base + "img?s=\(w > 500 ? "l" : "s")&w=\(w)&u=" + q) }
        return URL(string: RelayHost.base + "img?s=\(maxPixel > 600 ? "l" : "s")&u=" + q)
    }
    /// The relay's size buckets (server/b12.js WB). Nil above 960 px (hero originals keep the 1280 px copy).
    nonisolated static func mirrorBucket(_ px: Int) -> Int? {
        guard !B25Legacy.on, !B27Legacy.on, px <= 960 else { return nil }
        return [120, 160, 250, 330, 500, 640, 960].first { $0 >= max(px, 1) }
    }

    /// Build 29 (owner: player photos show initials, then load): names of the image files on disk, so a view can
    /// tell in its first frame (one set lookup, no file access) that its picture is a disk read away and hold the
    /// initials back for that moment.
    nonisolated(unsafe) private static var diskNames = Set<String>()
    nonisolated private static let diskLock = NSLock()
    nonisolated private static func noteOnDisk(_ path: URL) { diskLock.lock(); diskNames.insert(path.lastPathComponent); diskLock.unlock() }
    nonisolated func onDisk(_ url: URL, maxPixel: Int) -> Bool {
        let n = diskPath(url, maxPixel).lastPathComponent
        ImageCache.diskLock.lock(); defer { ImageCache.diskLock.unlock() }
        return ImageCache.diskNames.contains(n)
    }

    /// Mirrored photos are stored per size class (a small face file must never stand in for a hero portrait).
    nonisolated private func diskPath(_ url: URL, _ maxPixel: Int) -> URL {
        if ImageCache.sizedURL(url, maxPixel: maxPixel) != url { return file(URL(string: url.absoluteString + "#w\(ImageCache.espnBucket(maxPixel))") ?? url) }
        return ImageCache.mirrorURL(url, maxPixel: maxPixel) == nil ? file(url)
            : file(URL(string: url.absoluteString + (ImageCache.mirrorBucket(maxPixel).map { "#mirror-w\($0)" } ?? (maxPixel > 600 ? "#mirror-l" : "#mirror-s"))) ?? url)
    }

    /// Build 17 (device: 99 NFL headshots, 26 MB, max decode 120 ms): pictures are asked for at the size they are
    /// drawn. ESPN pictures (`a.espncdn.com/i/…`) go through ESPN's own resizer at our size bucket (600 × 436 px,
    /// 232 KB → 160 px, 19 KB), cached on the relay like every other picture. Other hosts are already small.
    nonisolated static func sizeBucket(_ px: Int) -> Int {
        [96, 160, 240, 320, 480, 640, 960].first { $0 >= px } ?? 960
    }
    /// Build 29 (owner: images heavy): every size goes through the resizer (the old `< 600 px` cliff sent 600 px player
    /// heroes as the full PNG), in finer steps (400 px for the 131 pt player hero: 600×436 232 KB → ~70 KB), and
    /// URLs that already carry a query are handled: a `combiner/i?img=…` URL gets its `w`/`h` set to the bucket
    /// (league logos were asked for at 500 px for 24 pt rows); a plain `/i/…png?…` drops its query into the resizer.
    nonisolated static func espnBucket(_ px: Int) -> Int {
        [96, 160, 240, 320, 400, 480, 640, 960, 1280].first { $0 >= px } ?? 1280
    }
    nonisolated static func sizedURL(_ url: URL, maxPixel: Int) -> URL {
        guard !B25Legacy.on || maxPixel < 600 else { return url }
        guard url.host == "a.espncdn.com", maxPixel > 0 else { return url }
        let w = espnBucket(maxPixel)
        if url.path == "/combiner/i", var c = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let img = c.queryItems?.first(where: { $0.name == "img" })?.value, img.hasPrefix("/") {
            let had = c.queryItems ?? []
            let oldW = had.first { $0.name == "w" }.flatMap { $0.value.flatMap(Int.init) }
            if let oldW, oldW <= w { return url }   // already at or below the size we need
            var items = had.filter { $0.name != "w" && $0.name != "h" }
            items.append(URLQueryItem(name: "w", value: "\(w)"))
            if had.contains(where: { $0.name == "h" }) { items.append(URLQueryItem(name: "h", value: "\(w)")) }
            c.queryItems = items
            return c.url ?? url
        }
        guard url.path.hasPrefix("/i/"), url.path.hasSuffix(".png") || url.path.hasSuffix(".jpg") else { return url }
        return URL(string: "https://a.espncdn.com/combiner/i?img=\(url.path)&w=\(w)") ?? url
    }

    /// Build 17: the decode size for a picture drawn `side` points across (3× screens), in the same buckets.
    nonisolated static func pixels(forSide side: CGFloat) -> Int {
        guard side > 0 else { return 0 }
        return min(480, sizeBucket(Int((side * 3).rounded(.up))))
    }

    /// Build 12: puts a mirrored photo on disk without decoding it (prefetch: no memory churn).
    func toDisk(_ url: URL, maxPixel: Int) async {
        let path = diskPath(url, maxPixel)
        guard !FileManager.default.fileExists(atPath: path.path), let m = ImageCache.mirrorURL(url, maxPixel: maxPixel) else { return }
        if let (d, r) = try? await Upstream.data(from: m, session: ImageCache.session), (r as? HTTPURLResponse)?.statusCode == 200, d.count > 64 {
            try? d.write(to: path, options: .atomic); ImageCache.noteOnDisk(path)
        }
    }

    nonisolated private func file(_ url: URL) -> URL {
        let h = url.absoluteString.unicodeScalars.reduce(UInt64(5381)) { ($0 << 5) &+ $0 &+ UInt64($1.value) }
        return dir.appendingPathComponent(String(h))
    }

    /// Memory key: the URL, plus the decode size when it is not the default 480 px (big portraits).
    nonisolated static func key(_ url: URL, _ maxPixel: Int) -> URL {
        maxPixel == 480 ? url : (URL(string: url.absoluteString + (url.absoluteString.contains("#") ? "" : "#px\(maxPixel)")) ?? url)
    }

    /// Build 13: a smaller request (160 px crests on league pages) is served by the 480 px decode already in memory
    /// (Home, warm-up), so rows scrolling in never wait on a second decode of the same crest.
    nonisolated func cached(_ url: URL, maxPixel: Int) -> UIImage? {
        if let m = memory.object(forKey: ImageCache.key(url, maxPixel) as NSURL) { return m }
        return maxPixel < 480 ? memory.object(forKey: url as NSURL) : nil
    }

    /// Build 25 (owner IMG_9057: crests drew late on every new screen): the same picture decoded at ANY size is good
    /// for the first frame — the closest size at or above the request first, else the largest below it. The exact
    /// size then replaces it if it is sharper (no placeholder frame, no fade).
    nonisolated func cachedAny(_ url: URL, maxPixel: Int) -> UIImage? {
        if B25Legacy.on { return nil }
        let want = maxPixel == 0 ? 160 : maxPixel
        let buckets = [96, 160, 240, 320, 480, 640, 960, 1280]
        for b in buckets where b >= want { if let m = memory.object(forKey: ImageCache.key(url, b) as NSURL) { return m } }
        for b in buckets.reversed() where b < want { if let m = memory.object(forKey: ImageCache.key(url, b) as NSURL) { return m } }
        return nil
    }

    func image(_ url: URL) async -> UIImage? { await image(url, maxPixel: 480) }

    /// `maxPixel` = the largest side it will be drawn at, in pixels (points × screen scale): decoded once at that size.
    func image(_ url: URL, maxPixel: Int) async -> UIImage? {
        let mkey = ImageCache.key(url, maxPixel)
        if let m = cached(url, maxPixel: maxPixel) { return m }
        if let t = inFlight[mkey] { return await t.value }
        // Mirrored photos are stored per size class (a small face file must never stand in for a hero portrait).
        let path = diskPath(url, maxPixel)
        let t = Task.detached(priority: .utility) { () -> UIImage? in
            if let d = try? Data(contentsOf: path), let img = ImageCache.decode(d, maxPixel: maxPixel) { return img }
            // Build 12: Wikimedia-hosted photos come from our own mirror first (two pre-resized sizes, cached for a
            // year); upstream only when the mirror has nothing for it.
            if let m = ImageCache.mirrorURL(url, maxPixel: maxPixel) {
                var mr = URLRequest(url: m)
                mr.timeoutInterval = 4   // build 29: was 8 s; the hedged fetch below takes over sooner
                if let (d, r) = try? await Upstream.data(for: mr, session: ImageCache.session), (r as? HTTPURLResponse)?.statusCode == 200,
                   let img = ImageCache.decode(d, maxPixel: maxPixel) {
                    try? d.write(to: path, options: .atomic); ImageCache.noteOnDisk(path)
                    return img
                }
            }
            // Build 29: relay and original host race (hedged) instead of waiting out the relay; a Wikimedia original
            // is asked for as its standard-width thumbnail first (a mirror miss used to download the multi-MB file).
            var tries = [ImageCache.sizedURL(ImageCache.fetchURL(url), maxPixel: maxPixel)]
            if let t = ImageCache.wikiThumb(url, maxPixel: maxPixel) { tries.insert(t, at: 0) }
            for f in tries {
                var req = URLRequest(url: f)
                req.setValue("i20Sport/1.0 (https://i20i.com)", forHTTPHeaderField: "User-Agent") // Wikimedia asks for a UA
                guard let (d, r) = try? await Upstream.data(for: req, session: ImageCache.session, hedge: true) else { continue }
                let code = (r as? HTTPURLResponse)?.statusCode ?? 200
                if (400..<500).contains(code), code != 429, url.absoluteString.contains("/500-dark/") { DarkCrest.noteMissing(url.absoluteString) }
                guard code < 400,
                      let img = ImageCache.decode(d, maxPixel: maxPixel) else { continue }
                try? d.write(to: path, options: .atomic); ImageCache.noteOnDisk(path)
                return img
            }
            return nil
        }
        inFlight[mkey] = t
        let img = await t.value
        inFlight[mkey] = nil
        if let img { memory.setObject(img, forKey: mkey as NSURL, cost: Int(img.size.width * img.size.height * img.scale * img.scale * 4)) }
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
    /// Decode size in pixels (default 480: crests and faces). Big portraits pass their display size × 3.
    var maxPixel: Int = 480
    /// Build 17: no size given → decoded (and fetched) at the size the view is drawn (measured), max 480 px.
    var autoPx = false
    @State private var side: CGFloat = 0
    private var px: Int { autoPx ? (ImageCache.pixels(forSide: side) == 0 ? 0 : ImageCache.pixels(forSide: side)) : maxPixel }
    @State private var image: UIImage?
    /// Build 13: which request `image` answers — a reused view (rows, launch gate) never shows the previous
    /// URL's picture (it showed Alavés' crest for Real Madrid while the next one loaded).
    @State private var imageKey: String = ""
    private var requestKey: String { (urls.first?.absoluteString ?? "") + "#\(px)" }

    init(_ url: URL?, contentMode: ContentMode = .fit, fillAlignment: Alignment = .center, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = url.map { [$0] } ?? []
        self.contentMode = contentMode
        self.fillAlignment = fillAlignment
        self.placeholder = placeholder
        self.autoPx = true
    }

    init(_ url: URL?, contentMode: ContentMode = .fit, fillAlignment: Alignment = .center, maxPixel: Int, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = url.map { [$0] } ?? []
        self.contentMode = contentMode
        self.fillAlignment = fillAlignment
        self.maxPixel = maxPixel
        self.placeholder = placeholder
    }

    init(urls: [URL], contentMode: ContentMode = .fit, fillAlignment: Alignment = .center, maxPixel: Int, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = urls
        self.contentMode = contentMode
        self.fillAlignment = fillAlignment
        self.maxPixel = maxPixel
        self.placeholder = placeholder
    }

    init(urls: [URL], contentMode: ContentMode = .fit, fillAlignment: Alignment = .center, @ViewBuilder placeholder: @escaping () -> Placeholder) {
        self.urls = urls
        self.contentMode = contentMode
        self.fillAlignment = fillAlignment
        self.placeholder = placeholder
        self.autoPx = true
    }

    /// Build 10: a face picture (fill, top-aligned) is framed around the face (head and shoulders), app-wide.
    /// Big portraits (hero pictures, decoded larger than 480 px) keep their own framing.
    private var faceMode: Bool { !plain && contentMode == .fill && fillAlignment == .top && maxPixel <= 480 }
    /// Build 29: a top-aligned fill that keeps its own framing (player hero at 400 px), no face crop.
    var plain = false
    func plainFraming() -> Self { var c = self; c.plain = true; return c }
    /// Build 29: which request the "hold the placeholder back" window has run out for.
    @State private var holdOverKey: String = ""
    /// The picture is a disk read away (or the size is not measured yet): the first frames stay empty instead of
    /// flashing the initials placeholder, for at most 350 ms.
    private var holdPlaceholder: Bool {
        guard holdOverKey != requestKey, !B25Legacy.on, let u = urls.first else { return false }
        if px == 0 { return true }
        return urls.contains { ImageCache.shared.onDisk($0, maxPixel: px) } || ImageCache.shared.onDisk(u, maxPixel: px)
    }

    /// The picture at the requested size (or the one this view already loaded for this request).
    private var exact: UIImage? {
        if let image, imageKey == requestKey { return image }
        let p = px == 0 ? 480 : px
        if faceMode { return urls.lazy.compactMap { FaceCrop.cached($0, maxPixel: p) }.first }
        return urls.lazy.compactMap { ImageCache.shared.cached($0, maxPixel: p) }.first
    }
    /// Build 25: what to draw now — the exact size, else the same picture at another size already in memory (first
    /// frame, no placeholder). Faces keep their framed crop only.
    private var ready: UIImage? {
        if let e = exact { return e }
        // Build 29: a face whose photo is in memory (any size) draws it at once, top-framed, until its crop is ready
        // (it used to show the initials for that moment).
        if faceMode {
            let p = px == 0 ? 160 : px
            return urls.lazy.compactMap { ImageCache.shared.cached($0, maxPixel: p) ?? ImageCache.shared.cachedAny($0, maxPixel: p) }.first
        }
        return urls.lazy.compactMap { ImageCache.shared.cachedAny($0, maxPixel: px) }.first
    }

    var body: some View {
        // Build 14 (list scroll): a picture already in memory draws as is — no load task is created for it (a week
        // of fixtures is two crests a row, every row that scrolls in used to start and finish two tasks).
        Group { if !faceMode, let image = ready { picture(image).task(id: requestKey) { if exact == nil { await load() } } } else { loading } }
            .onAppear { if B25Legacy.perf { appearedAt = CACurrentMediaTime(); if ready != nil { PerfImg.mark(urls.first, 0) } } }
            .onGeometryChange(for: Int.self) { ImageCache.pixels(forSide: max($0.size.width, $0.size.height)) } action: { v in
                if autoPx, v != ImageCache.pixels(forSide: side) { side = CGFloat(v) / 3 }
            }
    }

    @ViewBuilder
    private func picture(_ image: UIImage) -> some View {
        if contentMode == .fill {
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
    }

    private var loading: some View {
        Group {
            if let image = ready {
                if contentMode == .fill {
                    // Fill without growing the layout: the picture never spills over neighbouring views.
                    Color.clear
                        .overlay(alignment: faceMode && exact != nil ? .center : fillAlignment) {
                            Image(uiImage: image).resizable().interpolation(.high).scaledToFill()
                        }
                        .clipped()
                        .transition(.opacity)
                } else {
                    Image(uiImage: image).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                        .transition(.opacity)
                }
            } else if holdPlaceholder {
                Color.clear
            } else {
                placeholder()
            }
        }
        .task(id: requestKey) { await load() }
        .task(id: "hold" + requestKey) {
            guard holdOverKey != requestKey else { return }
            try? await Task.sleep(for: .milliseconds(350))
            if !Task.isCancelled { holdOverKey = requestKey }
        }
    }

    @State private var appearedAt: CFTimeInterval = 0
    private func load() async {
            let k = requestKey
            let maxPixel = px
            if exact != nil || maxPixel == 0 { return }   // auto size: waits for the first layout
            let started = CACurrentMediaTime()
            for u in urls {
                if let img = await ImageCache.shared.image(u, maxPixel: maxPixel) {
                    guard !Task.isCancelled else { return }
                    imageKey = k
                    guard faceMode else {
                        let had = ready != nil || CACurrentMediaTime() - started < 0.15   // b29: fast disk read: no fade
                        // Build 25: no fade when a picture of it is already showing (it only gets sharper).
                        if had { image = img } else { withAnimation(.easeInOut(duration: 0.2)) { image = img } }
                        if B25Legacy.perf, appearedAt > 0 { PerfImg.mark(u, CACurrentMediaTime() - appearedAt) }
                        return
                    }
                    // Build 10: the photo shows at once (plain top-centre framing); the face-aware crop replaces it
                    // when Vision answers (never holds the picture back).
                    // Build 14 (audit): the quick crop renders off the main thread.
                    let mp = maxPixel
                    let quick = await Task.detached(priority: .userInitiated) { FaceCrop.quick(img, url: u, maxPixel: mp) }.value
                    guard !Task.isCancelled else { return }
                    // Build 29: a photo from memory / disk (fast) just appears; only a network load fades in.
                    if ready != nil || CACurrentMediaTime() - started < 0.15 { image = quick }
                    else { withAnimation(.easeInOut(duration: 0.2)) { image = quick } }
                    let framed = await FaceCrop.framed(img, url: u, maxPixel: maxPixel)
                    if !Task.isCancelled { image = framed }
                    return
                }
            }
    }
}

extension CachedImage where Placeholder == Color {
    init(_ url: URL?, contentMode: ContentMode = .fit) {
        self.init(url, contentMode: contentMode) { Color.clear }
    }
}


/// Build 25 QA: first-paint time per picture kind (debug `-imgperf YES`), printed once per URL.
enum PerfImg {
    nonisolated(unsafe) private static var seen = Set<String>()
    nonisolated static func mark(_ url: URL?, _ secs: CFTimeInterval, kind given: String? = nil) {
        guard let url, !seen.contains(url.absoluteString + (given ?? "")) else { return }
        seen.insert(url.absoluteString + (given ?? ""))
        let s = url.absoluteString
        let kind = given ?? (s.contains("/x/thumb") || s.contains("news") ? "news" : (s.contains("/logos/") || s.contains("teamlogos") || s.contains("combiner") ? "logo" : "other"))
        print("PERF img_\(kind)_ms=\(Int((secs * 1000).rounded())) \(url.lastPathComponent.prefix(40))"); fflush(stdout)
    }
}

/// Build 29 (owner: Legends slow): the blurred backdrops behind small photos are rendered once, off the main thread,
/// from a ~96 px copy of the photo (blur + saturation baked in), and drawn as a plain image — no live full-frame
/// `.blur` in the view tree while paging. The look matches the old live blur (same radius in points, same grade).
enum Backdrop {
    nonisolated(unsafe) private static let memo: NSCache<NSString, UIImage> = { let c = NSCache<NSString, UIImage>(); c.countLimit = 80; return c }()
    nonisolated(unsafe) private static let ctx = CIContext(options: [.cacheIntermediates: false])

    nonisolated static func key(_ id: String, _ size: CGSize, _ blur: CGFloat) -> String {
        "\(id)#\(Int(size.width))x\(Int(size.height))#b\(Int(blur * 10))"
    }
    nonisolated static func cached(_ key: String) -> UIImage? { memo.object(forKey: key as NSString) }

    /// `size`: the frame (points) the backdrop fills (scaledToFill); `blur`: the old `.blur(radius:)` in points.
    static func make(_ img: UIImage, key: String, size: CGSize, blur: CGFloat, saturation: CGFloat) async -> UIImage? {
        if let m = cached(key) { return m }
        let out = await Task.detached(priority: .userInitiated) { render(img, size: size, blur: blur, saturation: saturation) }.value
        if let out { memo.setObject(out, forKey: key as NSString) }
        return out
    }

    nonisolated static func render(_ img: UIImage, size: CGSize, blur: CGFloat, saturation: CGFloat) -> UIImage? {
        guard let cg = img.cgImage, cg.width > 0, cg.height > 0, size.width > 0, size.height > 0 else { return nil }
        let k = min(1, 96 / CGFloat(max(cg.width, cg.height)))
        var ci = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: k, y: k))
        let extent = ci.extent.integral
        // Points per small pixel once the copy fills the frame; the blur radius is converted to small pixels.
        let ptsPerPx = max(size.width / max(extent.width, 1), size.height / max(extent.height, 1))
        let r = Double(blur / max(ptsPerPx, 0.01))
        ci = ci.clampedToExtent().applyingGaussianBlur(sigma: max(0.5, r)).cropped(to: extent)
        ci = ci.applyingFilter("CIColorControls", parameters: [kCIInputSaturationKey: saturation])
        guard let out = ctx.createCGImage(ci, from: extent) else { return nil }
        return UIImage(cgImage: out)
    }
}
