import SwiftUI
import UniformTypeIdentifiers

struct MarkdownDocument: FileDocument {
    var text: String
    private var hasByteOrderMark = false

    private static let markdownType = UTType(importedAs: "net.daringfireball.markdown")
    private static let utf8BOM = Data([0xEF, 0xBB, 0xBF])

    static var readableContentTypes: [UTType] { [markdownType, .plainText, .text] }
    static var writableContentTypes: [UTType] { readableContentTypes }

    init(text: String = "") {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        try self.init(file: configuration.file)
    }

    init(file: FileWrapper) throws {
        guard file.isRegularFile, let data = file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        // Keep a UTF-8 signature out of the first heading, but preserve it on save.
        hasByteOrderMark = data.starts(with: Self.utf8BOM)
        let bytes = hasByteOrderMark ? data.dropFirst(Self.utf8BOM.count) : data
        guard let decoded = String(data: bytes, encoding: .utf8) else {
            throw CocoaError(.fileReadInapplicableStringEncoding)
        }
        text = decoded
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        fileWrapper()
    }

    func fileWrapper() -> FileWrapper {
        var data = hasByteOrderMark ? Self.utf8BOM : Data()
        data.append(contentsOf: text.utf8)
        return FileWrapper(regularFileWithContents: data)
    }
}
