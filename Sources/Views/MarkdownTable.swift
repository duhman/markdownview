import AppKit

final class MarkdownTable {
    static let maximumCells = 20_000
    static let maximumOutputLength = 2_000_000

    let id: Int
    let stacked: Bool
    var labels: [Int: String] = [:]
    private var grid = NSTextTable()
    private let columns: [PresentationIntent.TableColumn]
    private let size: CGFloat
    private var nextCell = 0

    init(id: Int, columns: [PresentationIntent.TableColumn], size: CGFloat, stacked: Bool) {
        self.id = id
        self.columns = columns
        self.size = size
        self.stacked = stacked
        if stacked { nextCell = columns.count }
        configureGrid()
    }

    private func configureGrid() {
        grid.numberOfColumns = stacked ? 2 : columns.count
        grid.collapsesBorders = true
        grid.setContentWidth(100, type: .percentageValueType)
        grid.setWidth(size * 0.75, type: .absoluteValueType, for: .margin, edge: .maxY)
    }

    // Foundation omits empty cells. AppKit requires each row to contain all
    // columns, otherwise it stretches the remaining values into the wrong places.
    func prepareCell(row: Int, column: Int, style: NSMutableParagraphStyle, in output: NSMutableAttributedString) {
        let index = row * columns.count + column
        fillGaps(until: index, in: output)
        configure(style, row: row, column: column, in: output)
        nextCell = index + 1
    }

    func finishRow(in output: NSMutableAttributedString) {
        if stacked && nextCell == columns.count {
            fillGaps(until: nextCell + columns.count, in: output)
            return
        }
        let remaining = (columns.count - nextCell % columns.count) % columns.count
        fillGaps(until: nextCell + remaining, in: output)
    }

    private func fillGaps(until index: Int, in output: NSMutableAttributedString) {
        while nextCell < index && output.length < Self.maximumOutputLength && !Task.isCancelled {
            let style = NSMutableParagraphStyle()
            configure(style, row: nextCell / columns.count, column: nextCell % columns.count, in: output)
            output.append(
                NSAttributedString(
                    string: "\n",
                    attributes: [
                        .paragraphStyle: style, .font: NSFont.systemFont(ofSize: size * 0.94)
                    ]))
            nextCell += 1
        }
    }

    private func configure(
        _ style: NSMutableParagraphStyle, row: Int, column: Int, in output: NSMutableAttributedString
    ) {
        if stacked {
            // A wide row becomes one two-column table of labeled, selectable values.
            if column == 0, row > 1 {
                output.append(
                    NSAttributedString(string: "\n", attributes: [.font: NSFont.systemFont(ofSize: size * 0.55)]))
                grid = NSTextTable()
                configureGrid()
            }
            let labelStyle = NSMutableParagraphStyle()
            addCell(to: labelStyle, row: column, column: 0, header: true)
            let label = labels[column] ?? "Column \(column + 1)"
            output.append(
                NSAttributedString(
                    string: label + "\n",
                    attributes: [
                        .paragraphStyle: labelStyle, .font: NSFont.systemFont(ofSize: size * 0.91, weight: .semibold),
                        .foregroundColor: NSColor.textColor
                    ]))
            addCell(to: style, row: column, column: 1, header: false)
        } else {
            addCell(to: style, row: row, column: column, header: row == 0)
        }
        switch columns[column].alignment {
        case .right: style.alignment = .right
        case .center: style.alignment = .center
        default: style.alignment = .left
        }
    }

    private func addCell(to style: NSMutableParagraphStyle, row: Int, column: Int, header: Bool) {
        let cell = NSTextTableBlock(table: grid, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
        cell.setWidth(1, type: .absoluteValueType, for: .border)
        cell.setBorderColor(.separatorColor)
        cell.setWidth(size * 0.48, type: .absoluteValueType, for: .padding)
        if !stacked && columns.count >= 4 {
            cell.setWidth(size * 0.32, type: .absoluteValueType, for: .padding, edge: .minX)
            cell.setWidth(size * 0.32, type: .absoluteValueType, for: .padding, edge: .maxX)
        }
        if header { cell.backgroundColor = .quaternaryLabelColor }
        style.textBlocks.insert(cell, at: 0)
        style.paragraphSpacing = 0
        style.lineSpacing = 2
    }
}
