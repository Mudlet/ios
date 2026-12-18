import Testing
@testable import MudletCore

struct MediaCacheTests {
    @Test func aMessageSplitsAsMudletsPostMessageSplitsIt() {
        #expect(MediaCache.postMessageParts("[  OK  ]  - Cleared.") == ("[  OK  ]  - ", "Cleared."))
        #expect(MediaCache.postMessageParts("[ WARN ]  - No: a - b.") == ("[ WARN ]  - ", "No: a - b."))
        // A translation that lost its brackets is shown whole, in the message's colour
        #expect(MediaCache.postMessageParts("OK - Cleared.") == ("", "OK - Cleared."))
        #expect(MediaCache.postMessageParts("Cleared [now].") == ("", "Cleared [now]."))
    }

    @Test func theReasonGoesWhereTheMessageSaysAndTheTextIsQuoted() {
        let lua = MediaCache.clearLua(cleared: "[  OK  ]  - \"Done\".") { "[ WARN ]  - Not done (\($0))." }
        #expect(lua.contains("purgeMediaCache()"), "\(lua)")
        #expect(lua.contains("\"[  OK  ]  - \", \"\\\"Done\\\".\""), "\(lua)")
        #expect(lua.contains("\"[ WARN ]  - \", \"Not done (\" .. tostring(reason) .. \").\""), "\(lua)")
        #expect(lua.contains("announce(tail)"), "\(lua)")
    }

    @Test func aTranslationWithoutTheReasonIsShownWithoutIt() {
        let lua = MediaCache.clearLua(cleared: "[  OK  ]  - Done.") { _ in "[ WARN ]  - Not done." }
        #expect(lua.contains("prefix, tail = \"[ WARN ]  - \", \"Not done.\"\n"), "\(lua)")
    }
}
