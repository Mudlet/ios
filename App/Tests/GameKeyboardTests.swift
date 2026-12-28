import MudletCore
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// Which of the game screen's fields has the keyboard as something comes over the game and goes
@MainActor
@Suite(.serialized, .keyboardTurn) struct GameKeyboardTests {
    // A game starts or stops hiding what is typed while a question is over it: the other field takes the line's place
    @Test(arguments: [false, true])
    func aFieldThatComesUnderAQuestionHasTheKeyboardOnlyOnceItCloses(hides: Bool) async throws {
        let context = try ScreenHost.context()
        let game = context.game
        game.hiddenInput(!hides)
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let window = UIWindow(windowScene: scene)
        let make = try #require(UITestScreens.screens["game"])
        window.rootViewController = UIHostingController(rootView: make(context).environment(\.scenePhase, .active))
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        func field(secure: Bool) -> UITextField? {
            window.rootViewController?.view.flatMap { Self.field(in: $0, secure: secure) }
        }
        func typing(secure: Bool) -> Bool { field(secure: secure)?.isFirstResponder == true }

        try await until("the line has the keyboard") {
            typing(secure: !hides) || field(secure: !hides)?.becomeFirstResponder() == true
        }
        // For SwiftUI to have heard of it
        try await Task.sleep(for: .milliseconds(500))
        let certificate = RefusedCertificate(issuedTo: "other.example", serial: "02", others: true)
        game.certificateRefused(certificate)
        try await until("the question is up") {
            let presented = window.rootViewController?.presentedViewController
            return presented != nil && presented?.isBeingPresented == false
        }
        game.hiddenInput(hides)
        for _ in 0..<15 {
            try await Task.sleep(for: .milliseconds(100))
            #expect(!typing(secure: hides), "the keyboard comes up over the question")
        }
        #expect(field(secure: hides) != nil)
        #expect(game.dismissCertificate(certificate))
        try await until("the line has the keyboard again") { typing(secure: hides) }
    }

    private func until(_ what: Comment, _ holds: () -> Bool) async throws {
        for _ in 0..<150 {
            if holds() { return }
            try await Task.sleep(for: .milliseconds(100))
        }
        Issue.record(what)
    }

    private static func field(in view: UIView, secure: Bool) -> UITextField? {
        if let field = view as? UITextField, field.isSecureTextEntry == secure { return field }
        return view.subviews.lazy.compactMap { Self.field(in: $0, secure: secure) }.first
    }
}
