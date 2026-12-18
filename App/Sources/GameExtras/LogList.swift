import MudletCore
import QuickLook
import SwiftUI
import os

/// The profile's logs, newest first, with the date each was last written and its size; the ten newest until "Show
/// all". Each opens in a preview or goes to the share sheet, from a copy made at the tap, as the game may still be
/// writing the log; a copy that fails is told in an alert. VoiceOver reads each button with the log's name.
struct LogList: View {
    let folder: URL

    @State private var logs: [LogFile] = []
    @State private var showAll = false
    @State private var previewed: URL?
    @State private var shared: URL?
    @State private var copyFailed = false
    @Environment(\.dynamicTypeSize) private var typeSize

    private static let shown = 10
    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "LogList")

    var body: some View {
        Section {
            if logs.isEmpty {
                Text(.logsNone).foregroundStyle(.secondary)
            }
            ForEach(showAll ? logs : Array(logs.prefix(Self.shown)), id: \.name) { log in
                // At the accessibility sizes the buttons go under the name, which beside them would have no room
                let layout =
                    typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
                layout {
                    VStack(alignment: .leading) {
                        Text(verbatim: log.name)
                        Text(
                            .logsDetails(
                                log.modified.formatted(date: .abbreviated, time: .shortened),
                                log.size.formatted(.byteCount(style: .file)))
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    HStack {
                        logButtons(log)
                    }
                }
                .labelStyle(.iconTarget)
                .buttonStyle(.borderless)
            }
            if !showAll, logs.count > Self.shown {
                Button {
                    showAll = true
                } label: {
                    Text(.logsShowAll)
                }
            }
        } header: {
            Text(.logsTitle)
        }
        .onAppear { logs = LogFiles.list(folder) }
        .quickLookPreview($previewed)
        .sheet(isPresented: Binding(get: { shared != nil }, set: { if !$0 { shared = nil } })) {
            if let shared { ShareSheet(url: shared) }
        }
        .alert(Text(.logsCopyFailed), isPresented: $copyFailed) {
            Button(role: .cancel) {
                copyFailed = false
            } label: {
                Text(.gameOk)
            }
        }
    }

    @ViewBuilder private func logButtons(_ log: LogFile) -> some View {
        Button {
            previewed = copy(log)
        } label: {
            Label {
                Text(.logsOpen(log.name))
            } icon: {
                Image(systemName: "doc.text.magnifyingglass")
            }
        }
        Button {
            shared = copy(log)
        } label: {
            Label {
                Text(.logsShare(log.name))
            } icon: {
                Image(systemName: "square.and.arrow.up")
            }
        }
    }

    private func copy(_ log: LogFile) -> URL? {
        let into = URL.cachesDirectory.appending(path: "logs", directoryHint: .isDirectory)
        do {
            return try LogFiles.copy(from: folder, name: log.name, into: into)
        } catch {
            Self.log.error("Copying a log failed: \(error.localizedDescription, privacy: .private)")
            copyFailed = true
            return nil
        }
    }
}

/// The system's share sheet for one file
private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [url], applicationActivities: nil)
    }

    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
