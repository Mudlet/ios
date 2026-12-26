import MudletCore
import SwiftUI

/// The languages the app ships, as the bundle has them, which is also the list iOS's per-app language setting offers.
enum AppLanguageList {
    static var languages: [AppLanguageChoice] { AppLanguages.choices(Bundle.main.localizations) }

    /// The language the app is shown in.
    static var current: AppLanguageChoice? {
        Bundle.main.preferredLocalizations.first { $0 != "Base" }.map { AppLanguages.choice(of: $0, in: languages) }
    }
}

extension AppLanguageChoice {
    /// The name, marked as in its language, so VoiceOver reads it in that language's voice. Foundation's language
    /// identifier: Swift's accessibility attributes have no speech language, which only `NSAttributedString` carries.
    var inItself: AttributedString {
        var name = AttributedString(self.name)
        name.languageIdentifier = tag
        return name
    }
}

/// "Language", with the language the app is shown in, as Android's `LanguageRow`. iOS keeps each app's language
/// itself, in the Settings app (`docs/divergences.md`, "The app's language is chosen in iOS's Settings"), so a tap
/// shows the languages the app has and the way there, not a list to pick from.
struct AppLanguageRow: View {
    let row: SettingsRow

    @State private var showing = false

    var body: some View {
        Button {
            showing = true
        } label: {
            SettingsRowLayout {
                SettingsRowLabel(row: row)
                if let current = AppLanguageList.current {
                    Text(current.inItself).foregroundStyle(Color.primary)
                }
            }
            .foregroundStyle(.primary)
        }
        .settingsHint(row)
        .sheet(isPresented: $showing) {
            AppLanguageSheet()
        }
    }
}

struct AppLanguageSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        let languages = AppLanguageList.languages
        let current = AppLanguageList.current
        NavigationStack {
            Form {
                Section {
                    ForEach(languages) { language in
                        HStack {
                            Text(language.inItself)
                            Spacer()
                            if language == current {
                                Image(systemName: "checkmark")
                                    .foregroundStyle(.tint)
                                    .accessibilityHidden(true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityAddTraits(language == current ? .isSelected : [])
                    }
                } footer: {
                    // iOS lists the app's languages in Settings only once it has more than one
                    Text(languages.count > 1 ? LocalizedStringResource.appLanguageHowToChange : .appLanguageOnlyOne)
                        .sectionFooter()
                }
                if languages.count > 1, let settings = URL(string: UIApplication.openSettingsURLString) {
                    Section {
                        Button {
                            openURL(settings)
                        } label: {
                            Text(.appLanguageOpenSettings)
                        }
                    }
                }
            }
            .navigationTitle(Text(.settingsLanguage))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.appLanguageDone)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
    }
}
