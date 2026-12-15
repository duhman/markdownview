import AppKit
import ImageIO
import XCTest

@testable import MarkdownViewApp

final class LocalImageLoaderTests: XCTestCase {
    private var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownView-LocalImageLoader-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        if let folder {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    func testLoadsRelativeRasterImageAndBoundsIt() throws {
        let imageURL = folder.appendingPathComponent("images/wide.png")
        try FileManager.default.createDirectory(
            at: imageURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try writePNG(to: imageURL, width: 2_000, height: 1_000)

        let loader = LocalImageLoader(baseURL: folder)
        let attachment = loader.attachment(for: try requiredURL("images/wide.png"), alt: "Wide image")

        XCTAssertNotNil(attachment?.image)
        XCTAssertEqual(attachment?.bounds.width, 680)
        XCTAssertEqual(attachment?.bounds.height, 340)
        XCTAssertFalse(loader.needsFolderAccess)
        let loaded = try XCTUnwrap(attachment)
        XCTAssertEqual(loaded.image?.accessibilityDescription, "Wide image")
        let small = loaded.attachmentBounds(
            for: nil,
            proposedLineFragment: CGRect(x: 0, y: 0, width: 300, height: 22),
            glyphPosition: .zero,
            characterIndex: 0
        )
        XCTAssertEqual(small.size, CGSize(width: 300, height: 150))
    }

    @MainActor
    func testInlineImageExposesAltTextToAssistiveClients() throws {
        _ = NSApplication.shared
        try writePNG(to: folder.appendingPathComponent("photo.png"), width: 120, height: 60)
        let preview = MarkdownRenderer.render(
            "Before\n\n![A small boat](photo.png)\n\nAfter", baseURL: folder, pointSize: 17)
        let view = ReadingTextView(frame: CGRect(x: 0, y: 0, width: 320, height: 320))
        view.display(preview, pointSize: 17)
        let range = (view.string as NSString).range(of: "\u{fffc}")
        XCTAssertNotEqual(range.location, NSNotFound)
        let accessibleText = try XCTUnwrap(view.accessibilityAttributedString(for: range))
        let image = try XCTUnwrap(
            accessibleText.attribute(.accessibilityAttachment, at: 0, effectiveRange: nil) as? NSAccessibilityElement)
        XCTAssertEqual(image.accessibilityRole(), .image)
        XCTAssertEqual(image.accessibilityLabel(), "A small boat")
        XCTAssertTrue(view.accessibilityChildren()?.contains { $0 as? NSAccessibilityElement === image } == true)
    }

    func testBlocksRemoteAbsoluteTraversalAndSymlinkEscape() throws {
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("MarkdownView-outside-\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: outside) }
        try writePNG(to: outside, width: 20, height: 20)
        try FileManager.default.createSymbolicLink(
            at: folder.appendingPathComponent("escape.png"), withDestinationURL: outside)

        let loader = LocalImageLoader(baseURL: folder)
        let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20"><circle r="5"/></svg>"#
        try svg.write(to: folder.appendingPathComponent("unlisted.svg"), atomically: true, encoding: .utf8)
        XCTAssertNil(loader.attachment(for: try requiredURL("unlisted.svg"), alt: "unsupported file"))
        XCTAssertNil(loader.attachment(for: try requiredURL("https://example.com/image.png"), alt: "remote"))
        XCTAssertNil(loader.attachment(for: URL(fileURLWithPath: outside.path), alt: "absolute"))
        XCTAssertNil(loader.attachment(for: try requiredURL("../\(outside.lastPathComponent)"), alt: "traversal"))
        XCTAssertNil(loader.attachment(for: try requiredURL("escape.png"), alt: "symlink"))
    }

    func testMissingAndUnsavedDocumentsFallBackWithoutAccessPrompt() throws {
        let loader = LocalImageLoader(baseURL: folder)
        XCTAssertNil(loader.attachment(for: try requiredURL("missing.png"), alt: "Missing"))
        XCTAssertFalse(loader.needsFolderAccess)

        let unsaved = LocalImageLoader(baseURL: nil)
        XCTAssertNil(unsaved.attachment(for: try requiredURL("missing.png"), alt: "Missing"))
        XCTAssertFalse(unsaved.needsFolderAccess)
    }

    func testLimitsAttachmentsPerRender() throws {
        let imageURL = folder.appendingPathComponent("image.png")
        try writePNG(to: imageURL, width: 20, height: 20)
        let loader = LocalImageLoader(baseURL: folder)
        let source = try requiredURL("image.png")

        for _ in 0..<12 {
            XCTAssertNotNil(loader.attachment(for: source, alt: "Small image"))
        }
        XCTAssertNil(loader.attachment(for: source, alt: "Small image"))
    }

    private func requiredURL(_ string: String) throws -> URL {
        try XCTUnwrap(URL(string: string))
    }

    private func writePNG(to url: URL, width: Int, height: Int) throws {
        let context = try XCTUnwrap(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
        context.setFillColor(red: 0.1, green: 0.6, blue: 0.65, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, try XCTUnwrap(context.makeImage()), nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
    }
}
