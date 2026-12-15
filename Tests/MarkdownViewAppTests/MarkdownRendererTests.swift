import AppKit
import XCTest

@testable import MarkdownViewApp

final class MarkdownRendererTests: XCTestCase {
    private func render(_ source: String, baseURL: URL? = nil, size: CGFloat = 17) -> MarkdownPreview {
        MarkdownRenderer.render(source, baseURL: baseURL, pointSize: size)
    }

    private func attribute<T>(
        _ attributeName: NSAttributedString.Key, at sample: String, in preview: MarkdownPreview,
        file: StaticString = #filePath, line: UInt = #line
    ) throws -> T {
        let position = (preview.text.string as NSString).range(of: sample).location
        guard position != NSNotFound else {
            XCTFail("Missing text: \(sample)", file: file, line: line)
            throw CocoaError(.fileReadCorruptFile)
        }
        let value = preview.text.attribute(attributeName, at: position, effectiveRange: nil)
        return try XCTUnwrap(value as? T, file: file, line: line)
    }

    func testRealTableCellLayoutKeepsEmptyColumnsAndAlignment() throws {
        let preview = render(
            """
            | A | B | C |
            | :- | :-: | -: |
            | left |  | right |
            |  | **middle** |  |

            Outside
            """)
        let table = preview.text
        var cells: [NSTextTableBlock] = []
        table.enumerateAttribute(.paragraphStyle, in: NSRange(location: 0, length: table.length)) { value, _, _ in
            if let cell = (value as? NSParagraphStyle)?.textBlocks.first as? NSTextTableBlock { cells.append(cell) }
        }
        XCTAssertEqual(cells.map(\.startingColumn), [0, 1, 2, 0, 1, 2, 0, 1, 2])
        XCTAssertEqual(cells.map(\.startingRow), [0, 0, 0, 1, 1, 1, 2, 2, 2])
        XCTAssertTrue(cells.allSatisfy { $0.table === cells.first?.table })
        let right: NSParagraphStyle = try attribute(.paragraphStyle, at: "right", in: preview)
        XCTAssertEqual(right.alignment, .right)
        let middle: NSParagraphStyle = try attribute(.paragraphStyle, at: "middle", in: preview)
        XCTAssertEqual(middle.alignment, .center)
        let outside: NSParagraphStyle = try attribute(.paragraphStyle, at: "Outside", in: preview)
        XCTAssertTrue(outside.textBlocks.isEmpty)
        XCTAssertGreaterThanOrEqual(outside.paragraphSpacingBefore, 8)
    }

    func testWideTablesBecomeLabeledRowsWhenSpaceIsLimited() throws {
        let source = """
            | Water | Wind | Notes |
            | --- | --- | --- |
            | 4 °C | | **Ice** |
            | | W | Calm |

            ## After
            """
        let preview = MarkdownRenderer.render(source, baseURL: nil, pointSize: 17, tableCapacity: 2)
        XCTAssertEqual(preview.text.string, "Water\n4 °C\nWind\n\nNotes\nIce\n\nWater\n\nWind\nW\nNotes\nCalm\nAfter\n")
        let bold: NSFont = try attribute(.font, at: "Ice", in: preview)
        XCTAssertTrue(bold.fontDescriptor.symbolicTraits.contains(.bold))
        XCTAssertEqual(preview.headings.first?.range, (preview.text.string as NSString).range(of: "After"))
        XCTAssertTrue(preview.needsTableReflow(to: 3))
        XCTAssertFalse(preview.needsTableReflow(to: 2))
        XCTAssertFalse(render(source).needsTableReflow(to: 4))
        XCTAssertTrue(render(source).needsTableReflow(to: 2))
        XCTAssertFalse(render("No tables").needsTableReflow(to: 2))
    }

    func testAQuotedParagraphAndCodeBlockDoNotLeakIntoFollowingProse() throws {
        let preview = render("> A quote\n\n```\nlet value = 2\n```\n\n---\n\nOutside")
        let quote: NSParagraphStyle = try attribute(.paragraphStyle, at: "A quote", in: preview)
        let code: NSParagraphStyle = try attribute(.paragraphStyle, at: "let value", in: preview)
        let outside: NSParagraphStyle = try attribute(.paragraphStyle, at: "Outside", in: preview)
        XCTAssertTrue(quote.textBlocks.first is NSTextTableBlock)
        XCTAssertTrue(code.textBlocks.first is NSTextTableBlock)
        XCTAssertNotNil(code.textBlocks.first?.backgroundColor)
        XCTAssertTrue(outside.textBlocks.isEmpty)
    }

    func testExcessiveTableExpansionFallsBackToTheCompleteSource() {
        let header = String(repeating: "A", count: 12_000)
        let text =
            "| \(header) | B | C |\n| --- | --- | --- |\n"
            + String(repeating: "| 1 | 2 | 3 |\n", count: 180) + "\nLast line"
        let preview = MarkdownRenderer.render(text, baseURL: nil, pointSize: 17, tableCapacity: 2)
        XCTAssertEqual(preview.mode, .complexTable)
        XCTAssertEqual(preview.text.string, text)
    }

    func testEmptyDocumentsAreNotParseFailures() {
        for source in ["", " ", "\n\n"] {
            let preview = render(source)
            XCTAssertEqual(preview.mode, .formatted)
            XCTAssertEqual(preview.text.length, 0)
        }
    }

    func testParsesMarkdownWithAppleRendererBehavior() throws {
        let preview = render(
            """
            # Heading

            - Item 1
            - Item 2

            ```swift
            let x = 1
            ```

            [Example](https://example.com)
            """)
        let visibleText = preview.text.string
        XCTAssertTrue(visibleText.contains("Heading\n"), "The first list item must start below the heading")
        XCTAssertTrue(visibleText.contains("Item 1\n"), "Items need distinct lines")
        XCTAssertEqual(visibleText, "Heading\n•\tItem 1\n•\tItem 2\nlet x = 1\nExample\n")
        let headingFont: NSFont = try attribute(.font, at: "Heading", in: preview)
        let bodyFont: NSFont = try attribute(.font, at: "Item 1", in: preview)
        let codeFont: NSFont = try attribute(.font, at: "let x", in: preview)
        XCTAssertGreaterThan(headingFont.pointSize, bodyFont.pointSize)
        XCTAssertTrue(codeFont.isFixedPitch)
        let link: URL = try attribute(.link, at: "Example", in: preview)
        XCTAssertEqual(link.absoluteString, "https://example.com")
    }

    func testHeadingRangesTrackUTF16AndFormattedTitles() throws {
        let preview = render("🌊 tide\n\n## **Åland** & *Öar*\n\n\n### Next\n\n```\n# Ignored\n```")
        XCTAssertEqual(preview.headings.map(\.title), ["Åland & Öar", "Next"])
        XCTAssertEqual(preview.headings.map(\.level), [2, 3])
        for heading in preview.headings {
            XCTAssertEqual(preview.text.attributedSubstring(from: heading.range).string, heading.title)
            let style: NSParagraphStyle = try attribute(.paragraphStyle, at: heading.title, in: preview)
            XCTAssertEqual(style.headerLevel, heading.level)
        }
    }

    func testReturningFromANestedListDoesNotRepeatTheParentMarker() throws {
        let preview = render("1. Parent\n   - Nested\n\n   More about the parent.\n2. Next")
        XCTAssertEqual(preview.text.string, "1.\tParent\n•\tNested\nMore about the parent.\n2.\tNext\n")
        let detail: NSParagraphStyle = try attribute(.paragraphStyle, at: "More about", in: preview)
        XCTAssertEqual(detail.firstLineHeadIndent, detail.headIndent)
    }

    func testOrderedNestedAndTaskListMarkersAndHardBreaks() throws {
        let preview = render("3. One\n4. Two\n   - Inner\n\n- [x] Done\n- [ ] Todo\n\nLine  \nnext")
        XCTAssertTrue(preview.text.string.contains("3.\tOne\n4.\tTwo\n•\tInner\n"))
        XCTAssertTrue(preview.text.string.contains("☑\tDone\n☐\tTodo\n"))
        XCTAssertTrue(preview.text.string.contains("Line\nnext"))
        let inner: NSParagraphStyle = try attribute(.paragraphStyle, at: "Inner", in: preview)
        let outer: NSParagraphStyle = try attribute(.paragraphStyle, at: "One", in: preview)
        XCTAssertGreaterThan(inner.firstLineHeadIndent, outer.firstLineHeadIndent)
    }

    func testEmphasisStrikethroughAndZoomPreserveCodeAndLinks() throws {
        let source = "Read **this** *carefully* ~~before~~ `code` [the guide](Guide.md)"
        let folder = URL(fileURLWithPath: "/tmp/example", isDirectory: true)
        let preview = render(source, baseURL: folder, size: 23)
        let bold: NSFont = try attribute(.font, at: "this", in: preview)
        let italic: NSFont = try attribute(.font, at: "carefully", in: preview)
        let inline: NSFont = try attribute(.font, at: "code", in: preview)
        let strike: NSNumber = try attribute(.strikethroughStyle, at: "before", in: preview)
        let link: URL = try attribute(.link, at: "the guide", in: preview)
        XCTAssertTrue(bold.fontDescriptor.symbolicTraits.contains(.bold))
        XCTAssertTrue(italic.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertEqual(bold.pointSize, 23)
        XCTAssertTrue(inline.isFixedPitch)
        XCTAssertEqual(strike.intValue, NSUnderlineStyle.single.rawValue)
        XCTAssertEqual(link.path, "/tmp/example/Guide.md")
    }

    func testFragmentLinksAndDuplicateHeadings() throws {
        let preview = render(
            "[Go](#r%C3%A4ksm%C3%B6rg%C3%A5s-1)\n\n# Räksmörgås\n\n# Räksmörgås", baseURL: URL(fileURLWithPath: "/tmp"))
        let link: URL = try attribute(.link, at: "Go", in: preview)
        XCTAssertEqual(link.relativeString, "#r%C3%A4ksm%C3%B6rg%C3%A5s-1")
        XCTAssertEqual(
            MarkdownPreview.Heading.matching(try XCTUnwrap(link.fragment), in: preview.headings), preview.headings.last)
        XCTAssertNil(MarkdownPreview.Heading.matching("missing", in: preview.headings))
    }

    func testRemoteAndMissingImagesKeepReadableLabelsWithoutFetching() throws {
        let preview = render("![Logo](missing.png) ![Partner](https://example.com/partner.jpg) ![](empty.png)")
        XCTAssertTrue(preview.text.string.contains("Logo"))
        XCTAssertTrue(preview.text.string.contains("Partner"))
        XCTAssertTrue(preview.text.string.contains("empty.png"))
        XCTAssertFalse(preview.needsFolderAccess)
        let link: URL = try attribute(.link, at: "Partner", in: preview)
        XCTAssertEqual(link.absoluteString, "https://example.com/partner.jpg")
        XCTAssertNil(preview.text.attribute(.attachment, at: 0, effectiveRange: nil))
    }

    func testUnsupportedURLSchemesAreInert() {
        let preview = render("[Run](customapp://example) [Other](file:///tmp/file.app) [Script](javascript:demo)")
        XCTAssertEqual(preview.text.string, "Run Other Script\n")
        preview.text.enumerateAttribute(.link, in: NSRange(location: 0, length: preview.text.length)) { link, _, _ in
            XCTAssertNil(link)
        }
    }

    func testLargeDocumentModesKeepTheLastLine() {
        let inline = render("# Header\n\n" + String(repeating: "å", count: 500_000) + "\n**End**")
        XCTAssertEqual(inline.mode, .inlineOnly)
        XCTAssertTrue(inline.text.string.hasPrefix("# Header\n\n"))
        XCTAssertTrue(inline.text.string.hasSuffix("\nEnd"))
        let original = String(repeating: "a", count: MarkdownRenderer.inlinePreviewLimit) + "\n**End**"
        let source = render(original)
        XCTAssertEqual(source.mode, .source)
        XCTAssertEqual(source.text.string, original)
    }
}
