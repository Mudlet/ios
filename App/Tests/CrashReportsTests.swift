import Foundation
import Testing

@testable import Mudlet

// iOS's report of a crash, kept in place of the one before and in no backup; that iOS hands one over only a device shows
@MainActor struct CrashReportsTests {
    private let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString)/last-crash.json")

    private func payload(_ version: String) -> Data {
        Data(#"{"crashDiagnostics": [{"diagnosticMetaData": {"appVersion": "\#(version)"}}]}"#.utf8)
    }

    @Test func theNewestIsKeptAndTold() throws {
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        var told = 0
        let reports = CrashReports(file: file) { told += 1 }
        #expect(reports.last == nil)
        reports.take(payload("1"))
        reports.take(payload("2"))
        #expect(told == 2)
        #expect(reports.taken == 2, "an open problem report follows it")
        #expect(reports.last?.lines.first?.hasPrefix("Mudlet 2 ") == true)
        #expect(try file.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        reports.take(Data(#"{"hangDiagnostics": [{}]}"#.utf8))
        #expect(told == 2, "a hang is no crash")
        #expect(reports.last?.lines.first?.hasPrefix("Mudlet 2 ") == true)
    }
}
