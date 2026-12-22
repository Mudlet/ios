import MudletCore
import OSLog
import SwiftUI
import UIKit

/// What a problem report holds, shown whole before the player sends it, and the ways to send it: the share sheet, the
/// clipboard, or a new GitHub issue in the browser. The app itself sends nothing. As Android's `ReportProblemScreen`.
/// engine gives the profiles and the open games' proxies as they are now, so a name changed since its files were
/// written is taken out too. It has no default, so no caller leaves out what only the engine knows; nil where there is
/// none, as in a preview.
struct ReportProblemView: View {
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
                        // The report is in English, as the issues it goes to are, and its lines are shown as they are,
                        // not read as Markdown. An empty Text takes no height, and the report's blank lines part its
                        // sections.
                        Text(ChangelogView.english(line.isEmpty ? " " : line))
                            .font(.footnote.monospaced())
                            .inEnglish()
                            // Nothing for VoiceOver to stop at
                            .accessibilityHidden(line.isEmpty)
                    }
                }
            } header: {
                Text(.reportContentsHeading).sectionHeading()
            }
        }
        .textSelection(.enabled)
        .readableWidth()
        .navigationTitle(Text(.reportTitle))
        // Again when iOS hands over its report of a crash, which the crash's offer may open this before
        .task(id: CrashReports.shared.taken) {
            let collected = await ReportCollector.collect(ReportCollector.engineKnows(engine))
            guard !Task.isCancelled else { return }
            report = collected
            // What was copied is the one before
            copied = false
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

/// A report as it is shown and sent, its secrets already taken out: only `ReportCollector.collect` makes one. header
/// also fills a new issue's text.
struct CollectedReport: Sendable {
    let header: [String]
    let text: String
    let lines: [String]

    fileprivate init(header: [String], text: String) {
        self.header = header
        self.text = text
        lines = text.components(separatedBy: "\n")
    }
}

/// What the engine lists now: its profiles, and each open game's proxy. proxies is nil where one could not be read, so
/// could not be taken out, which leaves the log out.
struct EngineKnows: Sendable {
    let profiles: [Profile]
    let proxies: [Proxy]?

    /// No engine, as in a preview: nothing to take out
    static let noEngine = EngineKnows(profiles: [], proxies: [])
}

/// Collects a report on this device, off the main thread: the versions, the device and this run's log, which is the
/// engine's too, as it runs in the app's process. Every password in the Keychain and the profiles' files, and every
/// profile's name, game address, login and proxy, is taken out first (`reportRedaction`); where one could not be read,
/// the log is left out.
enum ReportCollector {
    /// At most how many of the log's newest entries a report keeps
    static let logEntries = 3000

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "Report")

    @MainActor
    static func engineKnows(_ engine: AppEngine?) -> EngineKnows {
        guard let engine else { return .noEngine }
        var proxies: [Proxy] = []
        for game in engine.games {
            do {
                proxies.append(try game.engine.proxy())
            } catch {
                log.error("Log left out: \(game.name, privacy: .private)'s proxy unread: \(error, privacy: .private)")
                return EngineKnows(profiles: engine.profiles, proxies: nil)
            }
        }
        return EngineKnows(profiles: engine.profiles, proxies: proxies)
    }

    /// A secret that could not be read leaves the log out: a proxy, a password, or the engine's profile folders, which
    /// count as unreadable when folder is missing while the engine lists a profile (`StoredProfiles.read`). The engine
    /// makes a profile's folder as it makes the profile (Engine/host/ProfileStore.cpp); FakeEngineControl makes none,
    /// so on it (`-fakeEngine YES`) a report with a profile listed leaves the log out.
    static func collect(_ engine: EngineKnows, folder: URL = profilesFolder) async -> CollectedReport {
        let now = Date()
        // StoreKit may wait on the App Store's servers, so the secrets and the log are read meanwhile
        async let source = UpdateSource.current()
        let device = await deviceLines()
        let lastRun = await LaunchNotices.shared.lastEnding
        let crash = await CrashReports.shared.last
        // The reads and the redaction are detached, so they are off the caller's actor in any concurrency setting
        let read = Task.detached(priority: .userInitiated) { () -> (Redactor, [String]?, [String]) in
            // Each unread secret is named in the report's header as well as in the app's log, which it leaves out
            var unread: [String] = []
            let passwords: [String]?
            do {
                passwords = try KeychainSecrets.everySecret()
            } catch {
                let why = String(describing: error)
                log.error("Log left out: the Keychain could not be read: \(why, privacy: .public)")
                unread.append("the Keychain (\(why))")
                passwords = nil
            }
            let stored = StoredProfiles.read(folder, engineListsProfiles: !engine.profiles.isEmpty)
            if stored == nil {
                log.error("Log left out: the profile folders are missing or unreadable at \(folder, privacy: .private)")
                unread.append("the profile folders")
            }
            if engine.proxies == nil { unread.append("an open game's proxy") }
            let (redactor, complete) = reportRedaction(
                passwords: passwords, stored: stored, known: engine.profiles, proxies: engine.proxies)
            return (redactor, complete ? readLog() : nil, unread)
        }
        let (redactor, logLines, unread) = await read.value
        let top =
            header(
                now: now, info: Bundle.main.infoDictionary ?? [:], source: await source, engine: .bundled,
                device: device, lastRun: lastRun)
            + unread.map { "Not read: \($0)" }
        return await Task.detached(priority: .userInitiated) {
            let (header, text) = redactedReport(header: top, crash: crash, log: logLines, redactor: redactor)
            return CollectedReport(header: header, text: text)
        }.value
    }

    /// The engine's `profiles` folder: Qt's AppDataLocation on iOS is Application Support with the organization and
    /// application names after it, both "Mudlet" (Engine/host/MudletEngine.cpp), and the engine's files are under
    /// `mudlet` there.
    static var profilesFolder: URL {
        URL.applicationSupportDirectory.appending(components: "Mudlet", "Mudlet", "mudlet", "profiles")
    }

    /// The report's first lines, in English, as the issues it goes to are
    static func header(
        now: Date, info: [String: Any], source: UpdateSource?, engine: EngineInfo, device: [String],
        lastRun: AppRuns.Ending
    ) -> [String] {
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
        func orUnknown(_ text: String) -> String { text.isEmpty ? "unknown" : text }
        // build-ipa.sh's builds have it: each has the same version
        let commit = info["MudletCommit"] as? String ?? ""
        return [
            "Mudlet for iOS problem report, \(now.ISO8601Format())",
            "App: \(id) \(version) (\(build)), \(from)" + (commit.isEmpty ? "" : ", commit \(commit)"),
            "Engine: Mudlet \(orUnknown(engine.version)), commit \(orUnknown(engine.commit))",
        ] + device + ["Last run: \(lastRun.reported)"]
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
            let entries = try store.getEntries(at: since).lazy.compactMap { $0 as? OSLogEntryLog }.map { entry in
                "\(entry.date.ISO8601Format(Date.ISO8601FormatStyle(includingFractionalSeconds: true))) "
                    + "\(entry.subsystem) \(entry.category): \(entry.composedMessage)"
            }
            return newestLines(entries, keeping: logEntries)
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
