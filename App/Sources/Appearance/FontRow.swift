import MudletCore
import SwiftUI

/// "Font", with the font of the game's text under it, as Android's `FontRow`. A tap opens the list to pick another
/// from. As on the desktop, one that is not monospaced can be picked, and says what it does to maps and tables.
struct FontRow: View {
    let row: SettingsRow

    @Environment(AppEngine.self) private var appEngine: AppEngine?
    @State private var picking = false

    var body: some View {
        let fonts = appEngine?.fonts
        let font = fonts?.current ?? .device
        Button {
            picking = true
        } label: {
            VStack(alignment: .leading, spacing: 4) {
                SettingsRowLayout {
                    SettingsRowLabel(row: row)
                    font.label.foregroundStyle(Color.primary)
                }
                if fonts?.lost == true { FontWarning(text: .fontLost) }
                if !font.monospaced { FontWarning(text: .fontNotMonospaced) }
            }
            .foregroundStyle(.primary)
        }
        .settingsHint(row)
        .sheet(isPresented: $picking, onDismiss: { fonts?.outcomeTold() }) {
            if let appEngine {
                FontList(fonts: appEngine.fonts, settings: appEngine.settings)
            }
        }
    }
}

/// The fonts of the game's text, each shown in itself: the device's, Mudlet's two and those the player added, which it
/// adds and removes. Picking one closes it.
struct FontList: View {
    let fonts: ConsoleFonts
    let settings: AppSettings

    @Environment(\.dismiss) private var dismiss
    @State private var importing = false

    var body: some View {
        let chosen = fonts.current.choice
        NavigationStack {
            Form {
                Section {
                    ForEach(fonts.choices()) { choice in
                        FontChoiceRow(
                            choice: choice, font: fonts.find(choice), chosen: choice == chosen, settings: settings,
                            choose: {
                                fonts.choose(choice)
                                dismiss()
                            }, remove: remover(of: choice))
                    }
                }
                Section {
                    Button {
                        importing = true
                    } label: {
                        Text(.fontAdd)
                    }
                    .disabled(fonts.outcome == .adding)
                    if let outcome = fonts.outcome {
                        said(outcome).accessibilityIdentifier("fontOutcome")
                    }
                }
            }
            .navigationTitle(Text(.settingsConsoleFont))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.fontClose)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        // The types file apps give fonts are many, and often none: the file itself is checked
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item]) { result in
            if case .success(let url) = result { fonts.add(url) }
        }
        .onChange(of: fonts.outcome) { _, outcome in
            if let outcome { AccessibilityNotification.Announcement(outcome.text).post() }
        }
    }

    /// Nil for a font that is not the player's own
    private func remover(of choice: ConsoleFontChoice) -> (() -> Void)? {
        guard case .added(let id) = choice else { return nil }
        return { fonts.remove(id) }
    }

    @ViewBuilder
    private func said(_ outcome: ConsoleFonts.Outcome) -> some View {
        if case .refused = outcome {
            FontWarning(text: outcome.text)
        } else {
            Text(verbatim: outcome.text)
        }
    }
}

/// A font in the list, in itself with a line as a game sends; font is nil for one that cannot be opened
private struct FontChoiceRow: View {
    let choice: ConsoleFontChoice
    let font: ConsoleFont?
    let chosen: Bool
    let settings: AppSettings
    let choose: () -> Void
    let remove: (() -> Void)?

    @ScaledMetric(relativeTo: .body) private var nameSize: CGFloat = 17
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 12) {
            Button(action: choose) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        (font?.label ?? Text(.fontBroken))
                            .font(font?.font(size: nameSize) ?? .body)
                        Spacer(minLength: 0)
                        if chosen {
                            Image(systemName: "checkmark")
                                .foregroundStyle(.tint)
                                .accessibilityHidden(true)
                        }
                    }
                    if let font {
                        if !font.monospaced { FontWarning(text: .fontNotMonospaced) }
                        // The same line for each, which says nothing of a font but by its look
                        Text(.settingsTextSizeSample)
                            .font(font.font(size: CGFloat(settings[AppSetting.textSize]) * scale))
                            .foregroundStyle(SettingsBinding.colour(settings[AppSetting.foregroundColour]))
                            .padding(8)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .background(SettingsBinding.colour(settings[AppSetting.backgroundColour]))
                            .accessibilityHidden(true)
                    }
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(ReachedByKeys())
            .buttonStyle(.plain)
            .disabled(font == nil)
            .accessibilityAddTraits(chosen ? .isSelected : [])
            if let remove {
                Button(role: .destructive, action: remove) {
                    Label {
                        Text(.fontRemove(font?.spokenName ?? String(localized: .fontBroken)))
                    } icon: {
                        Image(systemName: "trash")
                    }
                    .labelStyle(.iconOnly)
                    .frame(minWidth: 44, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(ReachedByKeys())
                .buttonStyle(.borderless)
            }
        }
    }
}

private struct FontWarning: View {
    private let text: String

    init(text: LocalizedStringResource) { self.text = String(localized: text) }

    init(text: String) { self.text = text }

    var body: some View {
        Label {
            Text(verbatim: text)
        } icon: {
            Image(systemName: "exclamationmark.triangle")
        }
        .font(.footnote)
    }
}

extension ConsoleFont {
    /// What the app calls the font: the name the font gives itself, which is not translated, where it has one
    var spokenName: String { Self.called(name, device: choice == .device) }

    fileprivate var label: Text { Text(verbatim: spokenName) }

    fileprivate static func called(_ name: String?, device: Bool = false) -> String {
        name ?? String(localized: device ? .fontDevice : .fontUnnamed)
    }
}

extension ConsoleFonts.Outcome {
    var text: String {
        switch self {
        case .adding: String(localized: .fontAdding)
        case .added(let name): String(localized: .fontAdded(ConsoleFont.called(name)))
        case .removed(let name): String(localized: .fontRemoved(ConsoleFont.called(name)))
        case .refused(.notAFont): String(localized: .fontNotAFont)
        case .refused(.damaged): String(localized: .fontDamaged)
        case .refused(.tooLarge): String(localized: .fontTooLarge(FontStore.maxBytes / (1024 * 1024)))
        case .refused(.notCopied): String(localized: .fontNotCopied)
        }
    }
}
