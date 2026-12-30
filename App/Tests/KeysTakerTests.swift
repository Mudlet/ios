import GameController
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

@MainActor
@Suite(.serialized, .keyboardTurn) struct KeysTakerTests {
    /// Has the app take a hardware keyboard for attached, or for gone
    private func attach(_ attached: Bool?) {
        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "keepHardwareKeyboard")
        defaults.removeObject(forKey: "ignoreHardwareKeyboard")
        if let attached { defaults.set(true, forKey: attached ? "keepHardwareKeyboard" : "ignoreHardwareKeyboard") }
        NotificationCenter.default.post(name: .GCKeyboardDidDisconnect, object: nil)
    }

    private func takerView(in view: UIView) -> KeysTaker.TakerView? {
        (view as? KeysTaker.TakerView) ?? view.subviews.lazy.compactMap { takerView(in: $0) }.first
    }

    /// A window with the taker, which has the keys
    private func shown(_ taker: KeysTaker, _ cover: CoverProbe) async throws -> (UIWindow, KeysTaker.TakerView) {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        taker.takes = true
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(rootView: Color.clear.keysTaker(taker).coverProbe(cover))
        window.makeKeyAndVisible()
        try await until("the taker is not on the screen") { takerView(in: window) != nil && cover.inWindow }
        let view = try #require(takerView(in: window))
        #expect(view.becomeFirstResponder())
        return (window, view)
    }

    // An arrow in the open games' list would move the caret, and Esc end it, under the list
    @Test(arguments: [true, false])
    func whatComesOverTheCaretHasItsKeysAndTheLineOnlyAKeyboards(attachedStill: Bool) async throws {
        attach(true)
        defer { attach(nil) }
        let (taker, cover) = (KeysTaker(), CoverProbe())
        var ended = false
        taker.onGivenUp = { ended = true }
        let (window, view) = try await shown(taker, cover)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        #expect(cover.keys === view && cover.keysInWindow === view && cover.typing == nil)

        let keyboard = SwitcherKeyboard()
        keyboard.lend(from: cover, listShown: false)
        #expect(!view.isFirstResponder && ended && keyboard.owed)

        attach(attachedStill)
        var (toTheLine, closing) = (false, true)
        keyboard.giveBack(over: cover, listShown: false, always: true, closing: { closing }) {
            toTheLine = keyboard.owesCaret
        }
        // The line would be that of the game being closed
        try await Task.sleep(for: .milliseconds(300))
        #expect(!toTheLine && keyboard.owed)
        closing = false
        try await until("the keys are still owed") { !keyboard.owed }
        #expect(toTheLine == attachedStill)
    }

    // Its focus went to an alert, say, which leaves the first responder where it is
    @Test func theLineHasTheKeysOfACaretThatEndedWithThem() async throws {
        attach(true)
        defer { attach(nil) }
        let (taker, cover) = (KeysTaker(), CoverProbe())
        let (window, view) = try await shown(taker, cover)
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        taker.takes = false
        #expect(view.isFirstResponder)
        let keyboard = SwitcherKeyboard()
        keyboard.lendCaret()
        var toTheLine = false
        keyboard.giveBack(over: cover, listShown: true, always: true, closing: { false }) {
            toTheLine = keyboard.owesCaret
        }
        try await until("the keys are still owed") { !keyboard.owed }
        #expect(toTheLine)
    }
}
