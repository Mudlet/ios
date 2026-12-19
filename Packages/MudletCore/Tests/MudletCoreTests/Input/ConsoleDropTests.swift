import Testing

@testable import MudletCore

// Things dragged onto the main console, taken as desktop's TConsole::dropEvent() takes them: Android's
// ConsoleFileDrop, which main_console_drop tries on the device
@Suite struct ConsoleDropTests {
    @Test func aFileIsOneByItsUrlOrItsData() {
        #expect(ConsoleDrop.item(fileURL: true, url: true, text: false, data: true, named: true) == .file)
        #expect(ConsoleDrop.item(fileURL: false, url: false, text: false, data: true, named: false) == .file, "a photo")
        #expect(ConsoleDrop.item(fileURL: false, url: false, text: true, data: true, named: true) == .file, "a .txt file")
    }

    @Test func aLinkIsNoFile() {
        #expect(ConsoleDrop.item(fileURL: false, url: true, text: true, data: true, named: false) == .link)
    }

    @Test func textWithNoNameIsTheDropsText() {
        #expect(ConsoleDrop.item(fileURL: false, url: false, text: true, data: true, named: false) == .text)
    }

    @Test func whatIsNeitherIsIgnored() {
        #expect(ConsoleDrop.item(fileURL: false, url: false, text: false, data: false, named: true) == .ignored)
    }

    // Desktop's drop carries one text, which it raises sysDropUrlEvent for whole
    @Test func theDropsTextIsTheFirstGiven() {
        #expect(ConsoleDrop.text(["", "https://www.mudlet.org/", "https://wiki.mudlet.org/"]) == "https://www.mudlet.org/")
        #expect(ConsoleDrop.text([]) == "")
    }

    @Test func thePointIsInPixelsRounded() {
        let at = ConsoleDrop.pixels(10.4, 20.5, perPoint: 3)
        #expect(at.x == 31)
        #expect(at.y == 62)
    }
}
