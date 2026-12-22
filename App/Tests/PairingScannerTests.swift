import Testing

@testable import Mudlet

@MainActor
struct PairingScannerTests {
    private func started(_ camera: ScriptedCamera) async -> (scanner: PairingScanner, found: () -> [String]) {
        let scanner = PairingScanner(camera: camera)
        var links: [String] = []
        await scanner.start { links.append($0) }
        return (scanner, { links })
    }

    // The camera gives the code in sight again with each picture
    @Test func onlyAPairingLinkIsTakenAndOnce() async {
        let camera = ScriptedCamera(.allowed)
        let (scanner, found) = await started(camera)
        #expect(scanner.state == .scanning)
        camera.onCode?("https://www.mudlet.org/")
        #expect(scanner.sawOther)
        #expect(found().isEmpty)
        camera.onCode?(ScriptedPC.link)
        camera.onCode?(ScriptedPC.link)
        camera.onCode?("https://www.mudlet.org/")
        camera.onCode?(ScriptedPC.link)
        #expect(found() == [ScriptedPC.link])
    }

    @Test func aCameraThatCannotBeUsedIsSaidToBe() async {
        #expect(await started(ScriptedCamera(.denied)).scanner.state == .denied)
        #expect(await started(ScriptedCamera(.unavailable)).scanner.state == .unavailable)
        let camera = ScriptedCamera(.allowed)
        camera.starts = false
        #expect(await started(camera).scanner.state == .unavailable)
    }

    @Test func aCameraTakenByAnotherAppAndGivenBackScansAgain() async {
        let camera = ScriptedCamera(.allowed)
        let (scanner, _) = await started(camera)
        camera.onRunning?(false)
        #expect(scanner.state == .unavailable)
        camera.onRunning?(true)
        #expect(scanner.state == .scanning)
    }

    @Test func aCameraTakenWhileItStartsScansOnceGivenBack() async {
        let camera = ScriptedCamera(.allowed)
        camera.takenAtStart = true
        let (scanner, _) = await started(camera)
        #expect(scanner.state == .unavailable)
        camera.onRunning?(true)
        #expect(scanner.state == .scanning)
    }

    @Test func aScreenClosedWhileIOSAsksStartsNoCamera() async {
        let camera = ScriptedCamera(.allowed)
        let scanner = PairingScanner(camera: camera)
        camera.asked = { scanner.stop() }
        await scanner.start { _ in }
        #expect(!camera.running)
        #expect(scanner.state == .waiting)
    }
}
