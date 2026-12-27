import SwiftUI

/// A package's description, its Markdown shown as desktop shows it: headings, lists, code and links. A table's rows are
/// lines, as a phone has no room for its columns
struct PackageDescriptionView: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(Array(MarkdownBlock.blocks(of: markdown).enumerated()), id: \.offset) { _, block in
                row(block)
            }
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private func row(_ block: MarkdownBlock) -> some View {
        if block.kind == .rule {
            // Across the page, where in the stack below it would stand upright
            Divider()
        } else if block.marker != nil && !block.text.runs.contains(where: { $0.link != nil }) {
            // Read with its number. Not where it has links, which VoiceOver might then not reach
            line(block).accessibilityElement(children: .combine)
        } else {
            line(block)
        }
    }

    private func line(_ block: MarkdownBlock) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let marker = block.marker {
                Text(verbatim: marker).accessibilityHidden(marker == MarkdownBlock.bullet)
            }
            if block.quoted {
                words(block)
                    .padding(.leading, 11)
                    .overlay(alignment: .leading) { Rectangle().fill(.secondary).frame(width: 3) }
            } else {
                words(block)
            }
        }
        .padding(.leading, CGFloat(max(block.depth - 1, 0)) * 16)
    }

    @ViewBuilder
    private func words(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case .heading(let level):
            Text(block.text)
                .font(level == 1 ? .title3.bold() : level == 2 ? .headline : .subheadline.bold())
                .accessibilityAddTraits(.isHeader)
        case .code:
            Text(block.text).font(.callout.monospaced())
        case .text, .rule:
            Text(block.text)
        }
    }
}

/// A heading, a paragraph, an item of a list or the like, in the order Markdown has them
struct MarkdownBlock: Equatable {
    enum Kind: Equatable {
        case text, code, rule
        case heading(Int)
    }

    var kind: Kind
    var text: AttributedString
    /// The bullet or number of the list's item this starts
    var marker: String?
    /// How many lists it is in
    var depth = 0
    var quoted = false

    static let bullet = "•"

    /// markdown in blocks, or as it is in one where Foundation does not read it
    static func blocks(of markdown: String) -> [MarkdownBlock] {
        guard let parsed = try? AttributedString(markdown: markdown) else {
            return [MarkdownBlock(kind: .text, text: AttributedString(markdown))]
        }
        var blocks: [MarkdownBlock] = []
        // Told apart by the identities Foundation gives them, as an item can hold many paragraphs, and a row many cells
        var begun: Set<Int> = []
        var tableRow: Int?
        var column = 0
        for (intent, range) in parsed.runs[\.presentationIntent] {
            var text = AttributedString(parsed[range])
            text.presentationIntent = nil
            var block = MarkdownBlock(kind: .text, text: text)
            var row: Int?
            var cell = 0
            var item: PresentationIntent.IntentType?
            var markers: [String] = []
            // The innermost first
            for part in intent?.components ?? [] {
                switch part.kind {
                case .header(let level): block.kind = .heading(level)
                case .codeBlock: block.kind = .code
                case .thematicBreak: block.kind = .rule
                case .listItem: item = part
                case .orderedList, .unorderedList:
                    // An item that starts with a list has its own marker before that of the list's first
                    if let item, case .listItem(let ordinal) = item.kind, begun.insert(item.identity).inserted {
                        markers.insert(part.kind == .orderedList ? "\(ordinal)." : bullet, at: 0)
                    }
                    block.depth += 1
                case .blockQuote: block.quoted = true
                case .tableCell(let index): cell = index
                case .tableRow, .tableHeaderRow: row = part.identity
                default: break
                }
            }
            if let row {
                let continues = row == tableRow
                // An empty cell has no text for Foundation to give
                let empty = cell - (continues ? column + 1 : 0)
                block.text = AttributedString(String(repeating: "– · ", count: max(empty, 0))) + text
                (tableRow, column) = (row, cell)
                if continues {
                    blocks[blocks.count - 1].text += AttributedString(" · ") + block.text
                    continue
                }
            }
            if !markers.isEmpty { block.marker = markers.joined(separator: " ") }
            if block.kind == .code { block.text = block.text.withoutLastBreak }
            blocks.append(block)
        }
        return blocks
    }

    /// markdown in words for a row under the package's title, without a heading it starts with, which most often says the
    /// title again, unless that is all of it
    static func summary(of markdown: String) -> String {
        let blocks = blocks(of: markdown).filter { $0.kind != .rule }
        let titled = if blocks.count > 1, case .heading = blocks[0].kind { true } else { false }
        return blocks.dropFirst(titled ? 1 : 0)
            .map { [$0.marker, String($0.text.characters)].compactMap { $0 }.joined(separator: " ") }
            .joined(separator: "\n")
    }
}

extension AttributedString {
    /// A block of code ends with the break after its last line
    fileprivate var withoutLastBreak: AttributedString {
        guard characters.last == "\n" else { return self }
        return AttributedString(self[..<characters.index(before: endIndex)])
    }
}
