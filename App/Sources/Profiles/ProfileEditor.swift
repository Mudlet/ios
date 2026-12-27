import MudletCore
import SwiftUI

/// A profile's editor, as a sheet: a new game's name, its address, port and TLS, the character and password it logs in
/// with, Reconnect automatically, the proxy, and for a saved game, Open offline, its logs and Delete, with Close game
/// while it is open. A password, the game's or the proxy's, is never shown: a new one replaces the stored one, and its
/// Forget button removes it; while TLS is off, a line under the game's password says it is sent unencrypted. The proxy
/// is Mudlet's setting, read and changed only while the game is loaded, as desktop's profile preferences are.
struct ProfileEditor: View {
    let engine: AppEngine
    /// nil for a new game
    let original: Profile?
    /// Shows the game Open offline opened, by its name
    let onOpenGame: (String) -> Void

    @State private var profile: Profile
    @State private var portText: String
    @State private var password = ""
    @State private var forgetPassword = false
    /// The movement pad's diagonal directions for this game, kept by the app
    @State private var diagonals: Bool
    @State private var diagonalsHeld: Bool
    @State private var refusal: String?
    @State private var askingDelete = false
    @State private var askingDiscard = false
    @State private var askingCopy: CopyRequest?
    /// The new game this editor saved, though what came after failed
    @State private var savedAs: String?
    @State private var savingExport = false
    @State private var exportSaved: LocalizedStringResource?
    @Environment(ProfileTransfers.self) private var transfers
    @State private var proxyForm = ProxyForm()
    /// What Mudlet holds, so that saving changes the proxy only when the player did
    @State private var proxyHeld: Proxy?
    @State private var proxyPassword = ""
    @State private var forgetProxyPassword = false
    /// The open game whose close waits for the player to confirm it
    @State private var closing: String?
    @AccessibilityFocusState private var deleteFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.gameNavigation) private var navigation

    /// draft: what a new game starts with, as a link from another app fills it in
    init(
        engine: AppEngine, profile: Profile?, draft: Profile? = nil, listed: [ListedGame] = [],
        onOpenGame: @escaping (String) -> Void = { _ in }
    ) {
        self.engine = engine
        self.listed = listed
        original = profile
        self.onOpenGame = onOpenGame
        fromLink = profile == nil && draft != nil
        _start = State(initialValue: profile ?? draft ?? Profile())
        _startPort = State(initialValue: String((profile ?? draft ?? Profile()).port))
        _profile = State(initialValue: profile ?? draft ?? Profile())
        let kept = profile.map { PadSettings.diagonals($0.name) } ?? true
        _diagonals = State(initialValue: kept)
        _diagonalsHeld = State(initialValue: kept)
        _portText = State(initialValue: String((profile ?? draft ?? Profile()).port))
    }

    /// What the fields held as this opened, spaces and all, or as they were last saved, for what came after failed
    @State private var start: Profile
    @State private var startPort: String
    private let fromLink: Bool
    /// The games Mudlet lists, whose unused profile is deleted without a question
    private let listed: [ListedGame]

    private var nameProblem: String {
        original == nil ? Profile.newNameProblem(edited.name) : ""
    }

    /// Why Save is off: the engine's word on the name, in its English as on Android, or the app's on the address
    private var saveProblem: String? {
        if !nameProblem.isEmpty { return nameProblem }
        if profile.host.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: .editorHostNeeded) }
        if !(1...65535).contains(typedPort) { return String(localized: .editorPortRange) }
        return nil
    }

    /// The port as typed; 0 for anything else
    private var typedPort: Int { readPort(portText) ?? 0 }

    /// Why an edited proxy cannot be saved: Mudlet would refuse it
    private var proxyProblem: String? {
        guard proxyEdited else { return nil }
        if proxyForm.hostMissing { return String(localized: .editorProxyHostNeeded) }
        if proxyForm.portWrong { return String(localized: .editorProxyPortWrong) }
        return nil
    }

    private var canSave: Bool { saveProblem == nil && proxyProblem == nil }

    /// The problem shown under the address, once the player has typed something, not on an empty new game's form
    private var shownProblem: String? {
        original != nil || !profile.name.isEmpty || !profile.host.isEmpty ? saveProblem : nil
    }

    private var hasStoredPassword: Bool {
        guard let original else { return false }
        return !forgetPassword && engine.hasPassword(original.name)
    }

    private var hasStoredProxyPassword: Bool {
        guard let original else { return false }
        return !forgetProxyPassword && engine.hasPassword(original.name, .proxy)
    }

    private var proxyAvailable: Bool {
        original.map { engine.isLoaded($0.name) } ?? false
    }

    private var proxyShown: Bool { proxyAvailable && proxyHeld != nil }

    private var proxyEdited: Bool {
        proxyHeld.map { proxyForm.differs(from: $0) } ?? false
    }

    private var changedProxy: Proxy? {
        guard proxyEdited, let typed = proxyForm.proxy, typed != proxyHeld else { return nil }
        return typed
    }

    private var edited: Profile {
        var edited = profile
        edited.port = typedPort
        return edited.trimmed(named: original == nil)
    }

    private var unsaved: Bool {
        edited != original || !password.isEmpty || forgetPassword || !proxyPassword.isEmpty || forgetProxyPassword
            || proxyEdited || diagonals != diagonalsHeld
    }

    /// Whether the player changed anything here that is not saved
    private var typed: Bool {
        profile != start || portText != startPort || !password.isEmpty || forgetPassword
            || !proxyPassword.isEmpty || forgetProxyPassword || proxyEdited || diagonals != diagonalsHeld
    }

    /// Whether something is lost as this closes: what is typed, or an export under way or not taken yet
    private var held: Bool {
        guard let original else { return !untouched }
        return unsaved || askingCopy != nil || savingExport || transfers.exports[original.name] != nil
    }

    /// A new game's, with nothing filled in yet
    private var untouched: Bool {
        !fromLink && savedAs == nil && profile == Profile() && portText == String(Profile().port) && password.isEmpty
            && proxyPassword.isEmpty && diagonals == diagonalsHeld
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if original == nil {
                        LabeledContent {
                            TextField(text: $profile.name) { Text(.editorName) }
                                .accessibilityLabel(Text(.editorName))
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
                                // Saved under it already, so renamed it would be a second game
                                .disabled(savedAs != nil)
                        } label: {
                            Text(.editorName)
                        }
                    }
                    LabeledContent {
                        TextField(text: $profile.host, prompt: Text(.editorHostPrompt)) { Text(.editorHost) }
                            .accessibilityLabel(Text(.editorHost))
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                    } label: {
                        Text(.editorHost)
                    }
                    LabeledContent {
                        // As text, read as the port wherever it is needed: a number field writes its value back only
                        // as the edit commits, which a Return in it need not wait for
                        TextField(text: $portText) { Text(.editorPort) }
                            .accessibilityLabel(Text(.editorPort))
                            .keyboardType(.numberPad)
                    } label: {
                        Text(.editorPort)
                    }
                    Toggle(isOn: $profile.tls) { Text(.editorTls) }
                } footer: {
                    if let shownProblem {
                        Text(verbatim: shownProblem).sectionFooter()
                    } else if fromLink {
                        Text(.gameLinkCheck).sectionFooter()
                    }
                }
                Section {
                    LabeledContent {
                        TextField(text: $profile.login) { Text(.editorCharacter) }
                            .accessibilityLabel(Text(.editorCharacter))
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                    } label: {
                        Text(.editorCharacter)
                    }
                    LabeledContent {
                        // Not .password: iOS takes a form with a name and a password to be filled in for a new
                        // account's, and as the password is typed puts its offer of a strong one in the keyboard's
                        // place, which takes the letters after the first. It offers none for a code, nor a password
                        // saved in Passwords, the lesser loss: a password cut short is saved without a word
                        SecureField(text: $password) { Text(.editorPassword) }
                            .accessibilityLabel(Text(.editorPassword))
                            .textContentType(.oneTimeCode)
                    } label: {
                        Text(.editorPassword)
                    }
                    if hasStoredPassword {
                        Button(role: .destructive) {
                            forgetPassword = true
                        } label: {
                            Text(.editorForgetPassword)
                        }
                    }
                } header: {
                    Text(.editorLoginSection)
                        .sectionHeading()
                } footer: {
                    if hasStoredPassword || !profile.tls {
                        VStack(alignment: .leading, spacing: 4) {
                            if hasStoredPassword {
                                Text(.editorPasswordStored)
                            }
                            if !profile.tls {
                                Text(.editorPasswordUnencrypted)
                            }
                        }
                        .sectionFooter()
                    }
                }
                Section {
                    Toggle(isOn: $profile.autoReconnect) { Text(.editorAutoReconnect) }
                    Toggle(isOn: $diagonals) { Text(.editorDiagonals) }
                }
                proxySection
                // Not for the self-test's profile, whose screen is the self-test's, from the list
                if let original, !isSelfTest(original.name) {
                    Section {
                        Button {
                            openOffline(original.name)
                        } label: {
                            Text(.editorOpenOffline)
                        }
                        .disabled(unsaved && !canSave)
                        .accessibilityHint(Text(verbatim: unsaved ? saveProblem ?? proxyProblem ?? "" : ""))
                    } footer: {
                        Text(.editorOpenOfflineFooter).sectionFooter()
                    }
                    LogList(folder: LogFiles.folder(profiles: ReportCollector.profilesFolder, profile: original.name))
                }
                if let original {
                    let open = engine.game(original.name)
                    ProfileCopySection(name: original.name, asking: $askingCopy)
                    ProfileExportSection(name: original.name, saving: $savingExport, saved: exportSaved) {
                        exportSaved = nil
                        transfers.export(original.name)
                    }
                    Section {
                        if let open {
                            Button {
                                // openGames may not list it yet, or any more: with no entry, ask, rather than end a
                                // connection unasked
                                let entry = engine.openGames.game(open.name)
                                if entry.map(engine.connectionState(of:))?.live ?? true {
                                    closing = open.name
                                } else {
                                    close(open.name)
                                }
                            } label: {
                                Text(.profileCloseGame)
                            }
                        }
                        Button(role: .destructive) {
                            if engine.deleteIfUnused(original.name, listed: listed) {
                                dismiss()
                            } else {
                                askingDelete = true
                            }
                        } label: {
                            Text(.profileDelete)
                        }
                        .disabled(open != nil)
                        .accessibilityFocused($deleteFocused)
                    } footer: {
                        if open != nil {
                            Text(.profileDeleteWhileOpen).sectionFooter()
                        }
                    }
                }
            }
            .barTitle(original.map { Text(verbatim: $0.name) } ?? Text(.editorNewTitle))
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.cancel)
                    }
                    .keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        save()
                    } label: {
                        Text(.save)
                    }
                    .disabled(!canSave)
                    .accessibilityHint(Text(verbatim: saveProblem ?? proxyProblem ?? ""))
                    .keyboardShortcut("s", modifiers: .command)
                }
            }
            // Return in a field saves, as Save would, or says why it cannot: the footer is read only when swiped to,
            // and said as the player types it would cut into each letter's echo. Said over what VoiceOver reads as
            // the keyboard goes
            .onSubmit {
                if let problem = saveProblem ?? proxyProblem {
                    var spoken = AttributedString(problem)
                    spoken.accessibilitySpeechAnnouncementPriority = .high
                    AccessibilityNotification.Announcement(spoken).post()
                } else {
                    save()
                }
            }
            .refusalAlert($refusal)
            .transferPresentations(
                name: profile.name, passwordStored: hasStoredPassword, asking: $askingCopy, saving: $savingExport,
                saved: $exportSaved
            )
            .onChange(of: proxyAvailable, initial: true) {
                if proxyAvailable && proxyHeld == nil {
                    readProxy()
                } else if !proxyAvailable {
                    // Mudlet can no longer take an edit, which would otherwise hold back saving the rest
                    proxyHeld = nil
                    proxyForm = ProxyForm()
                }
            }
            .confirmationDialog(
                Text(.profileDeleteQuestion(profile.name)), isPresented: $askingDelete, titleVisibility: .visible
            ) {
                Button(role: .destructive) {
                    delete()
                } label: {
                    Text(.profileDelete)
                }
            } message: {
                Text(.profileDeleteMessage)
            }
            .closeGameQuestion($closing, close: close)
            .staysForAGame(typed: held)
            // A swipe down can be meant for the list, where Cancel is asked for by name
            .refusesSwipe(while: typed) { askingDiscard = true }
            // An alert, as nothing was tapped for an iPad's popover to point at
            .alert(Text(.editorDiscardTitle), isPresented: $askingDiscard) {
                Button(role: .destructive) {
                    dismiss()
                } label: {
                    Text(.editorDiscard)
                }
                Button(role: .cancel) {
                } label: {
                    Text(.editorKeepEditing)
                }
            }
        }
    }

    /// Closes the open game, as the game switcher does, then gives VoiceOver's focus to Delete, first in the section
    /// once the button has gone, and says the game closed over what it reads
    private func close(_ name: String) {
        do {
            try engine.close(name)
        } catch {
            refusal = String(describing: error)
            return
        }
        deleteFocused = true
        announceGameClosed(name)
    }

    @ViewBuilder private var proxySection: some View {
        Section {
            if proxyShown {
                Toggle(isOn: $proxyForm.use) { Text(.editorProxyUse) }
                LabeledContent {
                    TextField(text: $proxyForm.host) { Text(.editorProxyHost) }
                        .accessibilityLabel(Text(.editorProxyHost))
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } label: {
                    Text(.editorProxyHost)
                }
                LabeledContent {
                    TextField(text: $proxyForm.port) { Text(.editorProxyPort) }
                        .accessibilityLabel(Text(.editorProxyPort))
                        .keyboardType(.numberPad)
                } label: {
                    Text(.editorProxyPort)
                }
                LabeledContent {
                    TextField(text: $proxyForm.user) { Text(.editorProxyUser) }
                        .accessibilityLabel(Text(.editorProxyUser))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } label: {
                    Text(.editorProxyUser)
                }
            } else {
                Text(.editorProxyWhileOpen)
            }
            // Kept by the app and given as the game opens, so it can be set while the game is closed
            LabeledContent {
                // A code for the same reason as the game's password
                SecureField(text: $proxyPassword) { Text(.editorProxyPassword) }
                    .accessibilityLabel(Text(.editorProxyPassword))
                    .textContentType(.oneTimeCode)
            } label: {
                Text(.editorProxyPassword)
            }
            if hasStoredProxyPassword {
                Button(role: .destructive) {
                    forgetProxyPassword = true
                } label: {
                    Text(.editorForgetProxyPassword)
                }
            }
        } header: {
            Text(.editorProxySection)
                .sectionHeading()
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                if proxyEdited && proxyForm.hostMissing {
                    Text(.editorProxyHostNeeded)
                }
                if proxyEdited && proxyForm.portWrong {
                    Text(.editorProxyPortWrong)
                }
                if hasStoredProxyPassword {
                    Text(.editorProxyPasswordStored)
                }
                Text(.editorProxyNextConnection)
            }
            .sectionFooter()
        }
    }

    private func readProxy() {
        guard let original else { return }
        do {
            if let held = try engine.proxy(for: original.name) {
                proxyHeld = held
                proxyForm = ProxyForm(held)
            }
        } catch {
            refusal = String(describing: error)
        }
    }

    /// Saves the profile, its passwords and, for a saved game, its proxy
    private func persist() throws {
        do {
            try engine.save(edited, password: password, forgetPassword: forgetPassword && password.isEmpty)
        } catch let error as PasswordNotKept {
            // The profile is saved by then
            start = profile
            startPort = portText
            throw error
        }
        start = profile
        startPort = portText
        password = ""
        forgetPassword = false
        if diagonals != diagonalsHeld {
            PadSettings.setDiagonals(diagonals, game: edited.name)
            diagonalsHeld = diagonals
        }
        let proxyPasswordChange = proxyPassword.isEmpty ? (forgetProxyPassword ? "" : nil) : proxyPassword
        let changed = changedProxy
        try engine.setProxy(changed, for: original?.name ?? edited.name, password: proxyPasswordChange)
        if let changed {
            proxyHeld = changed
        }
        proxyPassword = ""
        forgetProxyPassword = false
    }

    private func save() {
        let saved = edited
        // A new game never takes the place of a profile or a folder of its name, which the engine would save over;
        // the one an earlier Save of it made before failing is its own
        if original == nil {
            do {
                if ProfileArchive.taken([savedAs].compactMap { $0 }, saved.name) == nil,
                    let taken = try transfers.taken(saved.name)
                {
                    refusal = String(localized: .profileNameTaken(taken))
                    return
                }
                // A new game's passwords are only those typed here, never one an earlier profile of its name left
                // behind
                guard try transfers.forgetLeftPasswords(saved.name) else {
                    refusal = String(localized: .profileNewPasswordNotCleared(saved.name))
                    return
                }
            } catch {
                refusal = ProfileTransfers.why(error)
                return
            }
        }
        do {
            try persist()
            dismiss()
        } catch {
            // The engine may have saved the profile before its password failed: Save again is then a retry of it
            if original == nil, ProfileArchive.taken(engine.profiles.map(\.name), saved.name) != nil {
                savedAs = saved.name
            }
            refuse(error)
        }
    }

    private func refuse(_ error: any Error) {
        refusal = error is GameNotLoaded ? String(localized: .editorProxyGameClosed) : String(describing: error)
    }

    /// What is typed is saved first, as desktop's dialog keeps each change, or leaving would lose it
    private func isSelfTest(_ name: String) -> Bool {
        #if DEBUG
            engine.isSelfTest(name)
        #else
            false
        #endif
    }

    private func openOffline(_ name: String) {
        do {
            if unsaved {
                try persist()
            }
            // Not one a connect loads, which shows it once loaded
            let loading = engine.awaitsLoad(name)
            try engine.openOffline(name, from: navigation.window)
            if !loading {
                onOpenGame(name)
            }
            dismiss()
        } catch {
            refuse(error)
        }
    }

    private func delete() {
        guard let original else { return }
        do {
            try engine.delete(original.name)
            dismiss()
        } catch {
            refusal = String(describing: error)
        }
    }
}

extension Profile {
    /// Without the spaces around what was typed, as Android saves it: the engine sends the character's name as it is,
    /// and a game knows none with a space after it. The name too for a new one; a saved one's is its folder's.
    func trimmed(named: Bool) -> Profile {
        var trimmed = self
        trimmed.host = host.trimmingCharacters(in: .whitespaces)
        trimmed.login = login.trimmingCharacters(in: .whitespaces)
        if named { trimmed.name = name.trimmingCharacters(in: .whitespaces) }
        return trimmed
    }
}

extension View {
    /// An alert with what the engine said when it refused, in its English, as Android shows it.
    func refusalAlert(_ refusal: Binding<String?>) -> some View {
        alert(
            Text(.refusalTitle),
            isPresented: Binding(get: { refusal.wrappedValue != nil }, set: { if !$0 { refusal.wrappedValue = nil } })
        ) {
            Button {
                refusal.wrappedValue = nil
            } label: {
                Text(.ok)
            }
        } message: {
            Text(verbatim: refusal.wrappedValue ?? "")
        }
    }
}
