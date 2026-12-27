import MudletCore
import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// The profile's packages, as desktop's Package Manager shows them (Android's PackagesScreen): Installed, Explore and
/// Updates, a search over the view shown, install from a file or from a web address, and each package's details,
/// with Remove asked first. What the engine refuses shows with its reason, in English as Mudlet gives it. An
/// installed package whose interface is made for larger screens has a switch that shows it on a phone anyway.
struct PackagesView: View {
    /// The game whose packages these are, by its profile's name
    let game: String
    let manager: PackageManager
    let repository: PackageRepositoryBrowser<UIImage>
    /// Where a picked file is copied for the engine to read, each in a folder of its own
    let downloads: URL
    /// The profile's script windows, which say whose interface is made for larger screens; none, and no switch shows
    var windows: ScriptWindowsSession? = nil
    @State private var view: PackagesTab
    @State private var query = ""
    @State private var picking = false
    @State private var askingURL: Bool
    @State private var url = ""
    @State private var removing: PackageInfo?
    /// The details pages open, which a package's removal closes
    @State private var path: [PackageInfo] = []
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    enum PackagesTab: Hashable { case installed, explore, updates }

    /// tab is the view it opens on; askingURL has it ask for a web address at once, for the tests
    init(
        game: String, manager: PackageManager, repository: PackageRepositoryBrowser<UIImage>, downloads: URL,
        windows: ScriptWindowsSession? = nil, tab: PackagesTab = .installed, askingURL: Bool = false
    ) {
        self.game = game
        self.manager = manager
        self.repository = repository
        self.downloads = downloads
        self.windows = windows
        _view = State(initialValue: tab)
        _askingURL = State(initialValue: askingURL)
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    // A menu where the segments would truncate their words (the accessibility sizes, a long
                    // language's words), as a menu has the room. It shows only its value, which names the view shown:
                    // "View" beside it is cut. VoiceOver still reads "View" as its label
                    if typeSize.isAccessibilitySize {
                        viewPicker.pickerStyle(.menu).labelsHidden()
                    } else {
                        ViewThatFits(in: .horizontal) {
                            viewPicker.pickerStyle(.segmented).frame(maxWidth: .infinity)
                            viewPicker.pickerStyle(.menu).labelsHidden()
                        }
                        .listRowBackground(Color.clear)
                    }
                }
                switch view {
                case .installed: installed(manager.packages ?? [])
                case .updates: updates
                case .explore: explore
                }
            }
            .modifier(PackagesTitle(game: game))
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: Text(.packagesSearchPrompt))
            .refreshable {
                await manager.ask()
                await repository.refresh()
            }
            .onChange(of: view) { query = "" }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.packagesDone)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .primaryAction) {
                    // Shift: Command-R is the Game menu's Reconnect, so one key does not mean two things
                    Button {
                        refresh()
                    } label: {
                        Label {
                            Text(.packagesRefresh)
                        } icon: {
                            Image(systemName: "arrow.clockwise")
                        }
                    }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .disabled(repository.refreshing)
                }
                ToolbarItem(placement: .primaryAction) {
                    Menu {
                        Button {
                            picking = true
                        } label: {
                            Label {
                                Text(.packagesInstallFile)
                            } icon: {
                                Image(systemName: "doc")
                            }
                        }
                        Button {
                            url = ""
                            askingURL = true
                        } label: {
                            Label {
                                Text(.packagesInstallURL)
                            } icon: {
                                Image(systemName: "link")
                            }
                        }
                    } label: {
                        Label {
                            Text(.packagesInstall)
                        } icon: {
                            Image(systemName: "plus")
                        }
                    }
                }
            }
            // A menu's items are not in the view hierarchy until it opens: the shortcut is on a button that always is,
            // clear rather than .hidden(), which takes a button's keyboard shortcut away with it
            .background {
                Button {
                    picking = true
                } label: {
                    Text(.packagesInstallFile)
                }
                .keyboardShortcut("o", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .navigationDestination(for: PackageInfo.self) { package in
                PackageDetailView(package: package) { removing = package }
            }
        }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.item]) { result in
            if case .success(let file) = result { install(file) }
        }
        .staysForAGame(open: askingURL, typed: !url.isEmpty)
        .alert(Text(.packagesInstallURL), isPresented: $askingURL) {
            TextField(text: $url) {
                Text(.packagesURL)
            }
            .accessibilityLabel(Text(.packagesURL))
            .keyboardType(.URL)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            Button {
                if let address = PackageManager.webAddress(url) { manager.install(from: address) }
            } label: {
                Text(.packagesInstall)
            }
            .disabled(PackageManager.webAddress(url) == nil)
            Button(role: .cancel) {
            } label: {
                Text(.packagesCancel)
            }
        }
        .confirmationDialog(
            Text(.packagesRemoveTitle(removing.map { title($0) } ?? "")),
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            titleVisibility: .visible, presenting: removing
        ) { package in
            Button(role: .destructive) {
                if manager.uninstall(package.name) { path.removeAll { $0 == package } }
            } label: {
                Text(.packagesRemove)
            }
        }
        .safeAreaInset(edge: .bottom) {
            PackageNoticeBar(manager: manager)
        }
        .onAppear { manager.ask() }
        .task { await repository.open() }
    }

    private var viewPicker: some View {
        Picker(selection: $view) {
            Text(.packagesInstalled).tag(PackagesTab.installed)
            Text(.packagesExplore).tag(PackagesTab.explore)
            Text(updatesTitle).tag(PackagesTab.updates)
        } label: {
            Text(.packagesView)
        }
    }

    private func refresh() {
        manager.ask()
        Task { await repository.refresh() }
    }

    private var updatesTitle: LocalizedStringResource {
        let count = repository.updates(manager.packages).count
        return count > 0 ? .packagesUpdatesCount(count) : .packagesUpdates
    }

    private func title(_ package: PackageInfo) -> String { package.title.isEmpty ? package.name : package.title }

    private func found(_ texts: [String]) -> Bool {
        let text = query.trimmingCharacters(in: .whitespaces)
        return text.isEmpty
            || texts.contains { $0.range(of: text, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }

    @ViewBuilder
    private func installed(_ packages: [PackageInfo]) -> some View {
        Section {
            installingRows
            ForEach(packages.filter { found([$0.name, $0.title, $0.description, $0.author]) }, id: \.self) { package in
                NavigationLink(value: package) {
                    PackageRow(
                        title: title(package), name: package.name, version: package.version, author: package.author,
                        description: package.description, icon: nil)
                }
                .opensOnReturn()
                .swipeActions { removeButton(package) }
                .contextMenu { removeButton(package) }
                if let windows, windows.offersShowAnyway(package) {
                    LargerScreensRow(name: package.name, windows: windows)
                }
            }
        }
        if manager.packages?.isEmpty == true && manager.installing.isEmpty {
            // In the primary colour: the secondary one falls short of the contrast the accessibility audit asks
            Text(.packagesNone)
        }
    }

    private var installingRows: some View {
        ForEach(manager.installing, id: \.self) { file in
            HStack {
                ProgressView()
                Text(.packagesInstalling(URL(fileURLWithPath: file).lastPathComponent))
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func removeButton(_ package: PackageInfo) -> some View {
        Button(role: .destructive) {
            removing = package
        } label: {
            Label {
                Text(.packagesRemove)
            } icon: {
                Image(systemName: "trash")
            }
        }
    }

    @ViewBuilder
    private var explore: some View {
        switch repository.state {
        case .unread, .loading:
            ProgressView {
                Text(.packagesRepositoryLoading)
            }
        case .unavailable:
            Text(.packagesRepositoryUnavailable).foregroundStyle(.secondary)
        case .ready:
            ForEach(
                (repository.index ?? []).filter { found([$0.name, $0.title, $0.description, $0.author]) }, id: \.self
            ) { entry in
                repositoryRow(entry)
            }
        }
    }

    /// Desktop's Updates view: the installed packages the repository has a newer version of, each with its Update
    @ViewBuilder
    private var updates: some View {
        switch repository.state {
        case .unread, .loading:
            ProgressView {
                Text(.packagesRepositoryLoading)
            }
        case .unavailable:
            Text(.packagesRepositoryUnavailable).foregroundStyle(.secondary)
        case .ready:
            let mine = repository.updates(manager.packages)
            // An update removes the package before it installs the new version, which leaves this list until then
            installingRows
            ForEach(mine.filter { found([$0.name, $0.title, $0.description, $0.author]) }, id: \.self) { package in
                if let entry = repository.entry(package.name) { repositoryRow(entry) }
            }
            // Not before the engine has listed the packages, as a refusal leaves them unknown
            if manager.packages != nil && mine.isEmpty && manager.installing.isEmpty {
                Text(.packagesUpToDate).foregroundStyle(.secondary)
            }
        }
    }

    private func repositoryRow(_ entry: RepositoryPackage) -> some View {
        HStack(alignment: .top) {
            PackageRow(
                title: entry.title.isEmpty ? entry.name : entry.title, name: entry.name, version: entry.version,
                author: entry.author, description: entry.description, icon: repository.icons[entry.name])
            Spacer()
            repositoryButton(entry)
        }
        .task { await repository.iconShown(entry.name) }
    }

    @ViewBuilder
    private func repositoryButton(_ entry: RepositoryPackage) -> some View {
        if repository.busy(entry.name) {
            ProgressView().accessibilityLabel(Text(.packagesInstalling(entry.name)))
        } else {
            switch repository.standing(entry, installed: manager.packages) {
            case .available:
                Button {
                    Task { await repository.install(entry.name) }
                } label: {
                    Text(.packagesInstall)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel(Text(.packagesInstallNamed(entry.name)))
            case .update:
                Button {
                    Task { await repository.install(entry.name) }
                } label: {
                    Text(.packagesUpdate)
                }
                .buttonStyle(.borderedProminent)
                .accessibilityLabel(Text(.packagesUpdateNamed(entry.name)))
            case .installed:
                Text(.packagesInstalledState).font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    // The picker's file is the app's only while it is open, and the engine cannot read it where it is
    private func install(_ file: URL) {
        let scoped = file.startAccessingSecurityScopedResource()
        defer { if scoped { file.stopAccessingSecurityScopedResource() } }
        let copy: URL
        do {
            copy = try PackageRepository.copyIn(file, to: downloads)
        } catch {
            manager.tell(.refused(.install, EngineRefusal(error.localizedDescription)))
            return
        }
        manager.install(copy.path)
    }
}

/// A package's row: its icon, title, name, version and author, and the start of its description
struct PackageRow: View {
    let title: String
    let name: String
    let version: String
    let author: String
    let description: String
    let icon: UIImage?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            if let icon {
                Image(uiImage: icon).resizable().scaledToFit().frame(width: 40, height: 40).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title).font(.headline)
                // In the primary colour: the secondary one, at this size, falls short of the contrast the audit asks
                Text(verbatim: [name, version, author].filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.footnote)
                if !description.isEmpty {
                    // Whole at the accessibility sizes, where three lines hold a few words
                    Text(verbatim: description).font(.footnote).lineLimit(typeSize.isAccessibilitySize ? nil : 3)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Under an installed package whose interface is made for larger screens: the switch that shows it anyway, which
/// VoiceOver reads with the package's name, as each such package has one. On a large window that interface shows
/// whatever the switch says, and a line says so.
struct LargerScreensRow: View {
    let name: String
    let windows: ScriptWindowsSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(.packagesLargerScreens).font(.footnote)
            if windows.largeWindow {
                Text(.packagesLargeWindow).font(.footnote).foregroundStyle(.secondary)
            }
            Toggle(isOn: Binding(get: { windows.shownAnyway.contains(name) }, set: { windows.showAnyway(name, $0) })) {
                Text(.packagesShowAnyway)
            }
            .accessibilityLabel(Text(.packagesShowAnywayNamed(name)))
        }
    }
}

/// A package's details: its description whole, as Markdown, as desktop renders it, and Remove
struct PackageDetailView: View {
    let package: PackageInfo
    let remove: () -> Void

    var body: some View {
        List {
            Section {
                LabeledContent {
                    Text(verbatim: package.name)
                } label: {
                    Text(.packagesName)
                }
                if !package.version.isEmpty {
                    LabeledContent {
                        Text(verbatim: package.version)
                    } label: {
                        Text(.packagesVersion)
                    }
                }
                if !package.author.isEmpty {
                    LabeledContent {
                        Text(verbatim: package.author)
                    } label: {
                        Text(.packagesAuthor)
                    }
                }
            }
            if !package.description.isEmpty {
                Section {
                    Text(Self.markdown(package.description)).textSelection(.enabled)
                }
            }
            Section {
                Button(role: .destructive, action: remove) {
                    Text(.packagesRemove)
                }
            }
        }
        .navigationTitle(Text(verbatim: package.title.isEmpty ? package.name : package.title))
    }

    /// The package's Markdown, or its text as it is where it is not Markdown Foundation reads
    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

/// The package manager's notices, one at a time, read out by VoiceOver; each goes after a while, but stays until
/// dismissed while VoiceOver or Switch Control runs, whose players take longer to reach it
struct PackageNoticeBar: View {
    let manager: PackageManager
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.accessibilitySwitchControlEnabled) private var switchControl

    var body: some View {
        if let notice = manager.notices.first {
            HStack {
                Text(message(notice)).frame(maxWidth: .infinity, alignment: .leading)
                Button {
                    manager.shown(notice)
                } label: {
                    Image(systemName: "xmark").accessibilityLabel(Text(.packagesDismiss))
                }
            }
            .padding()
            .background(.regularMaterial, in: .rect(cornerRadius: 12))
            .padding(.horizontal)
            .task(id: notice) {
                AccessibilityNotification.Announcement(String(localized: message(notice))).post()
            }
            .task(id: voiceOver || switchControl ? nil : notice) {
                guard !voiceOver && !switchControl else { return }
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled else { return }
                manager.shown(notice)
            }
        }
    }

    private func message(_ notice: PackageNotice) -> LocalizedStringResource {
        switch notice {
        case .installed(let file, let result, let error):
            let name = URL(fileURLWithPath: file).lastPathComponent
            switch result {
            case .installed: return .packagesNoticeInstalled(name)
            case .installedWithErrors: return .packagesNoticeInstalledWithErrors(name, error)
            case .alreadyInstalled: return .packagesNoticeAlreadyInstalled(name)
            case .failed: return .packagesNoticeFailed(name, error)
            }
        case .refused(_, let refusal): return .packagesNoticeRefused(refusal.reason)
        case .indexFailed(let cached): return cached ? .packagesNoticeIndexCached : .packagesNoticeIndexFailed
        case .downloadFailed(let name): return .packagesNoticeDownloadFailed(name)
        case .notInRepository(let name): return .packagesNoticeNotInRepository(name)
        }
    }
}

/// "Packages" over the game's name, each on a line of its own and shrunk before it is cut, as the bar's own title and
/// subtitle are cut and cannot shrink: a long language's "Packages", or a long game's name. The bar's title stays
/// "Packages", which names the bar for VoiceOver's rotor and the UI tests
private struct PackagesTitle: ViewModifier {
    let game: String

    /// Compact in a phone's landscape bar, about 32 points high: room for one line
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content
            .navigationTitle(Text(.packagesBarTitle))
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Group {
                        // Each at a smaller size that fits whole before one shrunk to fit: the audit takes text drawn
                        // shrunk in the bar for cut, as a long language's "Packages" was
                        if verticalSizeClass == .compact {
                            ViewThatFits(in: .horizontal) {
                                Text(.packagesTitle(game)).font(.headline)
                                Text(.packagesTitle(game)).font(.footnote.weight(.semibold))
                                Text(.packagesTitle(game)).font(.footnote.weight(.semibold)).minimumScaleFactor(0.5)
                            }
                            .accessibilityAddTraits(.isHeader)
                        } else {
                            VStack(spacing: 0) {
                                ViewThatFits(in: .horizontal) {
                                    Text(.packagesBarTitle).font(.headline)
                                    Text(.packagesBarTitle).font(.footnote.weight(.semibold))
                                    Text(.packagesBarTitle).font(.footnote.weight(.semibold)).minimumScaleFactor(0.5)
                                }
                                .accessibilityAddTraits(.isHeader)
                                .layoutPriority(1)
                                Text(verbatim: game)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.5)
                    // At most the size a bar's title grows to, which the bar's height holds; a long press shows the
                    // game's name larger, the part a long one cuts
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityShowsLargeContentViewer {
                        Text(verbatim: game)
                    }
                }
            }
    }
}
