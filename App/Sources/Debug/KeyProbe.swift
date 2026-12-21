#if DEBUG
    import ObjectiveC
    import SwiftUI
    import UIKit

    // Probe, not for main: what Command-E reaches on the game screen
    @MainActor
    @Observable
    final class KeyProbe {
        static let shared = KeyProbe()
        var log: [String] = []

        static func note(_ entry: String) {
            shared.log.append(entry)
        }

        nonisolated(unsafe) private static var installed = false

        static func install() {
            guard !installed else { return }
            installed = true
            let find = NSSelectorFromString("useSelectionForFind:")
            if let method = class_getInstanceMethod(UITextField.self, find) {
                typealias Call = @convention(c) (AnyObject, Selector, AnyObject?) -> Void
                let original = unsafeBitCast(method_getImplementation(method), to: Call.self)
                let block: @convention(block) (AnyObject, AnyObject?) -> Void = { field, sender in
                    MainActor.assumeIsolated { note("useSelectionForFind \(type(of: field))") }
                    original(field, find, sender)
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
            } else {
                note("UITextField has no useSelectionForFind:")
            }
            let can = #selector(UIResponder.canPerformAction(_:withSender:))
            if let method = class_getInstanceMethod(UITextField.self, can) {
                typealias Call = @convention(c) (AnyObject, Selector, Selector, AnyObject?) -> Bool
                let original = unsafeBitCast(method_getImplementation(method), to: Call.self)
                let block: @convention(block) (AnyObject, Selector, AnyObject?) -> Bool = { field, action, sender in
                    let result = original(field, can, action, sender)
                    if action == find {
                        MainActor.assumeIsolated { note("canPerform useSelectionForFind \(result)") }
                    }
                    return result
                }
                method_setImplementation(method, imp_implementationWithBlock(block))
            }
        }
    }

    struct KeyProbeLabel: View {
        var body: some View {
            Text(verbatim: KeyProbe.shared.log.suffix(12).joined(separator: " | "))
                .font(.system(size: 6))
                .opacity(0.02)
                .accessibilityIdentifier("keyProbe")
                .allowsHitTesting(false)
        }
    }
#endif
