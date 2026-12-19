import MudletCore
import SwiftUI

/// Over the game's text while the map is put away: the download of the map the game offers that MapAutoDownloader
/// began by itself, while it runs with Cancel while Mudlet can stop it, then how it ended, until dismissed; a load goes
/// by itself 5 s after it shows, as the map's own bar has it. Dismissing it takes how the download ended from the map's
/// bar too, as on Android, so the map does not show it again when it comes. Android's MapAutoDownloadNotice.
struct MapAutoDownloadNotice: View {
    let auto: MapAutoDownloader
    let model: AppMapModel

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if let notice = auto.notice {
            let failed = notice.ending.map(MapTransfers.failed) ?? false
            // Side by side the buttons would leave the largest text sizes a word a line
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
            layout {
                Text(text(notice))
                    .foregroundStyle(failed ? Color.red : Color.primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    if notice.running && model.download.cancelable {
                        Button {
                            model.run { () throws(EngineRefusal) in try model.download.cancel() }
                        } label: {
                            Text(.mapDownloadCancel)
                                .frame(minWidth: 44, minHeight: 44)
                        }
                    }
                    Button(action: dismiss) {
                        Label {
                            Text(.mapDownloadDismiss)
                        } icon: {
                            Image(systemName: "xmark")
                        }
                        .labelStyle(.iconOnly)
                        .frame(minWidth: 44, minHeight: 44)
                    }
                }
            }
            .padding(.horizontal)
            .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
            .padding(8)
            .accessibilityElement(children: .contain)
            .task(id: notice) {
                guard case .loaded = notice.ending else { return }
                try? await Task.sleep(for: .seconds(5))
                if !Task.isCancelled { dismiss() }
            }
        }
    }

    private func text(_ notice: MapAutoDownloader.Notice) -> LocalizedStringResource {
        notice.ending.map(MapTransfers.text) ?? .mapAutoDownloadRunning(notice.host)
    }

    private func dismiss() {
        auto.dismiss()
        if let ended = model.download.ended { model.download.dismiss(ended) }
    }
}
