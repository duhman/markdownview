import AppKit

enum MarkdownRenderer {
    static let fullPreviewLimit = 1_000_000
    static let inlinePreviewLimit = 4_000_000

    static func render(
        _ text: String, baseURL: URL?, pointSize: CGFloat, tableCapacity: Int = 8
    ) -> sending MarkdownPreview {
        guard !text.isEmpty else { return MarkdownPreview(text: NSAttributedString()) }
        let size = text.utf8.count
        guard size <= inlinePreviewLimit else {
            return source(text, pointSize: pointSize, mode: .source)
        }

        let inline = size > fullPreviewLimit
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: inline ? .inlineOnlyPreservingWhitespace : .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        do {
            // Resolve links after parsing so #fragments stay distinguishable from file URLs.
            let parsed = try NSAttributedString(markdown: text, options: options)
            let layout = MarkdownLayout(
                parsed: parsed, baseURL: baseURL, pointSize: pointSize, tableCapacity: tableCapacity)
            return layout.makePreview(inline: inline) ?? source(text, pointSize: pointSize, mode: .complexTable)
        } catch {
            return source(text, pointSize: pointSize, mode: .parseFailure)
        }
    }

    private static func source(_ text: String, pointSize: CGFloat, mode: MarkdownPreview.Mode) -> MarkdownPreview {
        let attributed = NSAttributedString(
            string: text,
            attributes: [
                .font: NSFont.monospacedSystemFont(ofSize: pointSize * 0.9, weight: .regular),
                .foregroundColor: NSColor.textColor
            ])
        return MarkdownPreview(text: attributed, mode: mode)
    }
}

// Foundation encodes block boundaries as presentation intents, often without
// a single newline in the backing string. Rebuild paragraphs before TextKit layout.
private final class MarkdownLayout {
    typealias Attributes = [NSAttributedString.Key: Any]

    private let parsed: NSAttributedString
    private let characters: NSString
    private let baseURL: URL?
    private let images: LocalImageLoader
    private let size: CGFloat
    private let output = NSMutableAttributedString()
    private var headings: [MarkdownPreview.Heading] = []
    private var imageLocations: [Int] = []
    private var lastItemByDepth: [Int: Int] = [:]
    private var table: MarkdownTable?
    private let tableCapacity: Int
    private var tableColumnCounts: Set<Int> = []
    private var tableTooLarge = false

    init(parsed: NSAttributedString, baseURL: URL?, pointSize: CGFloat, tableCapacity: Int) {
        self.tableCapacity = tableCapacity
        self.parsed = parsed
        characters = parsed.string as NSString
        self.baseURL = baseURL
        images = LocalImageLoader(baseURL: baseURL)
        size = pointSize
    }

    func makePreview(inline: Bool) -> MarkdownPreview? {
        let all = NSRange(location: 0, length: parsed.length)
        output.beginEditing()
        if inline {
            appendRuns(in: all, attributes: bodyAttributes, loadImages: false)
        } else {
            parsed.enumerateAttribute(.presentationIntentAttributeName, in: all) { value, range, stop in
                guard !Task.isCancelled else {
                    stop.pointee = true
                    return
                }
                let components = (value as? PresentationIntent)?.components ?? []
                self.appendBlock(components, range: range)
                if self.tableTooLarge { stop.pointee = true }
            }
        }
        table?.finishRow(in: output)
        output.endEditing()
        guard !tableTooLarge, output.length < MarkdownTable.maximumOutputLength || tableColumnCounts.isEmpty else {
            return nil
        }
        return MarkdownPreview(
            text: output, headings: headings, imageLocations: imageLocations,
            mode: inline ? .inlineOnly : .formatted,
            needsFolderAccess: images.needsFolderAccess, tableColumnCounts: tableColumnCounts,
            tableCapacity: tableCapacity
        )
    }

    private lazy var bodyAttributes: Attributes = [
        .font: NSFont.systemFont(ofSize: size),
        .foregroundColor: NSColor.textColor,
        .paragraphStyle: paragraph()
    ]

    private func paragraph(isQuote: Bool = false) -> NSMutableParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = size * 0.23
        style.paragraphSpacing = size * 0.68
        if isQuote {
            let rule = fullWidthBlock()
            rule.setWidth(3, type: .absoluteValueType, for: .border, edge: .minX)
            rule.setBorderColor(.systemTeal)
            rule.setWidth(6, type: .absoluteValueType, for: .margin, edge: .minY)
            rule.setWidth(6, type: .absoluteValueType, for: .margin, edge: .maxY)
            style.paragraphSpacing = 0
            rule.setWidth(14, type: .absoluteValueType, for: .padding, edge: .minX)
            style.textBlocks = [rule]
        }
        return style
    }

    private func appendBlock(_ components: [PresentationIntent.IntentType], range: NSRange) {
        let style = paragraph(isQuote: components.contains { $0.kind == .blockQuote })
        if let table, !components.contains(where: { $0.identity == table.id }) {
            table.finishRow(in: output)
            self.table = nil
            style.paragraphSpacingBefore = size * 0.75
        }
        var attributes = bodyAttributes
        var content = range
        let marker = listMarker(components, content: &content, style: style)
        switch components.first?.kind {
        case .header(let level):
            let scale: [CGFloat] = [1.95, 1.52, 1.24, 1.1, 1, 0.94]
            let fontSize = size * scale[max(0, min(level - 1, scale.count - 1))]
            attributes[.font] = NSFont.systemFont(ofSize: fontSize, weight: level < 3 ? .bold : .semibold)
            style.headerLevel = level
            style.paragraphSpacingBefore = output.length == 0 ? 0 : size * (level < 3 ? 1.05 : 0.65)
            style.paragraphSpacing = size * 0.5
            style.lineSpacing = 2
        case .codeBlock:
            attributes[.font] = NSFont.monospacedSystemFont(ofSize: size * 0.88, weight: .regular)
            let block = fullWidthBlock()
            block.backgroundColor = .quaternaryLabelColor
            block.setWidth(size * 0.78, type: .absoluteValueType, for: .padding)
            block.setWidth(size * 0.7, type: .absoluteValueType, for: .margin, edge: .maxY)
            style.textBlocks.insert(block, at: 0)
            style.paragraphSpacing = 0
            style.lineSpacing = size * 0.16
        case .thematicBreak:
            let rule = fullWidthBlock()
            rule.setWidth(1, type: .absoluteValueType, for: .border, edge: .minY)
            rule.setBorderColor(.separatorColor)
            style.textBlocks.insert(rule, at: 0)
            attributes[.font] = NSFont.systemFont(ofSize: 1)
            content.length = 0
        case .tableCell(let column):
            guard let font = prepareTableCell(components, column: column, content: content, style: style) else {
                return
            }
            attributes[.font] = font
        default:
            break
        }

        attributes[.paragraphStyle] = style
        appendParagraph(content, marker: marker, attributes: attributes, headingLevel: style.headerLevel)
    }

    private func appendParagraph(_ content: NSRange, marker: String, attributes: Attributes, headingLevel: Int) {
        if !marker.isEmpty {
            output.append(NSAttributedString(string: marker, attributes: attributes))
        }
        let start = output.length
        appendRuns(in: content, attributes: attributes, loadImages: true)
        if headingLevel > 0 {
            let headingRange = NSRange(location: start, length: output.length - start)
            let title = output.attributedSubstring(from: headingRange).string
            headings.append(.init(title: title, level: headingLevel, range: headingRange))
        }
        if content.length == 0 || characters.character(at: NSMaxRange(content) - 1) != 10 {
            output.append(NSAttributedString(string: "\n", attributes: attributes))
        }
    }

    private func listMarker(
        _ components: [PresentationIntent.IntentType], content: inout NSRange, style: NSMutableParagraphStyle
    ) -> String {
        var marker = ""
        let items = components.filter { if case .listItem = $0.kind { true } else { false } }
        if let item = items.first, case .listItem(let ordinal) = item.kind {
            let ordered =
                components.first { $0.kind == .orderedList || $0.kind == .unorderedList }?.kind == .orderedList
            if item.identity != lastItemByDepth[items.count] {
                marker = ordered ? "\(ordinal).\t" : "•\t"
                if !ordered && content.length >= 4 {
                    let prefix = characters.substring(with: NSRange(location: content.location, length: 4))
                    if prefix == "[ ] " || prefix.lowercased() == "[x] " {
                        marker = prefix == "[ ] " ? "☐\t" : "☑\t"
                        content.location += 4
                        content.length -= 4
                    }
                }
            }
            let start = CGFloat(items.count - 1) * size * 1.4
            style.headIndent = start + size * (ordered ? 1.8 : 1.35)
            style.firstLineHeadIndent = marker.isEmpty ? style.headIndent : start
            style.tabStops = [NSTextTab(textAlignment: .left, location: style.headIndent)]
            style.paragraphSpacing = size * 0.32
            lastItemByDepth[items.count] = item.identity
        }
        return marker
    }

    private func prepareTableCell(
        _ components: [PresentationIntent.IntentType], column: Int, content: NSRange, style: NSMutableParagraphStyle
    ) -> NSFont? {
        let font = NSFont.systemFont(ofSize: size * 0.94)
        guard components.count >= 3, case .table(let columns) = components[2].kind, columns.indices.contains(column)
        else { return font }
        let row: Int
        if case .tableRow(let index) = components[1].kind { row = index } else { row = 0 }
        // Limit the expansion of sparse rows and repeated labels in narrow panes.
        guard row < MarkdownTable.maximumCells / columns.count, output.length < MarkdownTable.maximumOutputLength else {
            tableTooLarge = true
            return nil
        }
        if table == nil {
            tableColumnCounts.insert(columns.count)
            table = MarkdownTable(
                id: components[2].identity, columns: columns, size: size, stacked: columns.count > tableCapacity
            )
        }
        if row == 0, let table, table.stacked {
            table.labels[column] = characters.substring(with: content)
            return nil
        }
        table?.prepareCell(row: row, column: column, style: style, in: output)
        return row == 0 ? NSFont.systemFont(ofSize: size * 0.94, weight: .semibold) : font
    }

    private func fullWidthBlock() -> NSTextTableBlock {
        let grid = NSTextTable()
        grid.numberOfColumns = 1
        grid.setContentWidth(100, type: .percentageValueType)
        return NSTextTableBlock(table: grid, startingRow: 0, rowSpan: 1, startingColumn: 0, columnSpan: 1)
    }

    private func appendRuns(in range: NSRange, attributes: Attributes, loadImages: Bool) {
        parsed.enumerateAttributes(in: range, options: .longestEffectiveRangeNotRequired) { run, span, stop in
            guard !Task.isCancelled else {
                stop.pointee = true
                return
            }
            let inline = InlinePresentationIntent(
                rawValue: (run[.inlinePresentationIntent] as? NSNumber)?.uintValue ?? 0)
            var style = attributes
            var value = self.characters.substring(with: span)
            self.apply(inline, to: &style)
            if let url = run[.link] as? URL, let destination = self.resolveLink(url) {
                style[.link] = destination
            }
            if let url = run[.imageURL] as? URL {
                if value == "\u{fffc}" { value = url.lastPathComponent.isEmpty ? "Image" : url.lastPathComponent }
                if loadImages, let attachment = self.images.attachment(for: url, alt: value) {
                    self.imageLocations.append(self.output.length)
                    style[.alternateDescription] = value
                    style[.attachment] = attachment
                    value = "\u{fffc}"
                } else {
                    style[.toolTip] = url.relativeString
                    if ["https", "http"].contains(url.scheme?.lowercased()) && style[.link] == nil {
                        style[.link] = url
                    }
                    value = "Image · \(value)"
                }
            }
            self.output.append(NSAttributedString(string: value, attributes: style))
        }
    }

    private func apply(_ inline: InlinePresentationIntent, to style: inout Attributes) {
        if let font = style[.font] as? NSFont {
            if inline.contains(.code) {
                style[.font] = NSFont.monospacedSystemFont(ofSize: font.pointSize * 0.9, weight: .regular)
                style[.backgroundColor] = NSColor.quaternaryLabelColor
            } else if inline.contains(.stronglyEmphasized) || inline.contains(.emphasized) {
                var traits = font.fontDescriptor.symbolicTraits
                if inline.contains(.stronglyEmphasized) { traits.insert(.bold) }
                if inline.contains(.emphasized) { traits.insert(.italic) }
                style[.font] =
                    NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: font.pointSize) ?? font
            }
        }
        if inline.contains(.strikethrough) {
            style[.strikethroughStyle] = NSUnderlineStyle.single.rawValue
        }
    }

    private func resolveLink(_ url: URL) -> URL? {
        if url.relativeString.hasPrefix("#") { return url }
        if let scheme = url.scheme?.lowercased() {
            return ["http", "https", "mailto"].contains(scheme) ? url : nil
        }
        guard let baseURL, url.host == nil,
            ["md", "markdown", "mdown"].contains(url.pathExtension.lowercased())
        else { return nil }
        return URL(string: url.relativeString, relativeTo: baseURL)?.absoluteURL
    }
}
