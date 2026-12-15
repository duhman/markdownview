import AppKit
import Combine

/// Routes document commands to the text views in one window.
@MainActor
final class ReaderNavigation: NSObject, ObservableObject, NSTextViewDelegate {
    // Keep the source buffer, caret, and undo target alive across editor toggles.
    var editorPane: NSScrollView?
    var editor: NSTextView? { editorPane?.documentView as? NSTextView }
    weak var reader: ReadingTextView?
    var tracksScrolling = false
    private var headings: [MarkdownPreview.Heading] { reader?.headings ?? [] }
    @Published private(set) var currentHeadingID: Int?

    func attach(_ view: ReadingTextView, in scrollView: NSScrollView) {
        NotificationCenter.default.removeObserver(self, name: NSView.boundsDidChangeNotification, object: nil)
        reader = view
        view.delegate = self
        let clipView = scrollView.contentView
        clipView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(didScroll), name: NSView.boundsDidChangeNotification, object: clipView
        )
    }

    func find(_ action: NSTextFinder.Action = .showFindInterface) {
        let view: NSTextView?
        let responder = editor?.window?.firstResponder as? NSView
        if let editor, let editorPane, responder?.isDescendant(of: editorPane) == true {
            view = editor
        } else {
            view = reader ?? (editor?.window == nil ? nil : editor)
        }
        guard let view else { return }
        if action == .showFindInterface { view.window?.makeFirstResponder(view) }
        let item = NSMenuItem()
        item.tag = action.rawValue
        view.performFindPanelAction(item)
    }

    func jump(to heading: MarkdownPreview.Heading) {
        guard let reader, NSMaxRange(heading.range) <= reader.textStorage?.length ?? 0,
            let container = reader.textContainer, let layout = reader.layoutManager
        else { return }
        // Force layout near the destination before asking for its exact position.
        // Distant fragments otherwise have estimated origins in a long document.
        reader.scrollRangeToVisible(heading.range)
        let glyphs = layout.glyphRange(forCharacterRange: heading.range, actualCharacterRange: nil)
        let rect = layout.boundingRect(forGlyphRange: glyphs, in: container)
        reader.scroll(NSPoint(x: 0, y: max(0, rect.minY - 4)))
        reader.setSelectedRange(NSRange(location: heading.range.location, length: 0))
        currentHeadingID = heading.id
    }

    @objc func didScroll() {
        guard tracksScrolling, let reader, !reader.isUpdating else { return }
        guard !headings.isEmpty else {
            if currentHeadingID != nil { currentHeadingID = nil }
            return
        }
        let index = reader.characterIndexForInsertion(
            at: CGPoint(
                x: reader.textContainerOrigin.x + 1,
                y: reader.visibleRect.minY + reader.textContainerOrigin.y + 8
            ))
        guard index != NSNotFound else { return }
        var lower = 0
        var upper = headings.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if headings[middle].range.location <= index { lower = middle + 1 } else { upper = middle }
        }
        let next = lower > 0 ? headings[lower - 1].id : nil
        if next != currentHeadingID { currentHeadingID = next }
    }

    func textView(_ textView: NSTextView, clickedOnLink link: Any, at charIndex: Int) -> Bool {
        guard let url = link as? URL else { return true }
        if url.relativeString.hasPrefix("#") {
            if let heading = MarkdownPreview.Heading.matching(url.fragment ?? "", in: headings) {
                jump(to: heading)
            } else {
                NSSound.beep()
            }
        } else if url.isFileURL {
            openLocalDocument(URL(fileURLWithPath: url.path), from: textView.window)
        } else if ["http", "https", "mailto"].contains(url.scheme?.lowercased()) {
            NSWorkspace.shared.open(url)
        }
        return true
    }

    private func openLocalDocument(_ url: URL, from window: NSWindow?) {
        // Opening a Markdown file doesn't grant sandbox access to its neighbors.
        func chooseFile(in window: NSWindow) {
            let panel = NSOpenPanel()
            panel.directoryURL = url.deletingLastPathComponent()
            panel.allowedContentTypes = MarkdownDocument.readableContentTypes
            panel.message = "Select “\(url.lastPathComponent)” to follow the document link."
            panel.beginSheetModal(for: window) { response in
                if response == .OK, let chosen = panel.url { open(chosen, allowRetry: false) }
            }
        }

        func open(_ chosen: URL, allowRetry: Bool) {
            NSDocumentController.shared.openDocument(withContentsOf: chosen, display: true) { _, _, error in
                guard let error else { return }
                if allowRetry, let window, (error as? CocoaError)?.code == .fileReadNoPermission {
                    chooseFile(in: window)
                } else {
                    NSApp.presentError(error)
                }
            }
        }

        if let window, !FileManager.default.isReadableFile(atPath: url.path) {
            chooseFile(in: window)
        } else {
            open(url, allowRetry: true)
        }
    }
}

extension MarkdownPreview.Heading {
    static func matching(_ fragment: String, in headings: [Self]) -> Self? {
        let target = (fragment.removingPercentEncoding ?? fragment).lowercased()
        var used = Set<String>()
        var suffixes: [String: Int] = [:]
        for heading in headings {
            let base = heading.title.lowercased().filter {
                $0.isLetter || $0.isNumber || $0.isWhitespace || $0 == "-" || $0 == "_"
            }.map { $0.isWhitespace ? "-" : String($0) }.joined()
            var slug = base
            while !used.insert(slug).inserted {
                suffixes[base, default: 0] += 1
                slug = "\(base)-\(suffixes[base, default: 0])"
            }
            if slug == target { return heading }
        }
        return nil
    }
}
