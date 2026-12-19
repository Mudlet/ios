import SwiftUI

/// The row below the input line: `leading`, fixed at its start, then a button for each of `pinned`, which `onSend`
/// sends at once. Those scroll sideways when they do not fit, so that a gesture on `leading` never scrolls the row.
/// With nothing in it, the row takes no room.
struct QuickBar<Leading: View>: View {
    let pinned: [String]
    let onSend: (String) -> Void
    @ViewBuilder var leading: Leading
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(spacing: 8) {
            leading
            if !pinned.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(pinned, id: \.self) { command in
                            Button {
                                onSend(command)
                            } label: {
                                // At the accessibility sizes a command wraps in a wider button, or it would be cut
                                // to a letter or two
                                Text(verbatim: command)
                                    .lineLimit(typeSize.isAccessibilitySize ? 3 : 1)
                                    .truncationMode(.tail)
                                    .frame(maxWidth: typeSize.isAccessibilitySize ? 280 : 160)
                                    .frame(minHeight: 44)
                            }
                            .buttonStyle(.bordered)
                            .accessibilityLabel(Text(.pinnedCommand(command)))
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .accessibilityIdentifier("quickBar")
            }
        }
    }
}
