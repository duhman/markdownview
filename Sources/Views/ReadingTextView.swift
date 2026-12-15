import AppKit

final class ReadingTextView: NSTextView {
    private(set) weak var rendered: NSAttributedString?
    private(set) var headings: [MarkdownPreview.Heading] = []
    private(set) var isUpdating = false
    private var images: [AccessibleImage] = []
    private var headingSearch: HeadingSearch?
    private var readerSize: CGFloat = 17
    private nonisolated static func margin(width: CGFloat, size: CGFloat) -> CGFloat {
        max(width < 460 ? 18 : 32, floor((width - min(850, size * 42)) / 2))
    }

    nonisolated static func tableCapacity(width: CGFloat, size: CGFloat) -> Int {
        let available = width - 2 * margin(width: width, size: size)
        return max(2, Int(available / (size * 4.7)))
    }

    func display(_ preview: MarkdownPreview, pointSize: CGFloat) {
        isUpdating = true
        defer { isUpdating = false }
        let selection = selectedRange().clamped(toLength: preview.text.length)
        let origin = enclosingScrollView?.contentView.bounds.origin ?? .zero
        let anchor = pointSize == readerSize || origin.y <= 0 ? nil : readingPosition()
        readerSize = pointSize
        adjustMargins()
        rendered = preview.text
        headings = preview.headings
        textStorage?.setAttributedString(preview.text)
        setSelectedRange(selection)
        images = preview.imageLocations.compactMap { location in
            guard let alt = preview.text.attribute(.alternateDescription, at: location, effectiveRange: nil) as? String
            else { return nil }
            return AccessibleImage(label: alt, location: location, in: self)
        }
        headingSearch = headings.isEmpty ? nil : HeadingSearch(headings: headings, reader: self)
        if let headingSearch {
            setAccessibilityCustomRotors([
                NSAccessibilityCustomRotor(rotorType: .heading, itemSearchDelegate: headingSearch)
            ])
        } else {
            setAccessibilityCustomRotors([])
        }
        if let anchor, anchor.location < preview.text.length {
            scrollRangeToVisible(NSRange(location: anchor.location, length: 1))
            if let lineTop = lineOrigin(at: anchor.location) {
                scroll(NSPoint(x: 0, y: max(0, lineTop - anchor.distance)))
                return
            }
        }
        if enclosingScrollView != nil { scroll(origin) }
    }

    // Keep the text at the top of the viewport in sight when the type size changes.
    private func readingPosition() -> (location: Int, distance: CGFloat)? {
        let index = characterIndexForInsertion(
            at: CGPoint(x: textContainerOrigin.x + 1, y: visibleRect.minY + textContainerOrigin.y + 8))
        guard let lineTop = lineOrigin(at: index) else { return nil }
        return (index, lineTop - visibleRect.minY)
    }

    private func lineOrigin(at index: Int) -> CGFloat? {
        guard let layoutManager, let textStorage, index < textStorage.length else { return nil }
        let glyph = layoutManager.glyphIndexForCharacter(at: index)
        return layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY + textContainerOrigin.y
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        adjustMargins()
    }

    private func adjustMargins() {
        let margin = Self.margin(width: bounds.width, size: readerSize)
        let inset = NSSize(width: margin, height: bounds.width < 460 ? 20 : 34)
        if textContainerInset != inset { textContainerInset = inset }
    }

    override func accessibilityChildren() -> [Any]? {
        let children = super.accessibilityChildren()
        if window != nil {
            for image in images { image.setAccessibilityFrame(accessibilityFrame(for: image.range)) }
        }
        return images.isEmpty ? children : (children ?? []) + images
    }

    // Keep the text's UTF-16 offsets intact and expose each attachment as a labeled image.
    override func accessibilityAttributedString(for range: NSRange) -> NSAttributedString? {
        let original = super.accessibilityAttributedString(for: range)
        guard !images.isEmpty, let original else { return original }
        let result = NSMutableAttributedString(attributedString: original)
        for image in images where NSLocationInRange(image.range.location, range) {
            let location = image.range.location - range.location
            if location < result.length {
                if window != nil { image.setAccessibilityFrame(accessibilityFrame(for: image.range)) }
                result.addAttribute(
                    .accessibilityAttachment, value: image, range: NSRange(location: location, length: 1))
            }
        }
        return result
    }
}

private final class AccessibleImage: NSAccessibilityElement {
    let range: NSRange

    init(label: String, location: Int, in view: NSTextView) {
        range = NSRange(location: location, length: 1)
        super.init()
        setAccessibilityParent(view)
        setAccessibilityRole(.image)
        setAccessibilityLabel(label)
    }
}

private final class HeadingSearch: NSObject, NSAccessibilityCustomRotorItemSearchDelegate {
    private let headings: [MarkdownPreview.Heading]
    private weak var reader: ReadingTextView?

    init(headings: [MarkdownPreview.Heading], reader: ReadingTextView) {
        self.headings = headings
        self.reader = reader
    }

    func rotor(
        _ rotor: NSAccessibilityCustomRotor, resultFor searchParameters: NSAccessibilityCustomRotor.SearchParameters
    ) -> NSAccessibilityCustomRotor.ItemResult? {
        let forward = searchParameters.searchDirection == .next
        let current = searchParameters.currentItem?.targetRange.location ?? NSNotFound
        let filter = searchParameters.filterString
        let matches: (MarkdownPreview.Heading) -> Bool = { heading in
            let after = current == NSNotFound || (forward ? heading.id > current : heading.id < current)
            return after && (filter.isEmpty || heading.title.localizedStandardContains(filter))
        }
        guard let heading = forward ? headings.first(where: matches) : headings.last(where: matches) else { return nil }
        guard let reader else { return nil }
        let result = NSAccessibilityCustomRotor.ItemResult(targetElement: reader)
        result.targetRange = heading.range
        result.customLabel = heading.title
        return result
    }
}
