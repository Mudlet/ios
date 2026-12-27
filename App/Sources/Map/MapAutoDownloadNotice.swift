import MudletCore
import SwiftUI

/// Over the game's text while the map is put away: the download of the map the game offers that MapAutoDownloader
/// began by itself, while it runs with Cancel while Mudlet can stop it, then how it ended, until dismissed, a load
/// going by itself 5 s after it shows, as the map's own bar has it. Android's MapAutoDownloadNotice. VoiceOver is
/// told as it begins and as it ends, once each, as the map's bar's MapTransferAnnouncements tells it while the map is
/// out: neither is there while the other is.
struct MapAutoDownloadNotice: View {
    let auto: MapAutoDownloader
    let model: AppMapModel

    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // On a view that stays as the notice comes and goes, so its changes are seen; not on the first look, so the
        // map put away mid-download does not tell its start again
        ZStack {
            if let notice = auto.notice { bar(notice) }
        }
        .onChange(of: auto.notice) { old, notice in
            guard let notice else { return }
            if notice.running, old?.running != true {
                AccessibilityNotification.Announcement(String(localized: .mapAutoDownloadRunning(notice.host))).post()
            } else if let ending = notice.ending, old?.ending != ending {
                AccessibilityNotification.Announcement(String(localized: MapTransfers.text(ending))).post()
            }
        }
    }

    private func bar(_ notice: MapAutoDownloader.Notice) -> some View {
        let failed = notice.ending.map(MapTransfers.failed) ?? false
        // Side by side the buttons would leave the largest text sizes a word a line
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout()) : AnyLayout(HStackLayout())
        let message = Text(notice.ending.map(MapTransfers.text) ?? .mapAutoDownloadRunning(notice.host))
            .foregroundStyle(failed ? Color.red : Color.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        return layout {
            // All its lines, scrolled where a short console has no room for them, and first to the width, else the
            // buttons beside it squeeze a long language's lines to a word a line
            ViewThatFits(in: .vertical) {
                message
                ScrollView { message }
            }
            .layoutPriority(1)
            HStack {
                if notice.running && model.download.cancelable {
                    Button {
                        model.run { () throws(EngineRefusal) in try model.download.cancel() }
                    } label: {
                        Text(.mapDownloadCancel)
                            .frame(minWidth: 44, minHeight: 44)
                            // Beside the message, which has the width first, the word would break, and with the text
                            // alone of its size the frame would stay at 44, less than most words for it; under the
                            // message, at the accessibility sizes, a long one may need to
                            .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: false)
                    }
                }
                Button(action: auto.dismiss) {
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
            guard notice.goesByItself else { return }
            try? await Task.sleep(for: .seconds(5))
            if !Task.isCancelled { auto.dismiss() }
        }
    }
}
