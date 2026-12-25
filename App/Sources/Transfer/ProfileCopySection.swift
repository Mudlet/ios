import MudletCore
import SwiftUI

/// The profile editor's Copy: a new profile made from this one, as desktop's connection dialog makes one with Copy
/// and "Copy settings only" (Android's `ProfileCopy.kt`). Desktop names the copy and lets the player rename it; a
/// profile's name cannot change here, so a sheet asks for it first, offering desktop's. An open game is still writing
/// its profile, which is whole only once it has closed and saved. The stored password goes to the copy only if the
/// player turns that on. The sheet and the announcements are the editor's (`transferPresentations`), as a Form makes
/// and drops its rows as they scroll.
struct ProfileCopySection: View {
    let name: String
    @Binding var asking: CopyRequest?

    @Environment(ProfileTransfers.self) private var transfers

    var body: some View {
        let open = transfers.engine.game(name) != nil
        Section {
            Button {
                asking = CopyRequest(kind: .whole)
            } label: {
                Text(.profileCopy).probeFrozen()
            }
            .disabled(open || transfers.copyBusy)
            Button {
                asking = CopyRequest(kind: .settingsOnly)
            } label: {
                Text(.profileCopySettings).probeFrozen()
            }
            .disabled(open || transfers.copyBusy)
            if let status = copyStatus(transfers.copies[name]) {
                Text(status)
            }
        } header: {
            Text(.profileCopyTitle)
                .sectionHeading()
        } footer: {
            Text(open ? LocalizedStringResource.profileTransferWhileOpen : .profileCopyText).sectionFooter().probeFrozen()
        }
    }
}

/// What the editor says of a copy of the profile
func copyStatus(_ state: CopyState?) -> LocalizedStringResource? {
    switch state {
    case nil: nil
    case .running: .profileCopying
    case .done(let copy, let unreadable, let trouble):
        switch (unreadable, trouble) {
        case (false, nil): .profileCopied(copy)
        case (true, nil): .profileCopiedSettingsUnreadable(copy)
        case (false, .some(.notCopied)): .profileCopiedPasswordNotCopied(copy)
        case (true, .some(.notCopied)): .profileCopiedSettingsUnreadablePasswordNotCopied(copy)
        }
    case .failed(let why): .profileCopyFailed(why)
    }
}

struct CopyRequest: Identifiable {
    let id = UUID()
    let kind: ProfileFiles.CopyKind
}

struct CopySheet: View {
    let source: String
    let kind: ProfileFiles.CopyKind
    let passwordStored: Bool
    let onCopy: (String, Bool) -> Void
    let onCancel: () -> Void

    @Environment(ProfileTransfers.self) private var transfers
    @State private var withPassword = false

    var body: some View {
        // Unreadable, the profiles folder fails the copy, which says so; meanwhile the names the engine lists are taken
        let taken = (try? transfers.takenNames()) ?? transfers.engine.profiles.map(\.name)
        ProfileNameSheet(
            title: kind == .whole ? Text(.profileCopyWholeTitle(source)) : Text(.profileCopySettingsTitle(source)),
            explanation: kind == .whole ? Text(.profileCopyWholeText) : Text(.profileCopySettingsText),
            confirm: Text(.profileCopy),
            initialName: ProfileArchive.freeName(taken, source),
            taken: taken,
            onConfirm: { onCopy($0, passwordStored && withPassword) },
            onCancel: onCancel
        ) {
            if passwordStored {
                Toggle(isOn: $withPassword) { Text(.profileCopyPassword) }
            }
        }
    }
}

extension View {
    /// Has VoiceOver say status as it changes, as Android's polite live region does
    func announcing(_ status: LocalizedStringResource?) -> some View {
        onChange(of: status.map { String(localized: $0) }) { _, said in
            if let said {
                AccessibilityNotification.Announcement(said).post()
            }
        }
    }
}
