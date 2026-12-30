import MudletCore
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

@MainActor @Observable
private final class Asking {
    var request: ScriptAddRequest?
    var added: [ScriptItemKey] = []
    var sheetWasUp = false
}

private struct Asks: View {
    @Bindable var asking: Asking
    let library: ScriptLibrary
    let sheetIsUp: @MainActor () -> Bool

    var body: some View {
        Text(verbatim: "Library")
            .scriptAddQuestion($asking.request, library: library) { key, _ in
                asking.sheetWasUp = sheetIsUp()
                asking.added.append(key)
            }
    }
}

/// The sheet that asks for a new script item's name
@MainActor
@Suite(.serialized, .keyboardTurn) struct TextQuestionTests {
    @Test func aNewItemIsAddedOnceAndOpenedOnceItsQuestionHasGoneAndTheNextStartsEmpty() async throws {
        let library = ScriptLibrary(engine: try ScreenHost.context().game.engine)
        library.ask(.trigger)
        let before = library.lists[.trigger]?.count ?? 0
        let asking = Asking()
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let window = UIWindow(windowScene: scene)
        window.rootViewController = UIHostingController(
            rootView: Asks(asking: asking, library: library) { Self.sheet(in: window) != nil }
                .environment(\.scenePhase, .active))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }

        let first = try await Self.ask(asking, in: window)
        first.insertText("Dodge")
        // Twice, as by a key held down, before the sheet has gone
        for _ in 0..<2 { _ = first.delegate?.textFieldShouldReturn?(first) }
        try await until("the item is opened") { !asking.added.isEmpty }
        #expect(!asking.sheetWasUp, "its page asks for the keyboard the sheet has")
        #expect(asking.added.count == 1)
        #expect(library.lists[.trigger]?.count == before + 1)
        #expect(library.item(asking.added[0])?.name == "Dodge")

        let cancelled = try await Self.ask(asking, in: window)
        #expect(cancelled.text?.isEmpty != false, "the last name is still there")
        cancelled.insertText("Never")
        asking.request = nil
        try await until("the question has gone") { Self.sheet(in: window) == nil }
        #expect(library.lists[.trigger]?.count == before + 1)
        #expect(asking.added.count == 1)

        let unnamed = try await Self.ask(asking, in: window)
        #expect(unnamed.text?.isEmpty != false, "a cancelled name is still there")
        _ = unnamed.delegate?.textFieldShouldReturn?(unnamed)
        try await until("the unnamed item is opened") { asking.added.count == 2 }
    }

    /// Asks for a trigger's name, and gives the field once it has the keyboard
    private static func ask(_ asking: Asking, in window: UIWindow) async throws -> UITextField {
        asking.request = ScriptAddRequest(kind: .trigger, parent: 0, folder: false)
        try await until("the field has the keyboard") {
            sheet(in: window)?.isBeingPresented == false
                && sheet(in: window).flatMap { field(in: $0.view) }?.isFirstResponder == true
        }
        return try #require(sheet(in: window).flatMap { field(in: $0.view) })
    }

    private static func sheet(in window: UIWindow) -> UIViewController? {
        window.rootViewController?.presentedViewController
    }

    private static func field(in view: UIView) -> UITextField? {
        (view as? UITextField) ?? view.subviews.lazy.compactMap { field(in: $0) }.first
    }
}
