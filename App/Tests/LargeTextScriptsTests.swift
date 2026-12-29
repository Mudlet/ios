import MudletCore
import SwiftUI
import Testing

@testable import Mudlet

// Of that suite, which runs its tests one at a time: ScreenHost reads a screen's elements with a setting of the whole
// process
extension ScreenChecksTests {
    /// The width of the smallest iPhone
    private static let smallWidth: CGFloat = 375

    @Test func aScriptNoticesUndoIsOneLineAtTheLargestTextOnASmallPhone() async throws {
        let library = ScriptLibrary(engine: try ScreenHost.context().game.engine)
        let key = try #require(library.add(.alias, parent: 0, folder: false, name: "Before"))
        if let added = library.notices.first { library.shown(added) }
        var item = try #require(library.item(key))
        item.name = "Look about"
        library.edit(item)
        library.apply(key)
        let bar = ScriptNoticeBar(library: library, path: .constant([]), beside: false).frame(width: Self.smallWidth)
        let (elements, _) = try await ScreenHost.show(bar, .largestText, ready: "Saved")
        let undo = try #require(elements.first { $0.label == "Undo" }, "\(elements)").frame
        let largest = UITraitCollection(preferredContentSizeCategory: .accessibilityExtraExtraExtraLarge)
        let line = UIFont.preferredFont(forTextStyle: .body, compatibleWith: largest).lineHeight
        #expect(undo.height < line * 1.5, "Undo at \(undo), with lines \(line) high")
    }

    @Test func theKindsNamesAreNotBrokenAtTheLargestTextOnASmallPhone() async throws {
        let context = try ScreenHost.context()
        context.engine.settings.set(AppSetting.scriptEditorDesign, .current)
        let engine = context.game.engine
        let library = ScriptLibraryView(
            library: ScriptLibrary(engine: engine), variables: LuaVariables(engine: engine),
            errors: ErrorConsole(engine: engine)
        )
        .environment(context.engine)
        .environment(\.horizontalSizeClass, .compact)
        .frame(width: Self.smallWidth)
        let (elements, _) = try await ScreenHost.show(library, .largestText, ready: "Triggers")
        let triggers = try #require(elements.first { $0.label.hasPrefix("Triggers") }, "\(elements)").frame
        let aliases = try #require(elements.first { $0.label.hasPrefix("Aliases") }, "\(elements)").frame
        // Aliases fits its row either way
        #expect(abs(triggers.height - aliases.height) < 4, "Triggers at \(triggers), Aliases at \(aliases)")
    }
}
