import MudletCore
import MudletCoreTesting
import SwiftUI
import Testing

@testable import Mudlet

/// The game's screen in what its title and the keyboard leave of the smallest iPhone
private struct GameOverAKeyboard: View {
    static let size = CGSize(width: 375, height: 325)
    let context: UITestScreens.Context

    /// Where it is in the window, in whose middle it is
    static func frame(in window: UIWindow) -> CGRect {
        let safe = window.bounds.inset(by: window.safeAreaInsets)
        return CGRect(
            x: safe.midX - size.width / 2, y: safe.midY - size.height / 2, width: size.width, height: size.height
        ).insetBy(dx: -1, dy: -1)
    }

    var body: some View {
        GameView(game: context.game, profile: context.engine.profiles.first, kept: context.kept)
            .environment(context.engine)
            // On an iPad too
            .environment(\.horizontalSizeClass, .compact)
            .frame(width: Self.size.width, height: Self.size.height)
    }
}

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    // A drop with the keyboard up is where the screen has the least room for the most
    @Test func aDropAtTheLargestTextLeavesTheBannerWholeAndTheInputLineOverTheKeyboard() async throws {
        for retries in [false, true] {
            let control = FakeEngineControl(
                host: nil, profiles: [Profile(name: "Fake", host: "fake.example", autoReconnect: retries)])
            let engine = AppEngine(
                passwords: PasswordStore(items: MemorySecrets()), control: control,
                settings: AppSettings(store: MemorySettingsStore()))
            control.host = engine
            let context = UITestScreens.Context(engine: engine, game: try #require(try engine.connect("Fake")))
            try #require(context.game.engine as? FakeEngine).play([.disconnect])
            let words = String(localized: retries ? .gameBannerReconnecting("Fake") : .gameBannerDropped("Fake"))
            _ = try await ScreenHost.show(GameOverAKeyboard(context: context), .largestText, ready: words) { elements in
                let window = try Self.keyWindow()
                let screen = GameOverAKeyboard.frame(in: window)
                func frame(_ label: String) throws -> CGRect {
                    try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                }
                let banner = try frame(words)
                // As tall as its words are at one of the sizes it may have, rather than cut off
                let sizes: [UIContentSizeCategory] = [
                    .accessibilityMedium, .accessibilityLarge, .accessibilityExtraLarge, .accessibilityExtraExtraLarge,
                    .accessibilityExtraExtraExtraLarge,
                ]
                let heights = sizes.map { size in
                    (words as NSString).boundingRect(
                        with: CGSize(width: GameOverAKeyboard.size.width - 32, height: .infinity),
                        options: .usesLineFragmentOrigin, attributes: [.font: Self.body(size)], context: nil
                    ).height
                }
                #expect(heights.contains { abs($0 - banner.height) < 4 }, "\(words) at \(banner), none of \(heights)")
                let reconnect = try frame(retries ? "Reconnect to Fake now" : "Reconnect to Fake")
                let line = try frame("Command")
                let buttons = try ["Complete the word", "Previous command", "Next command", "Send"].map(frame)
                for control in [reconnect, line] + buttons {
                    #expect(screen.contains(control), "\(control) in \(screen), of \(elements)")
                }
                let lineHeight = Self.body(.accessibilityExtraExtraExtraLarge).lineHeight
                #expect(line.height >= lineHeight - 2, "the input line at \(line)")
                #expect(reconnect.maxY <= line.minY)
                #expect(buttons.allSatisfy { $0.minY >= line.maxY - 1 }, "\(buttons) under \(line)")
            }
        }
    }

    // As the keyboard comes, the button that hides it joins the others: 44 points and 4 beside it
    @Test func theInputLinesButtonsLeaveRoomForTheKeyboardsAtTheLargestText() async throws {
        let context = try ScreenHost.context()
        let (elements, _) = try await ScreenHost.show(
            GameOverAKeyboard(context: context), .largestText, ready: "Complete the word")
        let first = try #require(elements.first { $0.label == "Complete the word" }).frame
        let last = try #require(elements.first { $0.label == "Send" }).frame
        let room = GameOverAKeyboard.size.width - 32
        #expect(last.maxX - first.minX + 48 <= room, "from \(first) to \(last), in \(room)")
    }

    @Test func theNoteThatNothingCompletesLeavesTheButtonsInSightAtTheLargestText() async throws {
        let context = try ScreenHost.context()
        context.kept.typed.put("zzz", whole: false)
        _ = try await ScreenHost.show(
            GameOverAKeyboard(context: context), .largestText, ready: "Complete the word"
        ) { _ in
            let window = try Self.keyWindow()
            let complete = try #require(
                ScreenAudit.first(in: window) {
                    $0.isAccessibilityElement && $0.accessibilityLabel == "Complete the word"
                })
            #expect(complete.accessibilityActivate())
            try await Task.sleep(for: .milliseconds(700))
            let elements = ScreenAudit.elements(in: window)
            let screen = GameOverAKeyboard.frame(in: window)
            for label in [String(localized: .inputNoCompletion), "Complete the word", "Send"] {
                let frame = try #require(elements.first { $0.label == label }, "no \(label) among \(elements)").frame
                #expect(screen.contains(frame), "\(label) at \(frame) in \(screen)")
            }
        }
    }

    private static func keyWindow() throws -> UIWindow {
        let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
        return try #require(windows.first)
    }

    private static func body(_ size: UIContentSizeCategory) -> UIFont {
        .preferredFont(
            forTextStyle: .body, compatibleWith: UITraitCollection(preferredContentSizeCategory: size))
    }
}
