import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxMacros

/// `#Preview { ... }`: its body in a function of its own, so the build still type-checks it, though nothing
/// shows it.
public struct SwiftUIView: DeclarationMacro {
    public static func expansion(
        of node: some FreestandingMacroExpansionSyntax, in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        guard let body = node.trailingClosure ?? node.arguments.last?.expression.as(ClosureExprSyntax.self) else {
            return []
        }
        let name = context.makeUniqueName("preview")
        return [
            """
            @MainActor @SwiftUI.ViewBuilder private func \(name)() -> some SwiftUI.View {
            \(body.statements)
            }
            """
        ]
    }
}

/// `@Previewable`, on a preview's `@State`: nothing to add.
public struct Previewable: PeerMacro {
    public static func expansion(
        of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] { [] }
}

@main
struct Plugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [SwiftUIView.self, Previewable.self]
}
