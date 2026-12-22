import Foundation
import MudletCore
import Testing

// The messages desktop's TRemoteEngine sends and takes, with the frames of Android's LineFramesTest and ProtocolTest
struct RemoteMessagesTests {
    private func read(_ json: String) throws -> RemoteMessage { try RemoteMessage(json: json) }

    private func fields(_ request: RemoteRequest) throws -> NSDictionary {
        try #require(try JSONSerialization.jsonObject(with: Data(request.json.utf8)) as? NSDictionary)
    }

    @Test func theEndsOfAnAttachAreRead() throws {
        #expect(try read(#"{"t":"hello","v":54,"pid":7,"instance":"pc-1"}"#) == .hello(instance: "pc-1"))
        #expect(try read(#"{"t":"synced","seq":3}"#) == .synced(seq: 3))
        #expect(try read(#"{"t":"pong","id":7}"#) == .pong(7))
        #expect(try read(#"{"t":"pong"}"#) == .pong(0))
        #expect(try read(#"{"t":"clear"}"#) == .clear)
        #expect(try read(#"{"t":"gap","skipped":12}"#) == .gap(skipped: 12))
        #expect(try read(#"{"t":"error","message":"expected hello with v=54"}"#) == .error("expected hello with v=54"))
        #expect(try read(#"{"t":"error","message":"unknown type x","re":9}"#) == .error("unknown type x"))
        #expect(try read(#"{"t":"error","message":"another phone took over","reason":"replaced"}"#) == .replaced)
        #expect(try read(#"{"t":"error","message":"no","reason":"another"}"#) == .error("no"))
    }

    @Test func theStateIsRead() throws {
        #expect(
            try read(##"{"t":"status","key":"consoleColors","value":"#c0c0c0 #000000"}"##)
                == .status(key: "consoleColors", value: "#c0c0c0 #000000"))
        #expect(try read(#"{"t":"hiddenInput","wanted":true}"#) == .hiddenInput(true))
        #expect(try read(#"{"t":"hiddenInput","wanted":false}"#) == .hiddenInput(false))
    }

    @Test func linesAreReadWithTheirRuns() throws {
        #expect(
            try read(#"{"prompt":false,"runs":[[0,5,7]],"seq":1,"t":"line","text":"Hello","time":1764000000000}"#)
                == .line(
                    seq: 1, text: "Hello", runs: [ColorRun(start: 0, length: 5, fg: 7)], isPrompt: false,
                    time: 1_764_000_000_000, replay: false))
        // Past 2^53, where a double would round it
        #expect(
            try read(
                #"{"prompt":true,"replay":true,"runs":[[0,3,2,-1,1],[3,4,-1,4,0,9]],"seq":9007199254740993,"t":"line","text":"H:1 M:2","time":5}"#
            )
                == .line(
                    seq: 9_007_199_254_740_993, text: "H:1 M:2",
                    runs: [
                        ColorRun(start: 0, length: 3, fg: 2, attributes: .bold), ColorRun(start: 3, length: 4, fg: -1, bg: 4),
                    ], isPrompt: true, time: 5, replay: true))
        #expect(
            try read(#"{"seq":7,"t":"line","text":"no runs, prompt or time"}"#)
                == .line(seq: 7, text: "no runs, prompt or time", runs: [], isPrompt: false, time: 0, replay: false))
        #expect(
            try read(#"{"prompt":true,"runs":[[0,6,16777232,0,0]],"t":"tail","text":"Name? ","time":7}"#)
                == .tail(
                    text: "Name? ", runs: [ColorRun(start: 0, length: 6, fg: ColorRun.rgb(16), bg: 0)], isPrompt: true, time: 7))
        #expect(
            try read(#"{"prompt":false,"runs":[],"t":"tail","text":"","time":0}"#)
                == .tail(text: "", runs: [], isPrompt: false, time: 0))
        #expect(
            try read(#"{"prompt":true,"runs":[[0,4,1]],"seq":6,"t":"lineUpdated","text":"Edit"}"#)
                == .lineUpdated(seq: 6, text: "Edit", runs: [ColorRun(start: 0, length: 4, fg: 1)], isPrompt: true))
        #expect(try read(#"{"deleted":true,"seq":6,"t":"lineUpdated"}"#) == .lineDeleted(seq: 6))
    }

    private func text(_ message: RemoteMessage) -> String? {
        if case .line(_, let text, _, _, _, _) = message { text } else { nil }
    }

    @Test func aLinesTextIsReadWhateverIsInIt() throws {
        func line(_ json: String) throws -> String? { text(try read(#"{"seq":3,"t":"line","text":""# + json + #""}"#)) }
        #expect(try line(#"tab\there \"q\" \\ \/ \b\f\n\r"#) == "tab\there \"q\" \\ / \u{8}\u{C}\n\r")
        #expect(try line("café ☕ 𝄞 日本 🐉") == "café ☕ 𝄞 日本 🐉")
        #expect(try line(#"\u001b[\u0000\ud834\udd1e"#) == "\u{1B}[\0𝄞")
    }

    /// Qt sends half of a surrogate pair so: a line with one, sent again at each reconnect, must not end them all
    @Test func aLineWithHalfASurrogatePairIsStillRead() throws {
        let message = try read(
            #"{"prompt":false,"runs":[[0,2,7],[8,1,3]],"seq":5,"t":"line","text":"\u001b[\ud800 lone\udfff\\ud800\ud834\udd1e\uD800","time":0}"#)
        #expect(
            message
                == .line(
                    seq: 5, text: "\u{1B}[\u{FFFD} lone\u{FFFD}\\ud800𝄞\u{FFFD}",
                    runs: [ColorRun(start: 0, length: 2, fg: 7), ColorRun(start: 8, length: 1, fg: 3)], isPrompt: false,
                    time: 0, replay: false))
        // Halves side by side, one beside a pair and two that make none
        #expect(
            text(try read(#"{"seq":6,"t":"line","text":"\ud800\ud834\udd1e\udc00\udc01"}"#)) == "\u{FFFD}𝄞\u{FFFD}\u{FFFD}")
        #expect(throws: (any Error).self) { try read(#"{"t":"line","seq":1,"text":"\ud8"#) }
    }

    /// The console indexes the text by them
    @Test func runsPastTheTextsEndAreCutToIt() throws {
        let max = Int.max
        let message = try read(
            #"{"seq":1,"t":"line","text":"a🐉b","runs":[[3,9,1],[4,1,2],[-1,2,3],[0,0,4],[0,-5,5],[1,\#(max),6],[\#(max),\#(max),7]]}"#)
        #expect(
            message
                == .line(
                    seq: 1, text: "a🐉b",
                    runs: [ColorRun(start: 3, length: 1, fg: 1), ColorRun(start: 1, length: 3, fg: 6)], isPrompt: false,
                    time: 0, replay: false))
    }

    @Test(arguments: [
        "", "{}", "[]", "7", "not json", #"{"t":7}"#, #"{"seq":1,"text":"x"}"#, #"{"t":"line","text":"x"}"#,
        #"{"t":"line","seq":1}"#, #"{"t":"line","seq":1.5,"text":"x"}"#, #"{"t":"line","seq":1,"text":"x","runs":[[0,1]]}"#,
        #"{"t":"line","seq":1,"text":"x","runs":7}"#, #"{"t":"line","seq":1,"text":"x","prompt":"true"}"#,
        #"{"t":"lineUpdated","text":"x"}"#, #"{"t":"status","value":"x"}"#, #"{"t":"clear"}{}"#,
    ]) func whatIsNoMessageThrows(_ json: String) {
        #expect(throws: (any Error).self) { try read(json) }
    }

    /// As a later Mudlet may send, of any kind
    @Test func aMessageOrFieldThisAppDoesNotKnowIsLeft() throws {
        #expect(try read(#"{"t":"windows","full":true,"text":7,"seq":"x"}"#) == .unknown("windows"))
        #expect(try read(#"{"t":"synced","seq":3,"text":{"a":1},"new":[1]}"#) == .synced(seq: 3))
    }

    @Test func theRequestsCarryWhatThePCReads() throws {
        #expect(try fields(.hello(have: nil)) == ["t": "hello", "v": 54, "client": "ios"])
        #expect(
            try fields(.hello(have: .init(instance: "pc-1", lastSeq: 9_007_199_254_740_991)))
                == ["t": "hello", "v": 54, "client": "ios", "instance": "pc-1", "lastSeq": 9_007_199_254_740_991])
        #expect(try fields(.ping(7)) == ["t": "ping", "id": 7])
        #expect(try fields(.send("say \"🐉\"\\\nGrüße")) == ["t": "send", "text": "say \"🐉\"\\\nGrüße"])
        #expect(try fields(.sendHidden("pa/ss")) == ["t": "sendHidden", "text": "pa/ss"])
        #expect(try fields(.dismissHidden) == ["t": "dismissHidden"])
        #expect(try fields(.connect) == ["t": "connect"])
        #expect(try fields(.disconnect) == ["t": "disconnect"])
    }

    @Test func whatThePlayerTypesIsInNoDescriptionOfARequest() {
        for request in [RemoteRequest.sendHidden("hunter2"), .send("hunter2")] {
            var dumped = ""
            dump(request, to: &dumped)
            #expect(!"\(request) \(String(reflecting: request)) \([request]) \(dumped)".contains("hunter2"))
        }
    }
}
