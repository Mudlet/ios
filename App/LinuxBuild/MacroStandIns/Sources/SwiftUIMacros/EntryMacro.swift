import SwiftCompilerPlugin
import SwiftSyntax
import SwiftSyntaxMacros

/// `@Entry var name: T = value` in an extension of `EnvironmentValues`, `FocusedValues`, `Transaction` or
/// `ContainerValues`: an accessor reading and writing a key, and the key, as SwiftUI's own expands it.
public struct EntryMacro: AccessorMacro, PeerMacro {
    public static func expansion(
        of node: AttributeSyntax, providingAccessorsOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [AccessorDeclSyntax] {
        guard let binding = try Entry(declaration).binding else { return [] }
        let key = "__Key_\(binding.name)"
        return [
            "get { self[\(raw: key).self] }",
            "set { self[\(raw: key).self] = newValue }",
        ]
    }

    public static func expansion(
        of node: AttributeSyntax, providingPeersOf declaration: some DeclSyntaxProtocol,
        in context: some MacroExpansionContext
    ) throws -> [DeclSyntax] {
        let entry = try Entry(declaration)
        guard let binding = entry.binding else { return [] }
        let extended = context.lexicalContext.lazy.compactMap { $0.as(ExtensionDeclSyntax.self) }.first?
            .extendedType.trimmedDescription.split(separator: ".").last.map(String.init)
        let keyProtocol: String
        switch extended {
        case "FocusedValues": keyProtocol = "SwiftUI.FocusedValueKey"
        case "Transaction": keyProtocol = "SwiftUI.TransactionKey"
        case "ContainerValues": keyProtocol = "SwiftUI.ContainerValueKey"
        default: keyProtocol = "SwiftUI.EnvironmentKey"
        }
        // A FocusedValueKey's Value is the wrapped type of the optional the entry declares
        var type = binding.type
        if extended == "FocusedValues", let wrapped = binding.type.flatMap(Self.unwrapped) { type = wrapped }
        let value = binding.value ?? "nil"
        let declaredType = type.map { ": \($0)" } ?? ""
        let defaultValue: String =
            extended == "FocusedValues"
            ? "typealias Value = \(type ?? "Never")"
            : type == nil ? "static let defaultValue = \(value)" : "static var defaultValue\(declaredType) { \(value) }"
        return ["private struct __Key_\(raw: binding.name): \(raw: keyProtocol) { \(raw: defaultValue) }"]
    }

    static func unwrapped(_ type: String) -> String? {
        if type.hasSuffix("?") { return String(type.dropLast()).trimmingParentheses }
        if type.hasPrefix("Optional<"), type.hasSuffix(">") { return String(type.dropFirst(9).dropLast()) }
        return nil
    }
}

private extension String {
    var trimmingParentheses: String {
        hasPrefix("(") && hasSuffix(")") ? String(dropFirst().dropLast()) : self
    }
}

struct Entry {
    struct Binding {
        var name: String
        var type: String?
        var value: String?
    }

    var binding: Binding?

    init(_ declaration: some DeclSyntaxProtocol) throws {
        guard let variable = declaration.as(VariableDeclSyntax.self), let first = variable.bindings.first,
            let pattern = first.pattern.as(IdentifierPatternSyntax.self)
        else { throw EntryError.notAVariable }
        binding = Binding(
            name: pattern.identifier.trimmedDescription,
            type: first.typeAnnotation?.type.trimmedDescription,
            value: first.initializer?.value.trimmedDescription
        )
    }
}

enum EntryError: Error, CustomStringConvertible {
    case notAVariable
    var description: String { "@Entry applies to a stored var" }
}

@main
struct Plugin: CompilerPlugin {
    let providingMacros: [any Macro.Type] = [EntryMacro.self]
}
