import Foundation
import UniformTypeIdentifiers
import XCTest

@testable import MarkdownViewApp

final class MarkdownDocumentTests: XCTestCase {
    func testReadableAndWritableContentTypesAreStable() {
        let expectedMarkdownType = UTType(importedAs: "net.daringfireball.markdown")

        XCTAssertEqual(MarkdownDocument.readableContentTypes.first, expectedMarkdownType)
        XCTAssertEqual(MarkdownDocument.writableContentTypes.first, expectedMarkdownType)

        XCTAssertTrue(MarkdownDocument.readableContentTypes.contains(.plainText))
        XCTAssertTrue(MarkdownDocument.writableContentTypes.contains(.plainText))
        XCTAssertTrue(MarkdownDocument.readableContentTypes.contains(.text))
        XCTAssertTrue(MarkdownDocument.writableContentTypes.contains(.text))
    }

    func testReadWriteRoundTripPreservesMarkdownText() throws {
        let source = """
            # Notes

            ![diagram](./assets/diagram.png)

            | Task | Status |
            | ---- | ------ |
            | ship | done   |
            """

        let data = Data(source.utf8)
        let document = try MarkdownDocument(file: FileWrapper(regularFileWithContents: data))
        XCTAssertEqual(document.text, source)
        XCTAssertEqual(document.fileWrapper().regularFileContents, data)
    }

    func testPreservesBOMLineEndingsAndUnicodeAcrossEdits() throws {
        let source = "# Café 📝\r\n\r\nA\u{030A}\r\n"
        let data = Data(("\u{FEFF}" + source).utf8)
        var document = try MarkdownDocument(file: FileWrapper(regularFileWithContents: data))
        XCTAssertEqual(document.text, source)
        document.text += "New"
        XCTAssertEqual(document.fileWrapper().regularFileContents, data + Data("New".utf8))
    }

    func testRejectsInvalidUTF8InsteadOfSavingReplacementCharacters() {
        let file = FileWrapper(regularFileWithContents: Data([0x61, 0xC3, 0x28]))
        XCTAssertThrowsError(try MarkdownDocument(file: file)) { error in
            XCTAssertEqual((error as? CocoaError)?.code, .fileReadInapplicableStringEncoding)
        }
    }

    func testRejectsDirectoriesAndAcceptsEmptyFiles() throws {
        XCTAssertThrowsError(try MarkdownDocument(file: FileWrapper(directoryWithFileWrappers: [:])))
        let empty = try MarkdownDocument(file: FileWrapper(regularFileWithContents: Data()))
        XCTAssertEqual(empty.text, "")
        XCTAssertEqual(empty.fileWrapper().regularFileContents, Data())
    }
}
