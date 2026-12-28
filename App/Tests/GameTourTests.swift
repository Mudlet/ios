import Foundation
import SwiftUI
import Testing

@testable import Mudlet

// The tour is due once, again after Take a UI tour, and on each UI test's run; its steps are desktop's, in its order
@MainActor struct GameTourTests {
    private let defaults: UserDefaults

    init() throws {
        let name = "GameTourTests.\(UUID().uuidString)"
        defaults = try #require(UserDefaults(suiteName: name))
        defaults.removePersistentDomain(forName: name)
    }

    @Test func dueOnceAndAgainAfterTakeAUITour() {
        let shown = GameTourShown(defaults: defaults)
        #expect(shown.due)
        shown.started()
        #expect(!shown.due)
        #expect(defaults.bool(forKey: "gameTourShown"))
        shown.takeAgain()
        #expect(shown.due)
    }

    @Test func theStepsAreDesktopsInItsOrder() {
        #expect(TourStep.allCases.map(\.target) == [nil, .console, .inputLine, .scripts, .settings, nil])
    }
}

/// The game's screen pushed over the list of games, with the tour over it, as a phone's `RootView` shows them
private struct PushedGame: View {
    let context: UITestScreens.Context
    let tour: UserDefaults
    let held: Bool
    @State private var column = NavigationSplitViewColumn.sidebar

    var body: some View {
        NavigationSplitView(preferredCompactColumn: $column) {
            Text(verbatim: "Games")
        } detail: {
            NavigationStack {
                GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
            }
            .gameTour(held: held, shown: GameTourShown(defaults: tour))
        }
        .environment(context.engine)
        .task {
            try? await Task.sleep(for: .milliseconds(500))
            column = .detail
        }
    }
}

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    @Test(arguments: [ScreenHost.Variant.plain, .rightToLeft], [false, true])
    func theTourLightsTheTitleBarsButtonsOnceTheScreenIsPushed(_ variant: ScreenHost.Variant, asOnMain: Bool) async throws {
        probeAsOnMain = asOnMain
        defer { probeAsOnMain = false }
        let suite = "GameTourTests.\(variant)"
        let tour = try #require(UserDefaults(suiteName: suite))
        tour.removePersistentDomain(forName: suite)
        defer { tour.removePersistentDomain(forName: suite) }
        let context = try ScreenHost.context()
        // The tour hides the screen under it from accessibility, so the buttons are found without it
        let (elements, _) = try await ScreenHost.show(
            PushedGame(context: context, tour: tour, held: true), variant, ready: "Scripts of")
        let buttons = try ["Scripts of Fake", "Game"].map { label in
            try #require(elements.first { $0.label == label }, "no button \(label)").frame
        }
        let game = PushedGame(context: context, tour: tour, held: false)
        _ = try await ScreenHost.show(game, variant, ready: "Welcome") { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            window.overrideUserInterfaceStyle = .light
            for _ in 0..<2 { try await Self.nextStep(in: window) }
            // As drawn, as the light is no element here
            for (lit, dimmed) in [(0, 1), (1, 0)] {
                try await Self.nextStep(in: window)
                let picture = UIGraphicsImageRenderer(bounds: window.bounds).image { _ in
                    window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
                }
                try? FileManager.default.createDirectory(atPath: "/tmp/fight", withIntermediateDirectories: true)
                try? picture.pngData()?.write(to: URL(filePath: "/tmp/fight/tour-\(variant)-\(asOnMain)-\(lit).png"))
                let bright = try buttons.map { try Self.brightness(of: window, in: $0) }
                if lit == 0, !asOnMain { Self.probe(window) }
                print("TOUR main \(asOnMain) \(variant) \(buttons) bright \(bright)")
                #expect(bright[lit] > bright[dimmed] + 0.2, "the buttons at \(buttons) are this bright: \(bright)")
            }
        }
    }

    private static func probe(_ window: UIWindow) {
        for (name, view) in ProbeMark.all {
            guard let view = view() else { print("TOURMARK \(name) gone"); continue }
            var chain: [String] = []
            var at: UIView? = view
            while let up = at { chain.append("\(type(of: up))"); at = up.superview }
            print("TOURMARK \(name) window \(view.window != nil) \(view.convert(view.bounds, to: nil)) \(chain.prefix(14))")
        }
        var bars: [UINavigationBar] = []
        func look(_ view: UIView) {
            if let bar = view as? UINavigationBar { bars.append(bar) }
            view.subviews.forEach(look)
        }
        look(window)
        for bar in bars {
            print("TOURBAR \(bar.frame) hidden \(bar.isHidden) items \(bar.items?.count ?? -1)")
            for group in (bar.topItem?.trailingItemGroups ?? []) + (bar.topItem?.leadingItemGroups ?? []) {
                for item in group.barButtonItems {
                    print(
                        "TOURBAR item title \(item.title ?? "-") label \(item.accessibilityLabel ?? "-") id \(item.accessibilityIdentifier ?? "-") custom \(item.customView.map { "\(type(of: $0))" } ?? "-") frame \(item.frame(in: window).map { "\($0)" } ?? "nil") \(type(of: item))"
                    )
                }
            }
            let tree = bar.perform(Selector(("recursiveDescription")))?.takeUnretainedValue() as? String ?? ""
            for line in tree.split(separator: "\n").prefix(90) { print("TOURTREE \(line.prefix(230))") }
        }
    }

    /// How bright what the window shows in area is on average, from 0, black, to 1
    private static func brightness(of window: UIWindow, in area: CGRect) throws -> Double {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let image = UIGraphicsImageRenderer(bounds: area, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        var pixel: [UInt8] = [0]
        let drawn = pixel.withUnsafeMutableBytes { bytes in
            let context = CGContext(
                data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 1,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue)
            // One pixel of the whole, which is its average
            context?.interpolationQuality = .high
            if let picture = image.cgImage { context?.draw(picture, in: CGRect(x: 0, y: 0, width: 1, height: 1)) }
            return context != nil && image.cgImage != nil
        }
        try #require(drawn, "the window was not drawn")
        return Double(pixel[0]) / 255
    }

    private static func nextStep(in window: UIWindow) async throws {
        let next = try #require(
            ScreenAudit.first(in: window) { $0.isAccessibilityElement && $0.accessibilityLabel == "Next" }, "no Next")
        #expect(next.accessibilityActivate())
        try await Task.sleep(for: .milliseconds(700))
    }
}
