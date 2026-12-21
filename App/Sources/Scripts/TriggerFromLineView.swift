import MudletCore
import SwiftUI

/// Makes a trigger from a line of the game's text (Android's TriggerFromLineScreen): the line's words, each a button
/// that makes it captured, optional or fixed again, two switches, the pattern that comes of them, what it takes from
/// the line and how many of the game's recent lines it matches. Make has the library make the trigger with that
/// pattern, so it runs at once, and its page opens through made, to be named and given what it does.
struct TriggerFromLineView: View {
    let library: ScriptLibrary
    /// The game's recent lines, as they were when the page opened
    let recent: [String]
    let made: (ScriptItemKey) -> Void
    @State private var draft: TriggerFromLine
    // Until the engine answers: a second tap, or a second Return, would make a second trigger
    @State private var making = false
    /// Why the engine would not make it, shown until the next try
    @State private var refusal: EngineRefusal?
    /// How many of the recent lines the pattern matches, counted again only as the draft changes
    @State private var matched = 0

    init(library: ScriptLibrary, line: String, recent: [String], made: @escaping (ScriptItemKey) -> Void) {
        self.library = library
        self.recent = recent
        self.made = made
        _draft = State(initialValue: TriggerFromLine(line))
    }

    var body: some View {
        Form {
            Section {
                Text(verbatim: draft.line.trimmingCharacters(in: .whitespaces))
                    .font(.body.monospaced())
                    .textSelection(.enabled)
            }
            Section {
                WrappingLayout(spacing: 8) {
                    ForEach(Array(draft.words.enumerated()), id: \.offset) { index, word in
                        let role = draft.roles[index]
                        Button {
                            draft = draft.withNextRole(index)
                        } label: {
                            Text(verbatim: role.shows(word))
                                .font(.body.monospaced())
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(
                                    role == .fixed ? Color.secondary.opacity(0.15) : Color.accentColor.opacity(0.25),
                                    in: .capsule)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(Text(verbatim: word))
                        .accessibilityValue(Text(role.title))
                        .accessibilityHint(Text(.lineTriggerWordHint))
                    }
                }
            } header: {
                Text(.lineTriggerWords).sectionHeading()
            } footer: {
                // In the primary colour: a footer's grey falls short of the contrast the accessibility audit asks. The
                // colour, not the hierarchical .primary, which a footer resolves to its own grey
                Text(.lineTriggerWordsFooter).foregroundStyle(Color.primary)
            }
            Section {
                Toggle(isOn: $draft.wholeLine) {
                    Text(.lineTriggerWhole)
                    // Color.primary: in a switch's second line, .primary is grey and fails the audit's contrast
                    Text(.lineTriggerWholeHint).foregroundStyle(Color.primary)
                }
                Toggle(isOn: $draft.wideCaptures) {
                    Text(.lineTriggerWide)
                    Text(.lineTriggerWideHint).foregroundStyle(Color.primary)
                }
            }
            if draft.usable {
                Section {
                    LabeledContent {
                        // LabeledContent's secondary value falls short of the contrast the audit asks
                        Text(draft.pattern.type.title).foregroundStyle(Color.primary)
                    } label: {
                        Text(.lineTriggerPatternType)
                    }
                    Text(verbatim: draft.pattern.text)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Text(.scriptsPatterns).sectionHeading()
                }
                Section {
                    if let captures = draft.captures(draft.line) {
                        ForEach(Array(captures.enumerated()), id: \.offset) { index, capture in
                            LabeledContent {
                                Text(verbatim: capture).font(.body.monospaced()).foregroundStyle(Color.primary)
                            } label: {
                                Text(verbatim: "matches[\(index + 2)]").font(.body.monospaced())
                            }
                        }
                    }
                    Text(.lineTriggerMatchesRecent(matched, recent.count))
                } header: {
                    Text(.lineTriggerTry).sectionHeading()
                }
            } else {
                Text(.lineTriggerUnusable).foregroundStyle(.red)
            }
            if let refusal {
                Text(.scriptsNoticeRefused(refusal.reason)).foregroundStyle(.red)
            }
        }
        .task(id: draft) { matched = draft.matches(recent) }
        .navigationTitle(Text(.lineTriggerTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // Shrunk rather than cut where a long language's words leave it less room than Make Trigger's: the bar's
            // own title cannot shrink. At most the size a bar's title grows to, which the bar's height holds
            ToolbarItem(placement: .principal) {
                Text(.lineTriggerTitle)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityShowsLargeContentViewer()
                    .accessibilityAddTraits(.isHeader)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    making = true
                    refusal = nil
                    if let key = library.addTrigger(name: draft.name, pattern: draft.pattern) {
                        library.shown(.added(key, folder: false))
                        made(key)
                    } else {
                        making = false
                        // Shown on this page rather than in the library's notice bar, which also ends the library's
                        // deletes and closes their pages, which this page has no hold of
                        if case .refused(let why) = library.notices.last {
                            refusal = why
                            library.shown(.refused(why))
                        }
                    }
                } label: {
                    Text(.lineTriggerMake)
                }
                .disabled(!draft.usable || making)
            }
        }
    }
}

extension WordRole {
    var title: LocalizedStringResource {
        switch self {
        case .fixed: .lineTriggerFixed
        case .capture: .lineTriggerCapture
        case .optional: .lineTriggerOptional
        }
    }
}

/// Lays its views out in rows, as wide as the space allows, each row starting on the leading side
struct WrappingLayout: Layout {
    var spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let laidOut = self.rows(width: proposal.width ?? .infinity, subviews: subviews)
        let height = laidOut.map(\.height).reduce(0, +) + spacing * CGFloat(max(laidOut.count - 1, 0))
        return CGSize(width: proposal.width ?? laidOut.map(\.width).max() ?? 0, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in rows(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = fitted(subviews[index], width: bounds.width)
                subviews[index].place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
                x += size.width + spacing
            }
            y += row.height + spacing
        }
    }

    private struct Row {
        var indices: [Int] = []
        var width: CGFloat = 0
        var height: CGFloat = 0
    }

    private func rows(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = []
        var row = Row()
        for index in subviews.indices {
            let size = fitted(subviews[index], width: width)
            if !row.indices.isEmpty && row.width + spacing + size.width > width {
                rows.append(row)
                row = Row()
            }
            row.width += (row.indices.isEmpty ? 0 : spacing) + size.width
            row.height = max(row.height, size.height)
            row.indices.append(index)
        }
        if !row.indices.isEmpty { rows.append(row) }
        return rows
    }

    // A view as wide as it wants, but no wider than a row: a word longer than the row, at the largest text sizes or in
    // a long translation, wraps within it rather than running past its edge
    private func fitted(_ subview: LayoutSubview, width: CGFloat) -> CGSize {
        let ideal = subview.sizeThatFits(.unspecified)
        guard width.isFinite, ideal.width > width else { return ideal }
        return subview.sizeThatFits(ProposedViewSize(width: width, height: nil))
    }
}
