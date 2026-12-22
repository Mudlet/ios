import Foundation
import MetricKit
import MudletCore
import OSLog
import Observation

/// iOS's reports of the app's crashes, which MetricKit hands it as it next starts, on a device alone, never the
/// simulator. The newest is kept in a file of this device's, in no backup, for Report a problem to show and hold; the
/// app itself sends nothing. One tells that a run which ended away from the screen crashed, rather than iOS stopped it
/// (`LaunchNotices.crashReported`).
@MainActor @Observable
final class CrashReports: NSObject {
    static let shared = CrashReports(file: .applicationSupportDirectory.appending(path: fileName)) {
        LaunchNotices.shared.crashReported()
    }

    /// As `MXDiagnosticPayload.jsonRepresentation()` gives it
    static let fileName = "last-crash.json"

    /// How many this run has taken: a problem report open as one comes is collected afresh
    private(set) var taken = 0

    /// This run's, which may not have been kept, as on a full device
    @ObservationIgnored private var newest: CrashReport?

    private let file: URL
    private let reported: () -> Void
    @ObservationIgnored private var following = false
    private nonisolated static let log = Logger(subsystem: "org.mudlet.mudlet", category: "CrashReports")

    init(file: URL, reported: @escaping () -> Void) {
        self.file = file
        self.reported = reported
    }

    /// From here on iOS hands over what it has, once a run
    func follow() {
        guard !following else { return }
        following = true
        MXMetricManager.shared.add(self)
    }

    /// Keeps payload in place of the one before, if a crash is in it
    func take(_ payload: Data) {
        guard let crash = CrashReport(payload: payload) else { return }
        newest = crash
        do {
            try FileManager.default.createDirectory(
                at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try payload.write(to: file, options: .atomic)
            // The file's own mark, which one written in its place has not
            var kept = file
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try kept.setResourceValues(values)
        } catch {
            Self.log.error("A crash's report could not be kept: \(error, privacy: .public)")
        }
        taken += 1
        reported()
    }

    /// The last crash iOS reported, for a problem report
    var last: CrashReport? { newest ?? (try? Data(contentsOf: file)).flatMap(CrashReport.init(payload:)) }
}

extension CrashReports: MXMetricManagerSubscriber {
    // Called on a queue of MetricKit's
    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        let crashed = payloads.filter { $0.crashDiagnostics?.isEmpty == false }
        guard let newest = crashed.max(by: { $0.timeStampEnd < $1.timeStampEnd })?.jsonRepresentation() else { return }
        Task { @MainActor in take(newest) }
    }

    nonisolated func didReceive(_ payloads: [MXMetricPayload]) {}
}
