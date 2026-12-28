import MudletCore
import SwiftUI

/// "Help and about": the app's version, Mudlet's help pages, where the source code is, and the licence of everything
/// the app bundles, as Android's About screen.
struct AboutView: View {
    /// The app's engine, for Report a problem; nil where there is none, as in a preview
    let engine: AppEngine?
    /// The Mudlet the engine was built from, as the app's bundle says
    var engineInfo = EngineInfo.bundled
    /// The tour is asked for, as this closes
    var tourAsked: () -> Void = {}
    @State private var licences = LicenceListState.load()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text(.aboutVersion(Self.version, Self.build))
                // Left out where the app carries no engine's details, rather than an empty "Mudlet"
                if !engineInfo.version.isEmpty {
                    Text(.aboutEngineMudlet(engineInfo.version))
                }
                Text(
                    engineInfo.commit.isEmpty
                        ? .aboutEngineCommitUnknown : .aboutEngineCommit(String(engineInfo.commit.prefix(12))))
            }
            UpdatesSection()
            Section {
                NavigationLink {
                    ReportProblemView(engine: engine)
                } label: {
                    Label {
                        Text(.aboutReport)
                    } icon: {
                        Image(systemName: "exclamationmark.bubble")
                    }
                }
                .opensOnReturn()
            }
            Section {
                // The tour between the reference and the community, as on Android
                ForEach(HelpLink.all.prefix(2)) { link in
                    Link(destination: link.url) {
                        Label(link.label, systemImage: link.symbol)
                    }
                }
                Button {
                    tourAsked()
                    dismiss()
                } label: {
                    Label {
                        Text(.helpTour)
                    } icon: {
                        Image(systemName: "signpost.right")
                    }
                }
                ForEach(HelpLink.all.dropFirst(2)) { link in
                    Link(destination: link.url) {
                        Label(link.label, systemImage: link.symbol)
                    }
                }
                ChangelogLink()
            } header: {
                Text(.aboutHelpHeading).sectionHeading()
            }
            Section {
                Text(.aboutFreeSoftware)
                Link(destination: HelpLink.appSource(commit: Self.commit)) { Text(.aboutSourceApp) }
                Link(destination: HelpLink.mudletSource(commit: engineInfo.commit)) { Text(.aboutSourceMudlet) }
                Text(.aboutQtNotice)
                Link(destination: HelpLink.qtSource) { Text(.aboutQtSource(HelpLink.qtVersion)) }
                Link(destination: HelpLink.qtRelink) { Text(.aboutQtRelink) }
            } header: {
                Text(.aboutFreeSoftwareHeading).sectionHeading()
            }
            switch licences {
            case .loaded(let components):
                ForEach(LicenceGroup.allCases, id: \.self) { group in
                    let inGroup = components.filter { $0.group == group }
                    if !inGroup.isEmpty {
                        Section {
                            ForEach(inGroup, id: \.id) { component in
                                NavigationLink {
                                    LicenceView(component: component)
                                } label: {
                                    LicenceRow(component: component)
                                }
                                .accessibilityHint(Text(.aboutOpenLicence))
                                .opensOnReturn()
                            }
                        } header: {
                            Text(group.heading).sectionHeading()
                        }
                    }
                }
            case .missing:
                Section {
                    Text(.aboutLicencesMissing)
                } header: {
                    Text(.aboutLicencesHeading).sectionHeading()
                }
            case .failed(let reason):
                Section {
                    Text(.aboutLoadFailed(reason))
                } header: {
                    Text(.aboutLicencesHeading).sectionHeading()
                }
            }
        }
        .modifier(CoverTries())
        .navigationTitle(Text(.aboutTitle))
    }

    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? ""
    }

    /// The commit build-ipa.sh built, with "-dirty" after it where the checkout had changes; empty for Xcode's builds
    static var commit: String {
        Bundle.main.object(forInfoDictionaryKey: "MudletCommit") as? String ?? ""
    }
}

/// A component of the licence list: its name, and its version and licence under it.
private struct LicenceRow: View {
    let component: Component

    var body: some View {
        VStack(alignment: .leading) {
            Text(verbatim: component.name)
            Group {
                if component.version.isEmpty {
                    Text(verbatim: component.licence)
                } else {
                    Text(.aboutComponentVersionLicence(component.version, component.licence))
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

/// A page Mudlet's desktop Help menu opens in the browser, with its name there.
struct HelpLink: Identifiable {
    let label: LocalizedStringResource
    let url: URL
    let symbol: String

    var id: URL { url }

    // Each is a constant written here, which a typo would break at once in every test that opens this screen
    // swift-format-ignore: NeverForceUnwrap
    private static func page(_ address: String) -> URL { URL(string: address)! }

    static let all = [
        HelpLink(label: .helpManual, url: page("https://wiki.mudlet.org/w/Manual:Contents"), symbol: "book"),
        HelpLink(
            label: .helpLuaFunctions, url: page("https://wiki.mudlet.org/w/Manual:Lua_Functions"),
            symbol: "function"),
        HelpLink(label: .helpVideos, url: page("https://www.mudlet.org/media/"), symbol: "play.rectangle"),
        HelpLink(label: .helpDiscord, url: page("https://www.mudlet.org/chat"), symbol: "bubble.left.and.bubble.right"),
        HelpLink(label: .helpLiveChat, url: page("https://web.libera.chat/?channel=#mudlet"), symbol: "text.bubble"),
        HelpLink(label: .helpForum, url: page("https://forums.mudlet.org/"), symbol: "person.3"),
    ]

    static let appSource = page("https://github.com/Mudlet/ios")
    static let mudletSource = page("https://github.com/Mudlet/Mudlet")
    /// LGPL-3.0's requirement that the player can relink the app with another Qt: CONTRIBUTING.md's steps
    static let qtRelink = page("https://github.com/Mudlet/ios/blob/main/CONTRIBUTING.md#relinking-with-your-own-qt")

    /// The source this app was built from, its commit's tree, or the repository where no commit has just that. This
    /// repository's commits have 64 digits, and GitHub has no page of one cut short
    static func appSource(commit: String) -> URL {
        guard commit.count == 64, commit.allSatisfy(\.isHexDigit) else { return appSource }
        return URL(string: "https://github.com/Mudlet/ios/tree/\(commit)") ?? appSource
    }

    /// The exact Mudlet the engine was built from, its commit's tree, or the repository where the commit is not known
    static func mudletSource(commit: String) -> URL {
        commit.isEmpty ? mudletSource : URL(string: "https://github.com/Mudlet/Mudlet/tree/\(commit)") ?? mudletSource
    }

    // The LGPL notice's, here rather than from the licence list, so that no list it fails to read takes it away; the
    // list's Qt entry is held to them by AboutTests
    static let qtVersion = "6.12.0"
    static let qtSource = page("https://download.qt.io/archive/qt/6.12/6.12.0/single/")
}

extension LicenceGroup {
    var heading: LocalizedStringResource {
        switch self {
        case .app: .aboutGroupApp
        case .native: .aboutGroupNative
        case .qt: .aboutGroupQt
        }
    }
}

extension View {
    /// Opens Help and about over this view while `isPresented`: from the start screen's top bar and from the game menu,
    /// as on Android, so help is in reach from inside a game. Done, or Escape, puts it away. `showTour`, once the tour
    /// was asked for and this has closed, makes it due over the screen it is of, where this view is not that screen. `up` is told as this
    /// comes up and as it has gone.
    func aboutScreen(
        isPresented: Binding<Bool>, engine: AppEngine, showTour: (() -> Void)? = nil,
        up: @escaping (Bool) -> Void = { _ in }
    ) -> some View {
        modifier(AboutScreen(isPresented: isPresented, engine: engine, showTour: showTour, up: up))
    }
}

private struct AboutScreen: ViewModifier {
    @Binding var isPresented: Bool
    let engine: AppEngine
    let showTour: (() -> Void)?
    let up: (Bool) -> Void

    @State private var tourAsked = false

    func body(content: Content) -> some View {
        content.sheet(isPresented: $isPresented, onDismiss: tour) {
            NavigationStack {
                AboutView(engine: engine, tourAsked: askTour)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                isPresented = false
                            } label: {
                                Text(.aboutDone)
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                    }
            }
            .tellsWhetherUp(up)
        }
    }

    private func askTour() {
        // The game's screen may go for another game's as the sheet closes, and this with it: the tour waits for one that
        // nothing is over
        if showTour == nil { GameTourShown(defaults: .standard).takeAgain() } else { tourAsked = true }
    }

    /// Once the start screen's sheet is gone: a game beside the list does not have the tour wait for it, and VoiceOver
    /// would not say a notice that comes as the sheet closes
    private func tour() {
        guard tourAsked else { return }
        tourAsked = false
        showTour?()
    }
}

#Preview {
    NavigationStack {
        AboutView(engine: nil)
    }
}
