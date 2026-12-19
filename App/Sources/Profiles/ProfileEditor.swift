import MudletCore
import SwiftUI

/// A profile's editor, as a sheet: a new game's name, its address, port and TLS, the character and password it logs
/// in with, Reconnect automatically, and for a saved game, Delete. The password is never shown: a new one replaces
/// the stored one, and Forget password removes it.
struct ProfileEditor: View {
    let engine: AppEngine
    /// nil for a new game
    let original: Profile?

    @State private var profile: Profile
    @State private var portText: String
    @State private var password = ""
    @State private var forgetPassword = false
    @State private var refusal: String?
    @State private var askingDelete = false
    @Environment(\.dismiss) private var dismiss

    init(engine: AppEngine, profile: Profile?) {
        self.engine = engine
        original = profile
        _profile = State(initialValue: profile ?? Profile())
        _portText = State(initialValue: String((profile ?? Profile()).port))
    }

    private var nameProblem: String {
        original == nil ? Profile.newNameProblem(profile.name) : ""
    }

    /// Why Save is off: the engine's word on the name, in its English as on Android, or the app's on the address
    private var saveProblem: String? {
        if !nameProblem.isEmpty { return nameProblem }
        if profile.host.trimmingCharacters(in: .whitespaces).isEmpty { return String(localized: .editorHostNeeded) }
        if !(1...65535).contains(typedPort) { return String(localized: .editorPortRange) }
        return nil
    }

    /// The port as typed, in any script's decimal digits, as the region's keyboard gives them; 0 for anything else.
    /// Read digit by digit: a number parse takes the number at the start of "4000x" or "23.9" and drops the rest
    private var typedPort: Int {
        let scalars = portText.trimmingCharacters(in: .whitespaces).unicodeScalars
        guard (1...5).contains(scalars.count) else { return 0 }
        var port = 0
        for scalar in scalars {
            guard scalar.properties.numericType == .decimal, let digit = scalar.properties.numericValue else {
                return 0
            }
            port = port * 10 + Int(digit)
        }
        return port
    }

    private var canSave: Bool { saveProblem == nil }

    /// The problem shown under the address, once the player has typed something, not on an empty new game's form
    private var shownProblem: String? {
        original != nil || !profile.name.isEmpty || !profile.host.isEmpty ? saveProblem : nil
    }

    private var hasStoredPassword: Bool {
        guard let original else { return false }
        return !forgetPassword && engine.hasPassword(original.name)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if original == nil {
                        LabeledContent {
                            TextField(text: $profile.name) { Text(.editorName) }
                                .textInputAutocapitalization(.words)
                                .autocorrectionDisabled()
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
                            .keyboardType(.numberPad)
                    } label: {
                        Text(.editorPort)
                    }
                    Toggle(isOn: $profile.tls) { Text(.editorTls) }
                } footer: {
                    if let shownProblem {
                        // A footer's grey falls short of the audit's contrast, and this is why Save is off
                        Text(verbatim: shownProblem)
                            .foregroundStyle(.primary)
                    }
                }
                Section {
                    LabeledContent {
                        TextField(text: $profile.login) { Text(.editorCharacter) }
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textContentType(.username)
                    } label: {
                        Text(.editorCharacter)
                    }
                    LabeledContent {
                        SecureField(text: $password) { Text(.editorPassword) }
                            .textContentType(.password)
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
                    if hasStoredPassword {
                        Text(.editorPasswordStored)
                    }
                }
                Section {
                    Toggle(isOn: $profile.autoReconnect) { Text(.editorAutoReconnect) }
                }
                if let original {
                    Section {
                        Button(role: .destructive) {
                            askingDelete = true
                        } label: {
                            Text(.profileDelete)
                        }
                        .disabled(engine.game(original.name) != nil)
                    } footer: {
                        if engine.game(original.name) != nil {
                            Text(.profileDeleteWhileOpen)
                        }
                    }
                }
            }
            .navigationTitle(original.map { Text(verbatim: $0.name) } ?? Text(.editorNewTitle))
            .navigationBarTitleDisplayMode(.inline)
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
                    .accessibilityHint(Text(verbatim: saveProblem ?? ""))
                    .keyboardShortcut("s", modifiers: .command)
                }
            }
            // Return in a field saves, as Save would, or says why it cannot: the footer is read only when swiped to,
            // and said as the player types it would cut into each letter's echo. Said over what VoiceOver reads as
            // the keyboard goes
            .onSubmit {
                if let saveProblem {
                    var spoken = AttributedString(saveProblem)
                    spoken.accessibilitySpeechAnnouncementPriority = .high
                    AccessibilityNotification.Announcement(spoken).post()
                } else {
                    save()
                }
            }
            .refusalAlert($refusal)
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
        }
    }

    private func save() {
        var saved = profile
        saved.port = typedPort
        saved.host = saved.host.trimmingCharacters(in: .whitespaces)
        do {
            try engine.save(saved, password: password, forgetPassword: forgetPassword && password.isEmpty)
            dismiss()
        } catch {
            refusal = String(describing: error)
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
