import MudletCore
import SwiftUI

/// The profile editor's Export: the profile as a `.zip` desktop Mudlet can open (Android's `ProfileExport.kt`), then
/// shared through the share sheet or saved where the player picks in Files, so the app needs no access to the
/// player's folders. An open game is still writing its profile, which is whole only once it has closed and saved.
/// Saving to Files and the announcements are the editor's (`transferPresentations`), as a Form makes and drops its
/// rows as they scroll.
struct ProfileExportSection: View {
    let name: String
    @Binding var saving: Bool
    /// How saving to Files ended, nil until it has
    let saved: LocalizedStringResource?
    let onExport: () -> Void

    @Environment(ProfileTransfers.self) private var transfers

    var body: some View {
        let open = transfers.engine.game(name) != nil
        let state = transfers.exports[name]
        Section {
            Button(action: onExport) {
                Text(.profileExport).probeFrozen()
            }
            .disabled(open || transfers.exportBusy)
            if case .done(let archive) = state, saved == nil {
                ShareLink(item: archive) {
                    Label {
                        Text(.profileExportShare)
                    } icon: {
                        Image(systemName: "square.and.arrow.up")
                    }
                }
                Button {
                    saving = true
                } label: {
                    Label {
                        Text(.profileExportSave)
                    } icon: {
                        Image(systemName: "folder")
                    }
                }
            }
            if let message = saved ?? exportStatus(state) {
                Text(message)
            }
        } header: {
            Text(.profileExportTitle)
                .sectionHeading()
        } footer: {
            Text(open ? LocalizedStringResource.profileTransferWhileOpen : .profileExportText).sectionFooter().probeFrozen()
        }
    }
}

/// What the editor says of an export of the profile
func exportStatus(_ state: ExportState?) -> LocalizedStringResource? {
    switch state {
    case nil: nil
    case .running: .profileExporting
    case .done: .profileExported
    case .failed(let why): .profileExportFailed(why)
    }
}

extension View {
    /// The profile editor's sheets and announcements for Copy and Export, on the editor rather than its Form's
    /// lazy rows: the copy's naming sheet, saving the export in Files, and VoiceOver told how each goes. Leaving
    /// the editor forgets a copy or an export that has ended.
    func transferPresentations(
        name: String, passwordStored: Bool, asking: Binding<CopyRequest?>, saving: Binding<Bool>,
        saved: Binding<LocalizedStringResource?>
    ) -> some View {
        modifier(
            TransferPresentations(
                name: name, passwordStored: passwordStored, asking: asking, saving: saving, saved: saved))
    }
}

private struct TransferPresentations: ViewModifier {
    let name: String
    let passwordStored: Bool
    @Binding var asking: CopyRequest?
    @Binding var saving: Bool
    @Binding var saved: LocalizedStringResource?

    @Environment(ProfileTransfers.self) private var transfers

    func body(content: Content) -> some View {
        let export = transfers.exports[name]
        content
            .sheet(item: $asking) { request in
                CopySheet(source: name, kind: request.kind, passwordStored: passwordStored) { copy, withPassword in
                    asking = nil
                    transfers.copy(name, as: copy, kind: request.kind, withPassword: withPassword)
                } onCancel: {
                    asking = nil
                }
            }
            .fileMover(isPresented: $saving, file: archive(export)) { result in
                switch result {
                case .success: saved = .profileExportSaved
                case .failure(let error): saved = .profileExportFailed(error.localizedDescription)
                }
            }
            .announcing(copyStatus(transfers.copies[name]))
            .announcing(saved ?? exportStatus(export))
            .onDisappear {
                transfers.forgetEndedCopy(name)
                transfers.forgetEndedExport(name)
            }
    }

    private func archive(_ state: ExportState?) -> URL? {
        if case .done(let archive) = state { archive } else { nil }
    }
}
