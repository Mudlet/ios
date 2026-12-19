import SwiftUI
import UniformTypeIdentifiers

extension View {
    /// Takes a profile's .zip dragged from another app, the Files app say, as opening the file with Mudlet does
    /// (`ProfileTransfers.dropped`): what it holds is shown, and it is imported only once the player confirms. Outlined
    /// while a drag that may hold one is over it. Android's ProfileFileDrop.
    func profileFileDrop(_ transfers: ProfileTransfers) -> some View {
        modifier(ProfileFileDropModifier(transfers: transfers))
    }
}

private struct ProfileFileDropModifier: ViewModifier {
    let transfers: ProfileTransfers
    @State private var over = false

    func body(content: Content) -> some View {
        content
            .dropDestination(for: DroppedProfileFile.self) { files, _ in
                transfers.dropped(files.map(\.url))
            } isTargeted: {
                over = $0
            }
            .overlay {
                if over {
                    Rectangle().strokeBorder(Color.accentColor, lineWidth: 2).allowsHitTesting(false)
                }
            }
    }
}

/// A dropped .zip, copied as it arrives: the drop removes its own file once this has read it
private struct DroppedProfileFile: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .zip) { received in
            DroppedProfileFile(url: try AppFiles.copyDropped(received.file))
        }
    }
}
