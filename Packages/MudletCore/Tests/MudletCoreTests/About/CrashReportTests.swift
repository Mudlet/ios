import Foundation
import Testing
@testable import MudletCore

struct CrashReportTests {
    /// As MetricKit's `jsonRepresentation()` has it, with a stack of `depth` frames
    static func payload(depth: Int = 2, attributed: Bool = true) -> Data {
        var frame: [String: Any] = [:]
        for i in (0..<depth).reversed() {
            var next: [String: Any] = [
                "binaryName": i == 0 ? "libsystem_kernel.dylib" : "Mudlet",
                "binaryUUID": i == 0 ? "AAAAAAAA-0000-0000-0000-000000000000" : "BBBBBBBB-0000-0000-0000-000000000000",
                "offsetIntoBinaryTextSegment": 4096 + i, "address": 7_000_000_000 + i, "sampleCount": 1,
            ]
            if !frame.isEmpty { next["subFrames"] = [frame] }
            frame = next
        }
        let crash: [String: Any] = [
            "version": "1.0.0",
            "callStackTree": [
                "callStackPerThread": true,
                "callStacks": [
                    ["threadAttributed": false, "callStackRootFrames": [["binaryName": "Other"]]],
                    ["threadAttributed": attributed, "callStackRootFrames": [frame]],
                ],
            ],
            "diagnosticMetaData": [
                "appVersion": "0.1", "appBuildVersion": "7", "osVersion": "iPhone OS 26.5 (23F1)",
                "deviceType": "iPhone16,2", "platformArchitecture": "arm64e", "regionFormat": "SE",
                "exceptionType": 6, "exceptionCode": 0, "signal": 5,
                "terminationReason": "Namespace SIGNAL,\n Code 5",
                "objectiveCexceptionReason": ["composedMessage": "no profile Dark Realm", "exceptionName": "NSRangeException", "className": "NSException"],
            ],
        ]
        let root: [String: Any] = [
            "timeStampBegin": "2026-12-22 09:00:00", "timeStampEnd": "2026-12-22 09:01:00", "crashDiagnostics": [crash],
        ]
        return (try? JSONSerialization.data(withJSONObject: root)) ?? Data()
    }

    @Test func itSaysWhatCrashedAndWhere() throws {
        let report = try #require(CrashReport(payload: Self.payload()))
        #expect(
            report.lines == [
                "Mudlet 0.1 (7), iPhone OS 26.5 (23F1), iPhone16,2",
                "Between 2026-12-22 09:00:00 and 2026-12-22 09:01:00",
                "Exception type 6, code 0, signal 5",
                "Ended for: Namespace SIGNAL, Code 5",
                "Exception NSRangeException, of class NSException",
            ])
        #expect(
            report.stack == [
                "Stack:",
                "  0 libsystem_kernel.dylib + 0x1000",
                "  1 Mudlet + 0x1001",
                "Binaries:",
                "  libsystem_kernel.dylib AAAAAAAA-0000-0000-0000-000000000000",
                "  Mudlet BBBBBBBB-0000-0000-0000-000000000000",
            ])
    }

    @Test func aStackWithoutEndIsCut() throws {
        let report = try #require(CrashReport(payload: Self.payload(depth: 300)))
        #expect(report.stack.count { $0.contains("Mudlet + 0x") } == CrashReport.mostFrames - 1)
        #expect(report.stack.contains("  (more frames left out)"))
    }

    @Test func whatIsQuotedIsNoNesting() {
        let quoted = String(repeating: #"[{\\\""#, count: 600)
        let json = #"{"crashDiagnostics": [{"diagnosticMetaData": {"terminationReason": ""# + quoted + #"", "signal": 9}}]}"#
        #expect(CrashReport(payload: Data(json.utf8))?.lines[2].hasSuffix("signal 9") == true)
    }

    @Test func longTextsAreCutOnceTheirSecretsAreOut() throws {
        // The cut falls within the name
        let reason = String(repeating: "y", count: CrashReport.mostText - 16) + " Dark Realm " + String(repeating: "x", count: 100_000)
        let json = #"{"crashDiagnostics": [{"diagnosticMetaData": {"terminationReason": ""# + reason + #""}}]}"#
        let crash = try #require(CrashReport(payload: Data(json.utf8)))
        let redactor = Redactor(passwords: [], logins: [], names: ["Dark Realm"], hosts: [])
        let text = redactedReport(header: [], crash: crash, log: ["a line"], redactor: redactor).text
        #expect(text.utf16.count < 2000)
        #expect(text.hasSuffix("\na line\n"))
        #expect(!text.contains("Dark"))
    }

    @Test func withNoThreadNamedTheFirstIsTold() throws {
        let report = try #require(CrashReport(payload: Self.payload(attributed: false)))
        #expect(report.stack.contains("  0 Other + ?"))
    }

    @Test func aPayloadWithNoCrashIsNone() {
        #expect(CrashReport(payload: Data(#"{"hangDiagnostics": [{}], "crashDiagnostics": []}"#.utf8)) == nil)
        #expect(CrashReport(payload: Data("no JSON".utf8)) == nil)
        let bare = CrashReport(payload: Data(#"{"crashDiagnostics": [{}]}"#.utf8))
        #expect(bare?.lines.first == "Mudlet ? (?), ?, ?")
        #expect(bare?.stack == ["No stack"])
    }

    @Test func aReportHasItUnderItsHeaderAndTheLogAfter() throws {
        let crash = try #require(CrashReport(payload: Self.payload()))
        let redactor = Redactor(passwords: [], logins: ["10"], names: ["Mudlet", "iOS"], hosts: [])
        let text = redactedReport(header: ["Device: 18.0"], crash: crash, log: ["a line"], redactor: redactor).text
        #expect(text.hasPrefix("Device: 18.0\n\nThe last crash, as iOS reported it:\n"), "which read-crash.py looks for")
        #expect(text.contains("\n  1 Mudlet + 0x1001\n"), "no name or login is taken out of the stack")
        #expect(text.contains("\n\nLog (newest last):\na line"), "\(text)")
        #expect(!text.contains("Dark Realm"), "an exception's message is the player's")
        #expect(!redactedReport(header: [], log: nil, redactor: redactor).text.contains("crash"))
    }
}
