import AppKit
import ImageIO
import UniformTypeIdentifiers

/// One loader per preview. Only downsampled raster files inside the document's
/// directory can be embedded. An unavailable image retains its text label.
final class LocalImageLoader {
    private let folder: URL?
    private var remainingImages = 12
    private(set) var needsFolderAccess = false

    init(baseURL: URL?) {
        folder = baseURL?.standardizedFileURL.resolvingSymlinksInPath()
    }

    func attachment(for source: URL, alt: String) -> NSTextAttachment? {
        guard remainingImages > 0, let folder, folder.isFileURL,
            source.scheme == nil, source.host == nil,
            !source.path.isEmpty, !source.path.hasPrefix("/")
        else { return nil }

        guard FileManager.default.isReadableFile(atPath: folder.path) else {
            needsFolderAccess = true
            return nil
        }
        let url = folder.appendingPathComponent(source.path).standardizedFileURL.resolvingSymlinksInPath()
        guard url.path.hasPrefix(folder.path + "/") else { return nil }
        do {
            let resource = try url.resourceValues(forKeys: [.isRegularFileKey, .isReadableKey])
            guard resource.isRegularFile == true else { return nil }
            guard resource.isReadable == true else {
                needsFolderAccess = true
                return nil
            }
        } catch {
            if (error as? CocoaError)?.code == .fileReadNoPermission { needsFolderAccess = true }
            return nil
        }

        guard let image = thumbnail(at: url) else { return nil }
        remainingImages -= 1
        let attachment = PreviewImageAttachment()
        image.accessibilityDescription = alt
        attachment.image = image
        let scale = min(1, 680 / image.size.width)
        attachment.bounds = NSRect(x: 0, y: 0, width: image.size.width * scale, height: image.size.height * scale)
        return attachment
    }

    private func thumbnail(at url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let identifier = CGImageSourceGetType(source) as String?,
            let type = UTType(identifier),
            [.png, .jpeg, .gif, .heic, .heif, .webP, .tiff, .bmp].contains(where: { type.conforms(to: $0) })
        else { return nil }

        let options: CFDictionary =
            [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1_280,
                kCGImageSourceShouldCacheImmediately: true
            ] as CFDictionary
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}

private final class PreviewImageAttachment: NSTextAttachment {
    override func attachmentBounds(
        for textContainer: NSTextContainer?, proposedLineFragment line: CGRect,
        glyphPosition: CGPoint, characterIndex: Int
    ) -> CGRect {
        guard line.width > 0, line.width < bounds.width else { return bounds }
        return CGRect(x: 0, y: 0, width: line.width, height: bounds.height * line.width / bounds.width)
    }
}
