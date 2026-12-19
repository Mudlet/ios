import MudletCore
import OSLog
import SwiftUI
import UIKit

/// What a problem report holds, shown whole before the player sends it, and the ways to send it: the share sheet, the
/// clipboard, or a new GitHub issue in the browser. The app itself sends nothing. As Android's `ReportProblemScreen`.
/// engine is the app's: its profiles and the open games' proxies are read as the report is collected, as what only it
/// knows, a name changed since its files were written, is taken out too.
struct ReportProblemView: View {
    // Required, so no caller leaves out what only the engine knows; nil where there is none, as in a preview
    let engine: AppEngine?

    @State private var report: CollectedReport?
    @State private var copied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Text(.reportIntro)
                if let report {
                    ShareLink(item: report.text, subject: Text(.reportSubject)) {
                        Label {
                            Text(.reportShare)
                        } icon: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                    Button {
                        copy(report)
                    } label: {
                        Label {
                            Text(.reportCopy)
                        } icon: {
                            Image(systemName: "doc.on.doc")
                        }
                    }
                    Button {
                        copy(report)
                        if let issue = URL(string: newIssueUrl(report.header)) { openURL(issue) }
                    } label: {
                        Label {
                            Text(.reportGitHub)
                        } icon: {
                            Image(systemName: "exclamationmark.bubble")
                        }
                    }
                    .accessibilityHint(Text(.reportGitHubHint))
                    if copied {
                        Text(.reportCopied)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Section {
                Text(report == nil ? LocalizedStringResource.reportCollecting : .reportReady)
                if let report {
                    ForEach(Array(report.lines.enumerated()), id: \.offset) { _, line in
                        // The report is in English, as the issues it goes to are, and holds the log as it was written
                        // An empty Text takes no height, and the report's blank lines part its sections
                        Text(ChangelogView.english(line.isEmpty ? " " : line))
                            .font(.footnote.monospaced())
                            .inEnglish()
                    }
                }
            } header: {
                Text(.reportContentsHeading)
            }
        }
        .textSelection(.enabled)
        .readableWidth()
        .navigationTitle(Text(.reportTitle))
        .task {
            let knows = ReportCollector.engineKnows(engine)
            let collected = await ReportCollector.collect(known: knows.known, proxies: knows.proxies)
            report = collected
            // Said once, as the buttons above come on
            AccessibilityNotification.Announcement(String(localized: .reportReady)).post()
        }
    }

    private func copy(_ report: CollectedReport) {
        UIPasteboard.general.string = report.text
        copied = true
        AccessibilityNotification.Announcement(String(localized: .reportCopied)).post()
    }
}

/// What a report holds before it is sent: header also fills a new issue's text.
struct CollectedReport: Sendable {
    let header: [String]
    let text: String

    var lines: [String] { text.components(separatedBy: "\n") }
}

/// Collects a report on this device, off the main thread: the versions, the device and this run's log, which is the
/// engine's too, as it runs in the app's process. Every password the app and the engine keep, and every profile's
/// name, game address, login and proxy, is taken out first (`reportRedaction`); where one could not be read, the log
/// is left out.
enum ReportCollector {
    /// The newest of the log's entries read
    static let logEntries = 3000

    // The reads and the redaction are detached, as a nonisolated async function runs on its caller's actor where
    // approachable concurrency is on
    /// What the engine lists now: its profiles, and each open game's proxy; proxies nil where one could not be read, so
    /// could not be taken out
    @MainActor
    static func engineKnows(_ engine: AppEngine?) -> (known: [Profile], proxies: [Proxy]?) {
        guard let engine else { return ([], []) }
        var proxies: [Proxy] = []
        for game in engine.games {
            guard let proxy = try? game.engine.proxy() else { return (engine.profiles, nil) }
            proxies.append(proxy)
        }
        return (engine.profiles, proxies)
    }

    /// proxies nil, as one could not be read, leaves the log out, as a secret that could not be read does
    static func collect(known: [Profile], proxies: [Proxy]?) async -> CollectedReport {
        let now = Date()
        // StoreKit may wait on the App Store's servers, so the secrets and the log are read meanwhile
        async let source = UpdateSource.current()
        let device = await deviceLines()
        let read = Task.detached(priority: .userInitiated) { () -> (Redactor, [String]?) in
            let (redactor, complete) = reportRedaction(
                passwords: try? KeychainSecrets.everySecret(), stored: StoredProfiles.read(profilesFolder),
                known: known, proxies: proxies ?? [])
            return (redactor, complete && proxies != nil ? readLog() : nil)
        }
        let (redactor, log) = await read.value
        let top = header(now: now, info: Bundle.main.infoDictionary ?? [:], source: await source, device: device)
        return await Task.detached(priority: .userInitiated) {
            CollectedReport(
                header: top.map(redactor.redact), text: composeReport(header: top, log: log, redactor: redactor))
        }.value
    }

    /// The engine's `profiles` folder: Qt's AppDataLocation on iOS is Application Support with the organization and
    /// application names after it, both "Mudlet" (Engine/host/MudletEngine.cpp), and the engine's files are under
    /// `mudlet` there.
    static var profilesFolder: URL {
        URL.applicationSupportDirectory.appending(components: "Mudlet", "Mudlet", "mudlet", "profiles")
    }

    /// The report's first lines, in English, as the issues it goes to are
    static func header(now: Date, info: [String: Any], source: UpdateSource?, device: [String]) -> [String] {
        let id = info["CFBundleIdentifier"] as? String ?? "?"
        let version = info["CFBundleShortVersionString"] as? String ?? "?"
        let build = info["CFBundleVersion"] as? String ?? "?"
        let from =
            switch source {
            case .testFlight: "TestFlight"
            case .appStore: "App Store"
            case .fromSource: "built from source"
            case nil: "source unknown"
            }
        return ["Mudlet for iOS problem report, \(now.ISO8601Format())", "App: \(id) \(version) (\(build)), \(from)"]
            + device
    }

    @MainActor
    private static func deviceLines() -> [String] {
        let device = UIDevice.current
        return ["\(device.systemName): \(device.systemVersion), \(device.model) \(hardwareModel())"]
    }

    // The model's identifier, as "iPhone16,2", which says more than UIDevice's "iPhone"
    private static func hardwareModel() -> String {
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: system.machine) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }

    /// How far back the log is read: an engine logging busily for hours would otherwise take long to go through
    static let logWindow: TimeInterval = 60 * 60

    /// The newest of this run's log entries of the last hour, the engine's among them, or one line saying why it could
    /// not be read. iOS gives an app only its own process's entries, since it started.
    static func readLog() -> [String] {
        do {
            let store = try OSLogStore(scope: .currentProcessIdentifier)
            let since = store.position(date: Date().addingTimeInterval(-logWindow))
            var lines: [String] = []
            for case let entry as OSLogEntryLog in try store.getEntries(at: since) {
                lines.append(
                    "\(entry.date.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true))) "
                        + "\(entry.subsystem) \(entry.category): \(entry.composedMessage)")
                if lines.count > logEntries * 2 { lines.removeFirst(lines.count - logEntries) }
            }
            return Array(lines.suffix(logEntries))
        } catch {
            return ["The log could not be read: \(error)"]
        }
    }
}

#Preview {
    NavigationStack {
        ReportProblemView(engine: nil)
    }
}
