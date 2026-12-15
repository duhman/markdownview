import AppKit
import Synchronization
import XCTest

@testable import MarkdownViewApp

@MainActor
final class MarkdownPreviewStateTests: XCTestCase {
    func testFirstLoadSkipsDebounceAndEditsKeepPreviousPreview() async throws {
        let state = MarkdownPreviewState(debounce: .seconds(60))
        state.scheduleParse(text: "# Original", baseURL: nil)
        try await wait { !state.isParsing }
        let original = try XCTUnwrap(state.preview)
        XCTAssertEqual(original.headings.first?.title, "Original")

        state.scheduleParse(text: "# Changed", baseURL: nil)
        XCTAssertTrue(state.isParsing)
        XCTAssertTrue(original.text === state.preview?.text)
        state.cancel()
        XCTAssertFalse(state.isParsing)
        state.scheduleParse(text: "# Reopened", baseURL: nil)
        try await wait { !state.isParsing }
        XCTAssertEqual(state.preview?.headings.first?.title, "Reopened")
    }

    func testDebounceCoalescesEdits() async throws {
        let calls = Mutex<[String]>([])
        let state = MarkdownPreviewState(debounce: .milliseconds(20)) { text, _, _, _ in
            calls.withLock { $0.append(text) }
            return MarkdownPreview(text: NSAttributedString(string: text))
        }
        state.scheduleParse(text: "initial", baseURL: nil)
        try await wait { !state.isParsing }
        for text in ["one", "two", "three"] { state.scheduleParse(text: text, baseURL: nil) }
        try await wait { !state.isParsing }
        XCTAssertEqual(calls.withLock { $0 }, ["initial", "three"])
        XCTAssertEqual(state.preview?.text.string, "three")
    }

    func testObsoleteWorkNeverOverlapsOrPublishes() async throws {
        let calls = Mutex<[String]>([])
        let finish = DispatchSemaphore(value: 0)
        let state = MarkdownPreviewState(debounce: .zero) { text, _, _, _ in
            calls.withLock { $0.append(text) }
            if text == "slow" { _ = finish.wait(timeout: .now() + 5) }
            return MarkdownPreview(text: NSAttributedString(string: text))
        }
        state.scheduleParse(text: "slow", baseURL: nil)
        try await wait { calls.withLock { !$0.isEmpty } }
        for number in 1...8 {
            state.scheduleParse(text: "\(number)", baseURL: nil)
            await Task.yield()
        }
        XCTAssertNil(state.preview)
        XCTAssertEqual(calls.withLock { $0 }, ["slow"])
        finish.signal()
        try await wait { !state.isParsing }
        XCTAssertEqual(state.preview?.text.string, "8")
        XCTAssertEqual(calls.withLock { $0 }, ["slow", "8"])
    }

    func testLargeMarkdownActuallyFinishesWithAllSections() async throws {
        let sample =
            "# Section\n\nThis is **bold** text with `code` and a [link](https://example.com).\n\n"
            + "- Item A\n- Item B\n\n"
        let state = MarkdownPreviewState()
        state.scheduleParse(text: String(repeating: sample, count: 4_000) + "# End", baseURL: nil)
        try await wait(timeout: .seconds(20)) { !state.isParsing }
        let preview = try XCTUnwrap(state.preview)
        XCTAssertEqual(preview.mode, .formatted)
        XCTAssertEqual(preview.headings.count, 4_001)
        XCTAssertEqual(preview.headings.last?.title, "End")
    }

    private func wait(timeout: Duration = .seconds(5), until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while !condition() {
            if ContinuousClock.now >= deadline {
                XCTFail("Timed out waiting for the preview state")
                return
            }
            try await Task.sleep(for: .milliseconds(5))
        }
    }
}
