import Foundation
import GameController
import Testing

/// Has the app take a hardware keyboard for attached, or for gone; nil for whichever is so
@MainActor
func attachKeyboard(_ attached: Bool?) {
    let defaults = UserDefaults.standard
    defaults.removeObject(forKey: "keepHardwareKeyboard")
    defaults.removeObject(forKey: "ignoreHardwareKeyboard")
    if let attached { defaults.set(true, forKey: attached ? "keepHardwareKeyboard" : "ignoreHardwareKeyboard") }
    NotificationCenter.default.post(name: .GCKeyboardDidDisconnect, object: nil)
}

/// Has the suites whose fields take the keyboard run one after the other: suites run at once in one process, and
/// another's field takes the keyboard from one still at work
struct KeyboardTurn: SuiteTrait, TestScoping {
    private actor Turn {
        static let shared = Turn()
        private var taken = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func take() async {
            guard taken else {
                taken = true
                return
            }
            await withCheckedContinuation { waiting.append($0) }
        }

        func give() {
            if waiting.isEmpty { taken = false } else { waiting.removeFirst().resume() }
        }
    }

    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        await Turn.shared.take()
        let result: Result<Void, any Error>
        do { result = .success(try await function()) } catch { result = .failure(error) }
        await Turn.shared.give()
        try result.get()
    }
}

extension Trait where Self == KeyboardTurn {
    static var keyboardTurn: Self { Self() }
}

/// The same for one test of a suite whose others need no keyboard
struct TestsKeyboardTurn: TestTrait, TestScoping {
    func provideScope(
        for test: Test, testCase: Test.Case?, performing function: @Sendable () async throws -> Void
    ) async throws {
        try await KeyboardTurn().provideScope(for: test, testCase: testCase, performing: function)
    }
}

extension Trait where Self == TestsKeyboardTurn {
    static var takesKeyboardTurn: Self { Self() }
}
