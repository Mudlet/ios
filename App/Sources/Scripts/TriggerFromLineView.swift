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
                Text(.lineTriggerWords)
            } footer: {
                Text(.lineTriggerWordsFooter)
            }
            Section {
                Toggle(isOn: $draft.wholeLine) {
                    Text(.lineTriggerWhole)
                    Text(.lineTriggerWholeHint)
                }
                Toggle(isOn: $draft.wideCaptures) {
                    Text(.lineTriggerWide)
                    Text(.lineTriggerWideHint)
                }
            }
            if draft.usable {
                Section {
                    LabeledContent {
                        Text(draft.pattern.type.title)
                    } label: {
                        Text(.lineTriggerPatternType)
                    }
                    Text(verbatim: draft.pattern.text)
                        .font(.body.monospaced())
                        .textSelection(.enabled)
                } header: {
                    Text(.scriptsPatterns)
                }
                Section {
                    if let captures = draft.captures(draft.line) {
                        ForEach(Array(captures.enumerated()), id: \.offset) { index, capture in
                            LabeledContent {
                                Text(verbatim: capture).font(.body.monospaced())
                            } label: {
                                Text(verbatim: "matches[\(index + 2)]").font(.body.monospaced())
                            }
                        }
                    }
                    Text(.lineTriggerMatchesRecent(recent.count { draft.captures($0) != nil }, recent.count))
                } header: {
                    Text(.lineTriggerTry)
                }
            } else {
                Text(.lineTriggerUnusable).foregroundStyle(.red)
            }
        }
        // The library's notices, as on its own screens: a refusal to make the trigger shows here. A trigger made opens
        // its page at once instead, so the bar has nowhere to go
        .safeAreaInset(edge: .bottom) {
            ScriptNoticeBar(library: library, path: .constant([]))
        }
        // Back from the page of the trigger made, Make is for another
        .onAppear { making = false }
        .navigationTitle(Text(.lineTriggerTitle))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .confirmationAction) {
                Button {
                    making = true
                    if let key = library.addTrigger(name: draft.name, pattern: draft.pattern) {
                        library.shown(.added(key, folder: false))
                        made(key)
                    } else {
                        making = false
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
