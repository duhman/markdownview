import AppKit
import SwiftUI

struct MarkdownEditorView: NSViewRepresentable {
    @Binding var text: String
    let navigation: ReaderNavigation
    let pointSize: CGFloat

    func makeNSView(context: Context) -> NSScrollView {
        let scroll = navigation.editorPane ?? makeEditor()
        navigation.editorPane = scroll
        let view = navigation.editor
        view?.delegate = context.coordinator
        Task { @MainActor [weak view] in view?.window?.makeFirstResponder(view) }
        return scroll
    }

    private func makeEditor() -> NSScrollView {
        let view = NSTextView()
        view.isRichText = false
        view.usesFontPanel = false
        view.usesInspectorBar = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.smartInsertDeleteEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.allowsUndo = true
        view.usesFindBar = true
        view.textColor = .textColor
        view.backgroundColor = .textBackgroundColor
        view.insertionPointColor = .textColor
        view.textContainerInset = NSSize(width: 20, height: 30)
        view.setAccessibilityLabel("Markdown source")
        view.string = text
        return view.wrappingScrollView()
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? NSTextView else { return }
        context.coordinator.text = $text
        let fontSize = max(12, pointSize - 2)
        if view.font?.pointSize != fontSize {
            view.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        }
        if view.string != text {
            let selection = view.selectedRange()
            view.string = text
            view.setSelectedRange(selection.clamped(toLength: text.utf16.count))
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) { self.text = text }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}
