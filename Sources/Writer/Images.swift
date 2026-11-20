import AppKit
import ImageIO

/// Inline images for live preview. Images are decoded as small thumbnails (never at full size),
/// cached by path, and evicted under memory pressure, so a note full of photos stays light.
enum ImageCache {
    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "gif", "heic", "webp", "tiff", "tif", "bmp", "svg"]
    /// Widest an inline image is drawn, in points.
    static let maxWidth: CGFloat = 640
    static let maxHeight: CGFloat = 520

    private static let thumbs: NSCache<NSString, NSImage> = {
        let c = NSCache<NSString, NSImage>()
        c.totalCostLimit = 48 * 1024 * 1024   // decoded bytes
        return c
    }()
    private static var sizes: [String: NSSize] = [:]
    private static let lock = NSLock()

    /// The size the image will be drawn at, read from the file header without decoding it.
    static func displaySize(_ url: URL) -> NSSize? {
        lock.lock(); defer { lock.unlock() }
        if let s = sizes[url.path] { return s }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              var w = (props[kCGImagePropertyPixelWidth] as? NSNumber).map({ CGFloat(truncating: $0) }),
              var h = (props[kCGImagePropertyPixelHeight] as? NSNumber).map({ CGFloat(truncating: $0) }),
              w > 0, h > 0 else { return nil }
        if let o = props[kCGImagePropertyOrientation] as? NSNumber, (5...8).contains(o.intValue) { swap(&w, &h) }
        // Pixels are drawn at 2x (Retina), so a screenshot shows at its natural size.
        var size = NSSize(width: w / 2, height: h / 2)
        let scale = min(1, maxWidth / size.width, maxHeight / size.height)
        size = NSSize(width: (size.width * scale).rounded(), height: (size.height * scale).rounded())
        sizes[url.path] = size
        return size
    }

    /// A thumbnail sized for drawing at `size` points on a Retina screen.
    static func thumbnail(_ url: URL, size: NSSize) -> NSImage? {
        let key = url.path as NSString
        if let img = thumbs.object(forKey: key) { return img }
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let px = Int(max(size.width, size.height) * 2)
        let opts: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                     kCGImageSourceCreateThumbnailWithTransform: true,
                                     kCGImageSourceThumbnailMaxPixelSize: px,
                                     kCGImageSourceShouldCacheImmediately: true]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary) else { return nil }
        let img = NSImage(cgImage: cg, size: size)
        thumbs.setObject(img, forKey: key, cost: cg.width * cg.height * 4)
        return img
    }

    /// Drops cached sizes for files that changed on disk.
    static func forget(_ path: String) {
        lock.lock(); sizes[path] = nil; lock.unlock()
        thumbs.removeObject(forKey: path as NSString)
    }
}

extension NSAttributedString.Key {
    /// On an image link drawn inline: the image file's URL.
    static let writerImage = NSAttributedString.Key("WriterImage")
}
