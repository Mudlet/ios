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
                "objectiveCexceptionReason": ["composedMessage": "no profile Dark Realm", "exceptionName": "X"],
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
        #expect(report.message == "no profile Dark Realm")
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
        let long = String(repeating: "x", count: 100_000)
        let json = #"{"crashDiagnostics": [{"diagnosticMetaData": {"terminationReason": ""# + long + #""}}]}"#
        var crash = try #require(CrashReport(payload: Data(json.utf8)))
        // The cut falls within the name
        crash.message = String(repeating: "y", count: CrashReport.mostText - 15) + " Dark Realm " + long
        let redactor = Redactor(passwords: [], logins: [], names: ["Dark Realm"], hosts: [])
        let text = redactedReport(header: [], crash: crash, log: ["a line"], redactor: redactor).text
        #expect(text.utf16.count < 3000)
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

    @Test func aReportHasItsMessageOnlyWhereEverySecretIsTakenOut() throws {
        let crash = try #require(CrashReport(payload: Self.payload()))
        let redactor = Redactor(passwords: [], logins: [], names: ["Dark Realm"], hosts: [])
        let whole = redactedReport(header: ["iOS: 18.0"], crash: crash, log: ["a line"], redactor: redactor).text
        #expect(whole.hasPrefix("iOS: 18.0\n\nThe last crash, as iOS reported it:\nMudlet 0.1 (7)"), "\(whole)")
        #expect(whole.contains("Message: no profile \(Redactor.profile)"))
        #expect(whole.contains("\n\nLog (newest last):\na line"), "\(whole)")
        let withheld = redactedReport(header: ["iOS: 18.0"], crash: crash, log: nil, redactor: redactor).text
        #expect(withheld.contains("  1 Mudlet + 0x1001"))
        #expect(!withheld.contains("no profile"))
        let named = Redactor(passwords: [], logins: ["10"], names: ["Mudlet", "iOS"], hosts: [])
        let read = redactedReport(header: [], crash: crash, log: nil, redactor: named).text
        #expect(read.contains("\n  1 Mudlet + 0x1001\n"), "no name or login is taken out of the stack")
        #expect(read.contains("The last crash, as iOS reported it:\n"), "which read-crash.py looks for")
        #expect(!redactedReport(header: ["iOS: 18.0"], log: nil, redactor: redactor).text.contains("crash"))
    }
}
