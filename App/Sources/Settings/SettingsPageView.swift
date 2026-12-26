import MudletCore
import SwiftUI

/// A settings page: its rows for `owner`, rendered from the catalogue, under a line that says whose values they are.
/// Each change applies at once. Opened from search, it shows the row `highlight` first, tinted, and VoiceOver goes to it.
struct SettingsPageView: View {
    let page: SettingsPage
    let owner: any SettingsOwner
    let highlight: String?

    @Environment(AppEngine.self) private var appEngine: AppEngine?
    @State private var refusal: EngineRefusal?
    @State private var refusals = 0
    @State private var actions = 0
    @AccessibilityFocusState private var focusedRow: String?

    // VoiceOver takes the pushed page's first element as the push ends; this goes to the row after it
    private static let focusDelay = Duration.milliseconds(600)

    init(page: SettingsPage, owner: any SettingsOwner, highlight: String? = nil) {
        self.page = page
        self.owner = owner
        self.highlight = highlight
    }

    var body: some View {
        ScrollViewReader { proxy in
            Form {
                Section {
                    scopeLine
                        .foregroundStyle(.secondary)
                    if let refusal = refusal {
                        // The engine's words, not the app's
                        Text(verbatim: refusal.reason)
                            .foregroundStyle(.red)
                    }
                }
                if let refusedCertificate {
                    refusedSection(refusedCertificate)
                }
                ForEach(rows) { row in
                    SettingsRowView(
                        row: row, owner: owner, refusals: refusals, found: row.id == highlight,
                        note: letsThrough.contains(row.id) ? .settingsCertificateLetsThrough : nil, focus: $focusedRow,
                        refused: refuse
                    )
                    .id(row.id)
                }
                if page == .logging, let game {
                    LogList(folder: game.logFolder)
                }
                if let reset = reset {
                    Section {
                        Button {
                            do throws(EngineRefusal) {
                                try owner.resetToMudlets(reset.colours)
                            } catch {
                                refuse(error)
                            }
                        } label: {
                            Text(reset.label)
                        }
                    }
                }
            }
            .task {
                guard let highlight = highlight else { return }
                proxy.scrollTo(highlight, anchor: .top)
                try? await Task.sleep(for: Self.focusDelay)
                if !Task.isCancelled {
                    focusedRow = highlight
                }
            }
        }
        .environment(\.settingsActions, $actions)
        .onAppear { owner.reread() }
        .navigationTitle(Text(SettingsText.title(page)))
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The open game whose settings these are
    private var game: GameSession? { owner.gameName.flatMap { appEngine?.game($0) } }

    private var refusedCertificate: RefusedCertificate? { page == .security ? game?.lastRefusedCertificate : nil }

    /// The switches that would let it through, marked as desktop highlights them
    private var letsThrough: Set<String> { Set(refusedCertificate?.switches.map(\.key) ?? []) }

    /// Over the switches, as desktop's "TLS/SSL secure connection" group has the certificate and its errors
    private func refusedSection(_ certificate: RefusedCertificate) -> some View {
        Section {
            Text(.settingsRefusedCertificateText)
            CertificateErrors(certificate: certificate)
            CertificateFacts(certificate: certificate)
            if certificate.others { Text(.certificateOnlyIgnoreAll) }
        } header: {
            Text(.settingsRefusedCertificateTitle).sectionHeading()
        }
    }

    private var rows: [SettingsRow] {
        page.rows(inGame: owner.gameName != nil).filter { row in
            if case .action(let action) = row.kind, !owner.offers(action) { return false }
            return row.isShown(with: owner)
        }
    }

    @ViewBuilder private var scopeLine: some View {
        if page.sharedByGames && owner.gameName != nil {
            Text(.settingsForEveryGame)
        } else if let name = owner.gameName {
            Text(.settingsForGame(name))
        } else if page.forGame {
            Text(.settingsForNewGames)
        } else {
            Text(.settingsForApp)
        }
    }

    private var reset: ColourReset? {
        switch page {
        case .colours: ColourReset(colours: AppSetting.colours, label: .settingsColoursReset)
        case .map: ColourReset(colours: AppSetting.mapColours, label: .settingsMapColoursReset)
        default: nil
        }
    }

    private func refuse(_ refusal: EngineRefusal) {
        self.refusal = refusal
        refusals += 1
        AccessibilityNotification.Announcement(refusal.reason).post()
    }
}

/// The button at the foot of a page of colours that puts them back to Mudlet's.
private struct ColourReset {
    let colours: [Setting<Int>]
    let label: LocalizedStringResource
}

#Preview {
    NavigationStack {
        SettingsPageView(page: .display, owner: AppSettings(store: MemorySettingsStore()))
    }
}
