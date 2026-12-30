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

    // As high as the title and the search field leave a small phone on its side
    @Test(arguments: [ScreenHost.Variant.plain, .largestText])
    func aSearchThatFindsNothingSaysSoClearOfItsSwitches(_ variant: ScreenHost.Variant) async throws {
        let library = ScriptLibrary(engine: try ScreenHost.context().game.engine)
        let results = ScriptSearchResults(library: library, query: "zzz", options: .constant(ScriptSearchOptions()))
            .frame(height: 240)
        _ = try await ScreenHost.show(results, variant, ready: "Match Case") { _ in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            let switches = try #require(ScreenAudit.elements(in: window).first { $0.label == "Whole Words" }).frame
            let nothing = ScreenAudit.elements(in: window).first { $0.label.hasPrefix("No Results") }?.frame
            // Not made yet where it is below the list's foot
            if let nothing { #expect(nothing.minY >= switches.maxY, "\(nothing) over the switches, to \(switches)") }
            if variant == .plain { #expect(nothing != nil, "nothing says so") }
        }
    }

    @Test func aCalloutKeepsGotItInSightAtTheLargestTextOnAPhoneOnItsSide() async throws {
        let suite = "LargeTextScriptsTests.callout"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }
        let height: CGFloat = 290
        let screen = Color.black
            .featureCallout(
                .gameSwitching, wanted: true, place: .underTop, callouts: FeatureCallouts(defaults: defaults)
            )
            .frame(width: Self.smallWidth, height: height)
        _ = try await ScreenHost.show(screen, .largestText, ready: "Switch between") { elements in
            let windows = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }
            let window = try #require(windows.first)
            let foot = window.bounds.inset(by: window.safeAreaInsets).midY + height / 2
            let button = try #require(elements.first { $0.label == "Got it" }, "\(elements)").frame
            #expect(button.maxY <= foot, "Got it at \(button), the screen's foot at \(foot)")
        }
    }

    @Test func aScriptWindowsTitleIsNoHigherThanItsRowAtTheLargestText() async throws {
        let header = DockHeaderView(title: "Chat") {}.frame(width: 167, height: WindowsMetrics.header)
        let (elements, _) = try await ScreenHost.show(header, .largestText, ready: "Chat")
        let title = try #require(elements.first { $0.label == "Chat" }, "\(elements)").frame
        #expect(title.height <= WindowsMetrics.header, "the title at \(title)")
    }
}
