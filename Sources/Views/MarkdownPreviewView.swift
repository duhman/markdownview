import AppKit
import SwiftUI

struct MarkdownPreviewView: View {
    let preview: MarkdownPreview?
    let navigation: ReaderNavigation
    let pointSize: CGFloat
    @Binding var showEditor: Bool
    let grantFolderAccess: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            if let preview {
                if let message = preview.mode.message {
                    notice(message)
                } else if preview.needsFolderAccess {
                    notice("Some images need access to this document’s folder.", action: grantFolderAccess)
                }

                if preview.text.length == 0 {
                    ContentUnavailableView {
                        Label("Empty Document", systemImage: "doc.text")
                    } description: {
                        Text(
                            showEditor
                                ? "Your Markdown will appear here as you type."
                                : "Open the source editor to start writing.")
                    } actions: {
                        if !showEditor {
                            Button("Show Editor") { showEditor = true }
                        }
                    }
                } else {
                    ReadingPane(preview: preview, navigation: navigation, pointSize: pointSize)
                }
            } else {
                DelayedProgress()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(nsColor: .textBackgroundColor))
    }

    private func notice(_ message: String, action: (() -> Void)? = nil) -> some View {
        HStack {
            Label(message, systemImage: "info.circle")
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            if let action { Button("Choose Folder…", action: action) }
        }
        .font(.callout)
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
        .background(.bar)
    }
}

extension MarkdownPreview.Mode {
    fileprivate var message: String? {
        switch self {
        case .formatted: nil
        case .inlineOnly: "Large document. Inline formatting only. Headings and tables keep their Markdown syntax."
        case .source: "Very large document. Showing the original Markdown for faster reading."
        case .complexTable: "This table is too large to format. Showing the original Markdown."
        case .parseFailure: "Couldn’t format this document. Showing the original Markdown."
        }
    }
}

private struct DelayedProgress: View {
    @State private var visible = false

    var body: some View {
        ProgressView("Formatting document…")
            .controlSize(.small)
            .opacity(visible ? 1 : 0)
            .task {
                do { try await Task.sleep(for: .milliseconds(150)) } catch { return }
                visible = true
            }
    }
}

private struct ReadingPane: NSViewRepresentable {
    let preview: MarkdownPreview
    let navigation: ReaderNavigation
    let pointSize: CGFloat

    func makeNSView(context: Context) -> NSScrollView {
        let view = ReadingTextView()
        view.isEditable = false
        view.isSelectable = true
        view.isRichText = true
        view.usesFindBar = true
        view.isAutomaticLinkDetectionEnabled = false
        view.usesFontPanel = false
        view.drawsBackground = false
        view.setAccessibilityLabel("Markdown preview")
        view.linkTextAttributes = [
            .foregroundColor: NSColor.linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue
        ]
        let scroll = view.wrappingScrollView()
        navigation.attach(view, in: scroll)
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? ReadingTextView, view.rendered !== preview.text else { return }
        view.display(preview, pointSize: pointSize)
        Task { @MainActor in navigation.didScroll() }
    }
}

extension NSTextView {
    func wrappingScrollView() -> NSScrollView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.backgroundColor = .textBackgroundColor
        minSize = .zero
        maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        isVerticallyResizable = true
        isHorizontallyResizable = false
        autoresizingMask = .width
        textContainer?.containerSize = NSSize(width: scroll.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textContainer?.widthTracksTextView = true
        textContainer?.lineFragmentPadding = 0
        layoutManager?.allowsNonContiguousLayout = true
        scroll.documentView = self
        return scroll
    }
}

extension NSRange {
    func clamped(toLength length: Int) -> NSRange {
        let start = min(location, length)
        return NSRange(location: start, length: min(self.length, length - start))
    }
}
