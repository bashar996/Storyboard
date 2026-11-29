import UIKit
import PencilKit
import ImageIO
import SwiftUI
import CryptoKit

/// Image files live next to the board JSON instead of inside it (the web version kept
/// huge data URLs in one IndexedDB record). New files are named by the SHA-256 of their bytes
/// (the same names sync uses on Google Drive), so a name always means the same content and caching is safe.
final class ImageStore: @unchecked Sendable {
    let dir: URL
    private let cache = NSCache<NSString, UIImage>()

    init(dir: URL) {
        self.dir = dir
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        cache.totalCostLimit = 160 * 1024 * 1024
    }

    func url(_ name: String) -> URL { dir.appendingPathComponent(name) }

    @discardableResult
    func write(_ data: Data, ext: String) -> String? {
        let name = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() + "." + ext
        if FileManager.default.fileExists(atPath: url(name).path) { return name }
        do { try data.write(to: url(name), options: .atomic); return name } catch { return nil }
    }

    /// Store a file under a given (content-hash) name, e.g. one downloaded by sync.
    func writeNamed(_ data: Data, _ name: String) {
        guard !FileManager.default.fileExists(atPath: url(name).path) else { return }
        try? data.write(to: url(name), options: .atomic)
    }

    func data(_ name: String?) -> Data? {
        guard let name else { return nil }
        return try? Data(contentsOf: url(name))
    }

    func image(_ name: String?) -> UIImage? {
        guard let name, let d = data(name) else { return nil }
        return UIImage(data: d)
    }

    func drawing(_ name: String?) -> PKDrawing? {
        guard let d = data(name) else { return nil }
        return try? PKDrawing(data: d)
    }

    /// Downsampled, decoded image for display. Cached.
    func thumbnail(_ name: String, maxPixel: CGFloat) -> UIImage? {
        let key = "\(name)|\(Int(maxPixel))" as NSString
        if let hit = cache.object(forKey: key) { return hit }
        guard let src = CGImageSourceCreateWithURL(url(name) as CFURL, nil) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = UIImage(cgImage: cg)
        cache.setObject(img, forKey: key, cost: cg.width * cg.height * 4)
        return img
    }

    func cachedThumbnail(_ name: String, maxPixel: CGFloat) -> UIImage? {
        cache.object(forKey: "\(name)|\(Int(maxPixel))" as NSString)
    }

    /// Delete files no longer referenced by the board (run at launch only, so undo never points at a deleted file).
    func collectGarbage(keeping names: Set<String>) {
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: dir.path) else { return }
        for f in files where !names.contains(f) { try? FileManager.default.removeItem(at: url(f)) }
    }
}

// MARK: - Rendering

enum FrameRenderer {
    /// Downscale to max long edge and JPEG-encode (upload pipeline).
    static func jpegForUpload(_ image: UIImage, maxEdge: CGFloat = 1600, quality: CGFloat = 0.86) -> Data? {
        let s = image.size
        let r = min(1, maxEdge / max(s.width, s.height))
        let size = CGSize(width: (s.width * r).rounded(), height: (s.height * r).rounded())
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1; fmt.opaque = true
        let out = UIGraphicsImageRenderer(size: size, format: fmt).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return out.jpegData(compressionQuality: quality)
    }

    static func coverRect(_ img: CGSize, in size: CGSize) -> CGRect {
        let r = max(size.width / img.width, size.height / img.height)
        let w = img.width * r, h = img.height * r
        return CGRect(x: (size.width - w) / 2, y: (size.height - h) / 2, width: w, height: h)
    }

    /// Paper + photo (cover-fit). The bottom layer of the sketch pad.
    static func background(photo: UIImage?, legacyInk: UIImage?, size: CGSize) -> UIImage {
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            T.sketchPaper.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            if let photo { photo.draw(in: coverRect(photo.size, in: size)) }
            if let legacyInk { legacyInk.draw(in: CGRect(origin: .zero, size: size)) }
        }
    }

    /// Ink as a transparent image at canvas size. Always rendered in light appearance
    /// (PencilKit would otherwise invert ink colours in dark mode).
    static func ink(drawing: PKDrawing?, legacyInk: UIImage?, size: CGSize) -> UIImage {
        var drawn: UIImage?
        if let drawing, !drawing.strokes.isEmpty {
            UITraitCollection(userInterfaceStyle: .light).performAsCurrent {
                drawn = drawing.image(from: CGRect(origin: .zero, size: size), scale: 1)
            }
        }
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1; fmt.opaque = false
        return UIGraphicsImageRenderer(size: size, format: fmt).image { _ in
            legacyInk?.draw(in: CGRect(origin: .zero, size: size))
            drawn?.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func composite(photo: UIImage?, legacyInk: UIImage?, drawing: PKDrawing?, size: CGSize) -> UIImage {
        let inkImg = ink(drawing: drawing, legacyInk: legacyInk, size: size)
        let fmt = UIGraphicsImageRendererFormat()
        fmt.scale = 1; fmt.opaque = true
        return UIGraphicsImageRenderer(size: size, format: fmt).image { ctx in
            T.sketchPaper.setFill()
            ctx.fill(CGRect(origin: .zero, size: size))
            if let photo { photo.draw(in: coverRect(photo.size, in: size)) }
            inkImg.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}

/// Async, cached, downsampled image from the store.
struct StoredImage: View {
    @Environment(BoardStore.self) private var store
    var name: String
    var maxPixel: CGFloat = 640
    @State private var image: UIImage?
    @State private var loadedName: String?

    var body: some View {
        ZStack {
            if let image, loadedName == name {
                Image(uiImage: image).resizable().scaledToFill()
            } else if let hit = store.images.cachedThumbnail(name, maxPixel: maxPixel) {
                Image(uiImage: hit).resizable().scaledToFill()
            }
        }
        .task(id: name) {
            let images = store.images, n = name, mp = maxPixel
            let img = await Task.detached(priority: .userInitiated) { images.thumbnail(n, maxPixel: mp) }.value
            image = img; loadedName = n
        }
    }
}
