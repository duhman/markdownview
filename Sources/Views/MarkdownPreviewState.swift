import AppKit
import Combine

struct MarkdownPreview {
    enum Mode { case formatted, inlineOnly, source, complexTable, parseFailure }

    struct Heading: Identifiable, Equatable {
        let title: String
        let level: Int
        let range: NSRange
        var id: Int { range.location }
    }

    let text: NSAttributedString
    var headings: [Heading] = []
    var imageLocations: [Int] = []
    var mode: Mode = .formatted
    var needsFolderAccess = false
    var tableColumnCounts: Set<Int> = []
    var tableCapacity = 8

    func needsTableReflow(to capacity: Int) -> Bool {
        tableColumnCounts.contains { ($0 > tableCapacity) != ($0 > capacity) }
    }
}

@MainActor
final class MarkdownPreviewState: ObservableObject {
    typealias Parser = @Sendable (String, URL?, CGFloat, Int) -> sending MarkdownPreview

    @Published private(set) var preview: MarkdownPreview?
    @Published private(set) var isParsing = false

    private let worker = ParseWorker()
    private let debounce: Duration
    private let parser: Parser
    private var parseTask: Task<Void, Never>?

    init(debounce: Duration = .milliseconds(200), parser: @escaping Parser = MarkdownRenderer.render) {
        self.debounce = debounce
        self.parser = parser
    }

    func scheduleParse(
        text: String, baseURL: URL?, pointSize: CGFloat = 17, tableCapacity: Int = 8, immediately: Bool = false
    ) {
        let delay = immediately || parseTask == nil ? .zero : debounce
        parseTask?.cancel()
        if !isParsing { isParsing = true }

        parseTask = Task { [weak self, parser, worker] in
            if delay > .zero {
                do { try await Task.sleep(for: delay) } catch { return }
            }
            guard !Task.isCancelled,
                let result = await worker.parse(
                    text, baseURL: baseURL, pointSize: pointSize, tableCapacity: tableCapacity, parser: parser),
                !Task.isCancelled
            else { return }
            self?.preview = result
            self?.isParsing = false
        }
    }

    func cancel() {
        parseTask?.cancel()
        parseTask = nil
        isParsing = false
    }

    // Foundation parsing is synchronous. Serialize it per window so only the newest
    // pending revision starts when an uninterruptible parse finishes.
    private actor ParseWorker {
        func parse(
            _ text: String, baseURL: URL?, pointSize: CGFloat, tableCapacity: Int, parser: Parser
        ) -> sending MarkdownPreview? {
            guard !Task.isCancelled else { return nil }
            return parser(text, baseURL, pointSize, tableCapacity)
        }
    }
}
