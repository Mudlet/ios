import SwiftUI
import Testing
import UIKit

@testable import Mudlet

/// The input line in a window of its own, with the keyboard
@MainActor
private final class HostedInputLine {
    private struct Line: View {
        let typed: TypedLine
        let hidden: Bool
        let clears: Bool
        let onSend: (String) -> Void
        @State private var request: InputLine.Request? = .focus

        var body: some View {
            InputLine(
                typed: typed, hiddenInput: hidden, history: [], request: request, onRequestDone: { request = nil },
                onSend: {
                    onSend($0)
                    return true
                },
                onSendHidden: {
                    onSend($0)
                    return true
                },
                onDismissHidden: {}, onComplete: { _ in "" }, clearAfterSend: clears)
        }
    }

    let field: UITextField
    let typed = TypedLine()
    private(set) var sent: [String] = []
    private let window: UIWindow

    init(hidden: Bool, clears: Bool = true) async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        let window = UIWindow(windowScene: scene)
        self.window = window
        var send: (String) -> Void = { _ in }
        window.rootViewController = UIHostingController(
            rootView: Line(typed: typed, hidden: hidden, clears: clears, onSend: { send($0) }))
        window.makeKeyAndVisible()
        var found: UITextField?
        // The focus, and Return's delegate with it, come only once the simulator has drawn the line
        for _ in 0..<300 where found == nil {
            try await Task.sleep(for: .milliseconds(100))
            found = Self.field(in: window)
        }
        field = try #require(found, "the line has not taken the focus")
        send = { [unowned self] in sent.append($0) }
    }

    func close() {
        window.isHidden = true
        window.rootViewController = nil
    }

    /// The field, once Return on it sends
    private static func field(in view: UIView) -> UITextField? {
        if let field = view as? UITextField {
            return field.isFirstResponder && field.delegate is ReturnDelegate ? field : nil
        }
        return view.subviews.lazy.compactMap { Self.field(in: $0) }.first
    }

    /// Types the line and Return with no update of SwiftUI's in between, as fast typing can
    func enter(_ line: String) {
        for letter in line { field.insertText(String(letter)) }
        #expect(field.delegate?.textFieldShouldReturn?(field) == false)
    }
}

@MainActor
@Suite(.serialized, .keyboardTurn) struct InputLineReturnTests {
    @Test(arguments: [false, true], [false, true])
    func theNextLineDoesNotJoinTheOneSent(hidden: Bool, atOnce: Bool) async throws {
        let line = try await HostedInputLine(hidden: hidden)
        defer { line.close() }
        line.enter("look")
        // Long enough for SwiftUI to have brought the field up to date
        if !atOnce { try await Task.sleep(for: .milliseconds(500)) }
        #expect(line.field.text == "")
        line.enter("north")
        #expect(line.sent == ["look", "north"])
    }

    // Diagnostics: a replacement without Return, as Tab's and the history's, and a line kept once sent
    @Test func probeReplacedWithinAnUpdate() async throws {
        let line = try await HostedInputLine(hidden: false)
        defer { line.close() }
        for letter in "nor" { line.field.insertText(String(letter)) }
        line.typed.put("north")
        try await Task.sleep(for: .milliseconds(500))
        #expect(line.field.text == "north")
        line.field.insertText("x")
        #expect(line.typed.text == "northx")
    }

    @Test func probeKeptLineIsReplaced() async throws {
        let line = try await HostedInputLine(hidden: false, clears: false)
        defer { line.close() }
        line.enter("look")
        try await Task.sleep(for: .milliseconds(500))
        line.field.insertText("q")
        #expect(line.typed.text == "q")
    }
}
