import AppKit
import XCTest

@testable import MarkdownViewApp

final class ReadingTextViewTests: XCTestCase {
    @MainActor
    func testOutlineJumpReachesTheRequestedHeadingUnderLazyLayout() throws {
        _ = NSApplication.shared
        let text = String(repeating: "# Section\n\nSome **formatted** text.\n\n- Item A\n- Item B\n\n", count: 800)
        let preview = MarkdownRenderer.render(text, baseURL: nil, pointSize: 17)
        let reader = ReadingTextView()
        reader.isEditable = false
        let scroll = reader.wrappingScrollView()
        let navigation = ReaderNavigation()
        navigation.attach(reader, in: scroll)
        scroll.frame = NSRect(x: 0, y: 0, width: 900, height: 660)
        reader.setFrameSize(scroll.contentSize)
        navigation.tracksScrolling = true
        reader.display(preview, pointSize: 17)
        try draw(scroll)

        let target = try XCTUnwrap(preview.headings.dropLast(5).last)
        navigation.jump(to: target)
        try draw(scroll)
        let first = reader.characterIndexForInsertion(
            at: CGPoint(
                x: reader.textContainerOrigin.x + 1, y: reader.visibleRect.minY + reader.textContainerOrigin.y + 8)
        )
        XCTAssertEqual(first, target.range.location)
        XCTAssertEqual(navigation.currentHeadingID, target.id)
    }

    @MainActor
    func testResizingTextKeepsTheSameSectionAndSelectionInSight() throws {
        _ = NSApplication.shared
        let text = (1...40).map {
            "## Heading \($0)\n\nA paragraph that will wrap across different lines at different sizes.\n"
        }
        .joined(separator: "\n")
        let preview = MarkdownRenderer.render(text, baseURL: nil, pointSize: 17)
        let view = ReadingTextView()
        let scroll = view.wrappingScrollView()
        scroll.frame = NSRect(x: 0, y: 0, width: 580, height: 420)
        view.setFrameSize(scroll.contentSize)
        let navigation = ReaderNavigation()
        navigation.attach(view, in: scroll)
        view.display(preview, pointSize: 17)
        try draw(scroll)
        let target = preview.headings[20]
        navigation.jump(to: target)
        view.setSelectedRange(target.range)
        try draw(scroll)
        let larger = MarkdownRenderer.render(text, baseURL: nil, pointSize: 24)
        view.display(larger, pointSize: 24)
        try draw(scroll)
        XCTAssertEqual(view.selectedRange(), target.range)
        let first = view.characterIndexForInsertion(
            at: CGPoint(x: view.textContainerOrigin.x + 1, y: view.visibleRect.minY + view.textContainerOrigin.y + 8)
        )
        XCTAssertEqual(first, target.range.location)
    }

    @MainActor
    func testHeadingRotorNavigatesAndFiltersWithoutChangingTextOffsets() throws {
        _ = NSApplication.shared
        let preview = MarkdownRenderer.render("# Start\n\n🌊\n\n## Harbor\n\n### End", baseURL: nil, pointSize: 17)
        let view = ReadingTextView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        view.display(preview, pointSize: 17)
        let rotor = try XCTUnwrap(view.accessibilityCustomRotors().first { $0.type == .heading })
        let searchDelegate = try XCTUnwrap(rotor.itemSearchDelegate)
        let search = NSAccessibilityCustomRotor.SearchParameters()
        search.searchDirection = .next
        search.filterString = ""
        let first = try XCTUnwrap(searchDelegate.rotor(rotor, resultFor: search))
        XCTAssertEqual(first.targetRange, preview.headings[0].range)
        search.currentItem = first
        search.filterString = "end"
        let last = try XCTUnwrap(searchDelegate.rotor(rotor, resultFor: search))
        XCTAssertEqual(last.targetRange, preview.headings[2].range)
        search.searchDirection = .previous
        search.currentItem = last
        search.filterString = ""
        XCTAssertEqual(searchDelegate.rotor(rotor, resultFor: search)?.customLabel, "Harbor")
        view.display(MarkdownRenderer.render("No headings", baseURL: nil, pointSize: 17), pointSize: 17)
        XCTAssertTrue(view.accessibilityCustomRotors().isEmpty)
    }

    @MainActor
    private func draw(_ scroll: NSScrollView) throws {
        scroll.layoutSubtreeIfNeeded()
        let bitmap = try XCTUnwrap(scroll.bitmapImageRepForCachingDisplay(in: scroll.bounds))
        scroll.cacheDisplay(in: scroll.bounds, to: bitmap)
    }
}
