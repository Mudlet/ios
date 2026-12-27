import MudletCore
import SwiftUI

/// The library beside a page of it, where the window is wide, as Android's `ListDetail`: the pages open are one path,
/// as where they all go over the library, and this says which of the two each is in.
/// The folders gone into are the library's; what is opened from there, and all that opens from that, is beside it.
extension [ScriptRoute] {
    private var folders: Int { prefix { $0.isFolder }.count }

    /// The folders gone into in the library. Set with a page opened after them, that page takes the place of what was
    /// open beside it; without one, that stays.
    var inLibrary: [ScriptRoute] {
        get { Array(prefix(folders)) }
        set { self = newValue.count > newValue.folders ? newValue : newValue + besideLibrary }
    }

    /// What is open beside the library
    var besideLibrary: [ScriptRoute] {
        get { Array(dropFirst(folders)) }
        set { self = inLibrary + newValue }
    }

    /// Leaves the pages of an item gone, as leave, in the library and beside it each by itself: the list of a folder
    /// gone takes none of what is beside it along
    mutating func leaveEach(_ gone: (ScriptItemKey) -> Bool) {
        var library = inLibrary
        var beside = besideLibrary
        library.leave(gone)
        beside.leave(gone)
        self = library + beside
    }
}

extension ScriptRoute {
    var isFolder: Bool { if case .folder = self { true } else { false } }
    /// Whether nothing is typed in it, but only in what opens from it
    var isList: Bool { isFolder || self == .errors }
    var isTriggerFromLine: Bool { if case .triggerFromLine = self { true } else { false } }
}

/// What a row of the library beside its pages does in place of going to a page over itself
struct ScriptBeside {
    /// The page open there, which its row is marked for
    let shown: ScriptRoute?
    let open: (ScriptRoute) -> Void
}

extension EnvironmentValues {
    /// Nil where the library fills the window, and on the pages beside it
    @Entry var scriptBeside: ScriptBeside?
}

/// A row's way to a page: over the library, or beside it where there is room; a folder's list is always over it
struct ScriptLink<Label: View>: View {
    let route: ScriptRoute
    @ViewBuilder let label: Label
    @Environment(\.scriptBeside) private var beside

    var body: some View {
        if let beside, !route.isFolder {
            Button {
                beside.open(route)
            } label: {
                label
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.plain)
            .accessibilityAddTraits(beside.shown == route ? .isSelected : [])
        } else {
            NavigationLink(value: route) { label }
                .opensOnReturn()
        }
    }
}

extension View {
    /// Marks the list's row of route while that is open beside the library
    func markedBeside(_ route: ScriptRoute) -> some View { modifier(MarkedBeside(route: route)) }
}

private struct MarkedBeside: ViewModifier {
    let route: ScriptRoute
    @Environment(\.scriptBeside) private var beside

    func body(content: Content) -> some View {
        content.listRowBackground(beside?.shown == route ? Color.accentColor.opacity(0.15) : nil)
    }
}
