import Testing
@testable import MudletCore

/// The sizes the app gives the engine before it opens a profile, and what it keeps of them between runs.
struct StartSizesTests {
    private let portrait = "411x891 14 AUTO"
    private let landscape = "891x411 14 AUTO"

    private func requests(_ sizes: StartSizes?, _ window: String) -> [StartSizes.Request] { sizes?.requestsFor(window) ?? [] }

    @Test func theSizesGivenInAWindowGoOutBeforeAProfileOpensFromIt() {
        let sizes = StartSizes.withMainWindow(StartSizes.withScreen(nil, window: portrait, columns: 31, rows: 52), window: portrait, size: Size(width: 1693, height: 795))
        #expect(requests(sizes, portrait) == [.screenSize(columns: 31, rows: 52), .mainWindowSize(width: 1693, height: 795)])
    }

    @Test func theDeviceGoesOutAfterTheSizesAndIsKeptWithThem() {
        let device = MainWindowDevice(coarsePointer: true, hover: false, devicePixelRatio: 2.625, pixelScale: 1.312)
        let sizes = StartSizes.withDevice(
            StartSizes.withMainWindow(nil, window: portrait, size: Size(width: 1693, height: 795)), window: portrait, device: device
        )
        #expect(requests(sizes, portrait) == [.mainWindowSize(width: 1693, height: 795), .mainWindowDevice(device)])
        #expect(requests(sizes, landscape).isEmpty)
        #expect(StartSizes.decode(sizes.encode()) == sizes)
        // One another window measured replaces it
        #expect(StartSizes.withScreen(sizes, window: landscape, columns: 88, rows: 20) == StartSizes(window: landscape, screen: .init(columns: 88, rows: 20)))
        // A device no version wrote is none
        #expect(
            StartSizes.decode(#"{"window":"\#(portrait)","device":{"pointer":"coarse","hover":false,"dpr":0,"pixelScale":1.3}}"#)
                == StartSizes(window: portrait)
        )
    }

    @Test func noneGoOutForAnotherWindowOrOtherSettings() {
        let sizes = StartSizes.withMainWindow(StartSizes.withScreen(nil, window: portrait, columns: 31, rows: 52), window: portrait, size: Size(width: 1693, height: 795))
        #expect(requests(sizes, landscape).isEmpty)
        #expect(requests(sizes, "411x891 18 AUTO").isEmpty)
        #expect(requests(nil, portrait).isEmpty)
    }

    @Test func aSizeGivenInAnotherWindowReplacesThoseOfTheLast() {
        let portraitSizes = StartSizes.withMainWindow(
            StartSizes.withScreen(nil, window: portrait, columns: 31, rows: 52), window: portrait, size: Size(width: 1693, height: 795)
        )
        let turned = StartSizes.withScreen(portraitSizes, window: landscape, columns: 88, rows: 20)
        #expect(turned == StartSizes(window: landscape, screen: .init(columns: 88, rows: 20)))
        #expect(requests(turned, landscape) == [.screenSize(columns: 88, rows: 20)])
    }

    @Test func whatIsKeptReadsBackAsItWasWritten() {
        let sizes = StartSizes.withMainWindow(StartSizes.withScreen(nil, window: portrait, columns: 31, rows: 52), window: portrait, size: Size(width: 1693, height: 795))
        #expect(StartSizes.decode(sizes.encode()) == sizes)
        #expect(StartSizes.decode(StartSizes(window: portrait).encode()) == StartSizes(window: portrait))
    }

    @Test func whatAndroidWroteReadsTheSame() {
        let android = #"{"window":"411x891 14 AUTO","mainW":1693,"mainH":795,"columns":31,"rows":52,"device":{"pointer":"coarse","hover":true,"dpr":2.625,"pixelScale":1.312}}"#
        #expect(
            StartSizes.decode(android) == StartSizes(
                window: portrait, mainWindow: Size(width: 1693, height: 795), screen: .init(columns: 31, rows: 52),
                device: MainWindowDevice(coarsePointer: true, hover: true, devicePixelRatio: 2.625, pixelScale: 1.312)
            )
        )
    }

    @Test func nothingKeptOrWhatNoVersionWroteIsNone() {
        #expect(StartSizes.decode(nil) == nil)
        #expect(StartSizes.decode("not json") == nil)
        #expect(StartSizes.decode("{}") == nil)
        #expect(StartSizes.decode(#"{"window":"\#(portrait)","mainW":0,"mainH":5,"columns":70000,"rows":20}"#) == StartSizes(window: portrait))
    }
}
