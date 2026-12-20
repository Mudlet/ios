import Foundation
import Testing

@testable import MudletCore

final class MemoryZoomStore: ConsoleZoomStore {
    var values: [String: String] = [:]

    init(_ values: [String: String] = [:]) {
        self.values = values
    }

    func strings(withPrefix prefix: String) -> [String: String] { values.filter { $0.key.hasPrefix(prefix) } }

    func setString(_ value: String?, forKey key: String) {
        values[key] = value
    }
}

// The sizes the player pinches script consoles to: kept under Android's names, sent to the engine as setFontSize(),
// set back when a script changes them, and given back to the scripts on a reset
@MainActor @Suite struct ConsoleZoomsTests {
    let store = MemoryZoomStore()

    func zooms(_ profile: String = "Achaea", goes: Bool = true, log: @escaping (String) -> Void = { _ in })
        -> ConsoleZooms
    {
        ConsoleZooms(profile: profile, store: store) { lua in
            log(lua)
            return goes
        }
    }

    @Test func aPinchIsSentAndKeptUnderAndroidsName() {
        var lua: [String] = []
        let zooms = zooms("My Game") { lua.append($0) }
        zooms.choose("chat window", size: 14, reported: 10)
        #expect(zooms.chosen("chat window") == 14)
        #expect(lua == [ConsoleZoom.setFontSizeLua("chat window", size: 14)])
        #expect(store.values == ["consoleZoom:my+game:chat+window": "14,10"])
    }

    @Test func theSizesComeBackForTheProfileWhateverItsCase() {
        store.values = ["consoleZoom:achaea:chat": "14,10", "consoleZoom:other:chat": "20,10", "unrelated": "1,2"]
        let zooms = zooms("ACHAEA")
        #expect(zooms.chosen("chat") == 14)
        #expect(zooms.chosen("other") == nil)
    }

    // Each part of the key is decoded as Java's URLDecoder does, and what Android could not have written is skipped
    @Test func keptNamesAreDecodedAndUnreadableOnesSkipped() {
        store.values = [
            "consoleZoom:my+game:chat+window": "14,10", "consoleZoom:my+game:%zz": "12,10",
            "consoleZoom:my+game:one": "14", "consoleZoom:my+game:two": "14,x", "consoleZoom:my+game:three": "a,10",
        ]
        let zooms = zooms("My Game")
        #expect(zooms.chosen("chat window") == 14)
        #expect(zooms.chosen("chat+window") == nil)
        for name in ["%zz", "one", "two", "three"] {
            #expect(zooms.chosen(name) == nil, "\(name)")
        }
    }

    @Test func aScriptsLaterSizeIsSetBackToThePlayers() {
        var lua: [String] = []
        let zooms = zooms { lua.append($0) }
        zooms.choose("chat", size: 14, reported: 10)
        zooms.reported("chat", size: 14)
        lua.removeAll()
        zooms.reported("chat", size: 8)
        #expect(lua == [ConsoleZoom.setFontSizeLua("chat", size: 14)])
        #expect(store.values["consoleZoom:achaea:chat"] == "14,8")
    }

    @Test func aResetGivesTheScriptsSizeBackAndForgetsIt() {
        var lua: [String] = []
        let zooms = zooms { lua.append($0) }
        zooms.choose("chat", size: 14, reported: 10)
        lua.removeAll()
        zooms.reset("chat", reported: 14)
        #expect(lua == [ConsoleZoom.setFontSizeLua("chat", size: 10)])
        #expect(zooms.chosen("chat") == nil)
        #expect(store.values.isEmpty)
    }

    @Test func aResetThatCannotGoKeepsThePlayersSize() {
        let zooms = zooms(goes: false)
        store.values = [:]
        zooms.choose("chat", size: 14, reported: 10)
        zooms.reset("chat", reported: 14)
        #expect(zooms.chosen("chat") == 14)
        #expect(store.values["consoleZoom:achaea:chat"] == "14,10")
    }

    // Unsent, it is not awaited: the engine's next report of the scripts' size sends it again
    @Test func aSendThatDidNotGoIsSentAgainAtTheNextReport() {
        var goes = false
        var lua: [String] = []
        let zooms = ConsoleZooms(profile: "Achaea", store: store) { line in
            lua.append(line)
            return goes
        }
        zooms.choose("chat", size: 14, reported: 10)
        goes = true
        zooms.reported("chat", size: 10)
        #expect(lua.last == ConsoleZoom.setFontSizeLua("chat", size: 14))
        #expect(lua.count == 2)
    }

    // A size still on its way is answered by the engine after the player has moved on, so the latest choice is sent
    @Test func aPinchBackWhileASizeIsOnItsWayIsSentToo() {
        var lua: [String] = []
        let zooms = zooms { lua.append($0) }
        zooms.choose("chat", size: 14, reported: 10)
        zooms.choose("chat", size: 10, reported: 10)
        #expect(lua.last == ConsoleZoom.setFontSizeLua("chat", size: 10))
        lua.removeAll()
        zooms.reported("chat", size: 14)
        zooms.reported("chat", size: 10)
        #expect(lua.isEmpty)
        #expect(zooms.chosen("chat") == 10)
    }

    @Test func aResetWhileASizeIsOnItsWaySendsTheScriptsSize() {
        var lua: [String] = []
        let zooms = zooms { lua.append($0) }
        zooms.choose("chat", size: 14, reported: 10)
        lua.removeAll()
        zooms.reset("chat", reported: 10)
        #expect(lua == [ConsoleZoom.setFontSizeLua("chat", size: 10)])
        #expect(zooms.chosen("chat") == nil)
    }

    // A pinch reports its size as it moves; one already on its way is not sent again, so scripts hear it once
    @Test func theSameSizeOnItsWayIsSentOnce() {
        var lua: [String] = []
        let zooms = zooms { lua.append($0) }
        zooms.choose("chat", size: 14, reported: 10)
        zooms.choose("chat", size: 14, reported: 10)
        #expect(lua.count == 1)
    }

    @Test func theMainConsoleAndPixelSizedOnesAreNotPinched() {
        var lua: [String] = []
        let zooms = zooms { lua.append($0) }
        zooms.choose("main", size: 14, reported: 10)
        zooms.choose("", size: 14, reported: 10)
        zooms.choose("chat", size: 14, reported: 0)
        #expect(lua.isEmpty && store.values.isEmpty)
    }

    @Test func aPinchBackToTheScriptsSizeKeepsNothingNew() {
        let zooms = zooms()
        zooms.choose("chat", size: 10, reported: 10)
        #expect(zooms.chosen("chat") == nil && store.values.isEmpty)
    }

    @Test func aDeletedProfilesSizesAreForgottenAndNoOneElses() {
        store.values = ["consoleZoom:achaea:chat": "14,10", "consoleZoom:achaea2:chat": "14,10"]
        ConsoleZooms.forget("Achaea", in: store)
        #expect(store.values == ["consoleZoom:achaea2:chat": "14,10"])
    }

    @Test func javasFormEncodingRoundTrips() {
        #expect(FormEncoding.encode("a b/ä*.-_") == "a+b%2F%C3%A4*.-_")
        for text in ["", "chat window", "ä:%+,", "日本"] {
            #expect(FormEncoding.decode(FormEncoding.encode(text)) == text)
        }
        #expect(FormEncoding.decode("%zz") == nil)
        #expect(FormEncoding.decode("%C3") == nil)
    }

    @Test func userDefaultsKeepsThem() throws {
        let defaults = try #require(UserDefaults(suiteName: "ConsoleZoomsTests"))
        defer { defaults.removePersistentDomain(forName: "ConsoleZoomsTests") }
        ConsoleZooms(profile: "Achaea", store: defaults) { _ in true }.choose("chat", size: 14, reported: 10)
        #expect(ConsoleZooms(profile: "Achaea", store: defaults) { _ in true }.chosen("chat") == 14)
        ConsoleZooms.forget("Achaea", in: defaults)
        #expect(defaults.strings(withPrefix: "consoleZoom:").isEmpty)
    }

    // VoiceOver's actions, as Android's TalkBack ones: a point larger and smaller within the sizes a pinch reaches, and
    // a reset once the player chose a size
    @Test func theStepsVoiceOverOffers() {
        let zooms = zooms()
        #expect(zooms.steps("chat", current: 10, reported: 10) == .init(larger: 11, smaller: 9, resets: false))
        #expect(zooms.steps("chat", current: ConsoleZoom.maxSize, reported: 10)?.larger == nil)
        #expect(zooms.steps("chat", current: ConsoleZoom.minSize, reported: 10)?.smaller == nil)
        #expect(zooms.steps("chat", current: 60, reported: 60) == .init(larger: nil, smaller: 59, resets: false))
        zooms.choose("chat", size: 12, reported: 10)
        #expect(zooms.steps("chat", current: 12, reported: 10)?.resets == true)
        #expect(zooms.steps("main", current: 10, reported: 10) == nil, "the main console's size is the Text size setting")
        #expect(zooms.steps("chat", current: 10, reported: 0) == nil, "sized in pixels")
    }

    // An engine that reports the new size before runLua returns, as the fake one does, answers the size sent: a
    // script's later size back to its own is not taken for an older answer
    @Test func anAnswerBeforeTheSendReturnsIsTheSendsAnswer() {
        var lua: [String] = []
        weak var answering: ConsoleZooms?
        let zooms = ConsoleZooms(profile: "Achaea", store: store) { code in
            lua.append(code)
            if let size = [14, 16].first(where: { code == ConsoleZoom.setFontSizeLua("chat", size: $0) }) {
                answering?.reported("chat", size: size)
            }
            return true
        }
        answering = zooms
        zooms.choose("chat", size: 14, reported: 10)
        zooms.reported("chat", size: 10)
        #expect(lua == [ConsoleZoom.setFontSizeLua("chat", size: 14), ConsoleZoom.setFontSizeLua("chat", size: 14)])
    }

    // Nor is the answer to a reset taken for a script's size, to be set back to the player's
    @Test func anAnswerBeforeTheResetReturnsIsTheResetsAnswer() {
        var lua: [String] = []
        weak var answering: ConsoleZooms?
        let zooms = ConsoleZooms(profile: "Achaea", store: store) { code in
            lua.append(code)
            if let size = [10, 14].first(where: { code == ConsoleZoom.setFontSizeLua("chat", size: $0) }) {
                answering?.reported("chat", size: size)
            }
            return true
        }
        answering = zooms
        zooms.choose("chat", size: 14, reported: 10)
        zooms.reset("chat", reported: 14)
        #expect(lua == [ConsoleZoom.setFontSizeLua("chat", size: 14), ConsoleZoom.setFontSizeLua("chat", size: 10)])
        #expect(zooms.chosen("chat") == nil)
        #expect(store.values.isEmpty)
    }

    // A reset that did not go keeps the player's size
    @Test func aResetThatDidNotGoKeepsThePlayersSize() {
        var goes = true
        let zooms = ConsoleZooms(profile: "Achaea", store: store) { _ in goes }
        zooms.choose("chat", size: 14, reported: 10)
        goes = false
        zooms.reset("chat", reported: 14)
        #expect(zooms.chosen("chat") == 14)
        #expect(store.values == ["consoleZoom:achaea:chat": "14,10"])
    }
}
