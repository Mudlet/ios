import MudletCore
import SwiftUI
import UIKit

/// The profile's error console (Android's ErrorConsoleScreen): each Lua error, printError() and debugc() its scripts
/// raised since it loaded or was cleared, the newest at the foot, with what raised it. An entry whose item the library
/// has opens that item's page. VoiceOver says each new error once while it shows.
struct ErrorConsoleView: View {
    let errors: ErrorConsole
    let library: ScriptLibrary
    @Binding var path: [ScriptRoute]

    var body: some View {
        ScrollViewReader { reader in
            List(errors.entries, id: \.n) { entry in
                if let key = ErrorConsole.item(entry) {
                    NavigationLink(value: ScriptRoute.item(key)) {
                        EntryView(entry: entry)
                    }
                } else {
                    EntryView(entry: entry)
                }
            }
            .overlay {
                if errors.entries.isEmpty {
                    ContentUnavailableView {
                        Text(.errorsEmpty)
                    }
                }
            }
            .onAppear {
                if let last = errors.entries.last { reader.scrollTo(last.n, anchor: .bottom) }
                errors.markSeen()
            }
            .onChange(of: errors.entries.last?.n) { _, last in
                guard let last else { return }
                withAnimation { reader.scrollTo(last, anchor: .bottom) }
                let fresh = errors.entries.filter { !$0.debug }.suffix(errors.unseen)
                if let newest = fresh.last {
                    AccessibilityNotification.Announcement(String(localized: .errorsAnnounce(newest.message))).post()
                }
                errors.markSeen()
            }
        }
        .navigationTitle(Text(.errorsTitle))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu {
                    Button {
                        UIPasteboard.general.string = errors.entries.map { Self.copyText($0) }.joined(separator: "\n\n")
                    } label: {
                        Label {
                            Text(.errorsCopyAll)
                        } icon: {
                            Image(systemName: "doc.on.doc")
                        }
                    }
                    Button(role: .destructive) {
                        errors.clear()
                    } label: {
                        Label {
                            Text(.errorsClear)
                        } icon: {
                            Image(systemName: "trash")
                        }
                    }
                } label: {
                    Label {
                        Text(.errorsMore)
                    } icon: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
                .disabled(errors.entries.isEmpty)
            }
        }
    }

    static func copyText(_ entry: ErrorConsoleEntry) -> String {
        [heading(entry), source(entry), entry.message].compactMap { $0 }.joined(separator: "\n")
    }

    static func heading(_ entry: ErrorConsoleEntry) -> String {
        let time = Date(timeIntervalSince1970: Double(entry.at) / 1000).formatted(date: .omitted, time: .standard)
        return String(localized: entry.debug ? LocalizedStringResource.errorsDebugAt(time) : .errorsErrorAt(time))
    }

    /// What raised it: the item and its Lua function, the event whose handler it was, and the line of its Lua
    static func source(_ entry: ErrorConsoleEntry) -> String? {
        var parts: [String] = []
        if !entry.object.isEmpty { parts.append(entry.object) }
        if !entry.function.isEmpty { parts.append(String(localized: .errorsFunction(entry.function))) }
        if !entry.event.isEmpty { parts.append(String(localized: .errorsEvent(entry.event))) }
        if entry.line > 0 { parts.append(String(localized: .errorsLine(entry.line))) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private struct EntryView: View {
        let entry: ErrorConsoleEntry

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                Label {
                    Text(verbatim: ErrorConsoleView.heading(entry))
                } icon: {
                    Image(systemName: entry.debug ? "ant" : "exclamationmark.triangle")
                }
                .font(.footnote)
                .foregroundStyle(entry.debug ? Color.secondary : Color.red)
                if let source = ErrorConsoleView.source(entry) {
                    Text(verbatim: source).font(.footnote).foregroundStyle(.secondary)
                }
                Text(verbatim: entry.message)
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

/// The library's row for the error console, with how many errors came since it last showed, which VoiceOver reads too
struct ErrorConsoleRowLabel: View {
    let errors: ErrorConsole

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // With no badge, the bare label the Variables row is: in a layout of its own, or inside a LabeledContent,
        // the audit takes the title for cut at the larger sizes
        if errors.unseen > 0 {
            // At the accessibility sizes the badge goes under the title, so neither squeezes the other
            let layout =
                typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                title.frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: min(errors.unseen, 99).formatted())
                    .font(.footnote.bold())
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .background(.red, in: .capsule)
                    .fixedSize()
                    // Read within the row it combines into, rather than as the row's value, which the audit
                    // also measures against the title's frame
                    .accessibilityLabel(Text(.errorsUnseen(errors.unseen)))
            }
        } else {
            title
        }
    }

    private var title: some View {
        Label {
            Text(.errorsTitle)
        } icon: {
            Image(systemName: "exclamationmark.bubble")
        }
    }
}
