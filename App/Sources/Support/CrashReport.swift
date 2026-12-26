import OSLog
import SwiftUI

extension View {
    /// Opens Report a problem over this window once its player answers the crash's offer with Report, as Android's
    /// `CrashReportOffer` opens its Report screen. Close, or Escape, puts it away.
    func crashReport(engine: AppEngine) -> some View {
        modifier(CrashReport(engine: engine))
    }
}

private struct CrashReport: ViewModifier {
    let engine: AppEngine
    @Environment(\.launchNotices) private var place
    @State private var appeared = false
    /// Off for a moment to ask for the sheet afresh
    @State private var asking = true

    private static let log = Logger(subsystem: "org.mudlet.mudlet", category: "CrashReport")

    func body(content: Content) -> some View {
        content.sheet(isPresented: shown, onDismiss: gone) {
            NavigationStack {
                ReportProblemView(engine: engine)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(action: close) {
                                Text(.close)
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                    }
            }
            .onAppear { appeared = true }
        }
        .putAwayForAGame { if appeared { close() } }
        // SwiftUI drops a sheet asked for while something else is up, and never says so: asked for afresh until it shows,
        // as the player asked for it and what else is up goes in the end
        .task(id: wanted) {
            while wanted {
                try? await Task.sleep(for: .seconds(5))
                guard !Task.isCancelled, wanted, !appeared else { return }
                Self.log.notice("Report a problem has not shown: asking for it again")
                asking = false
                try? await Task.sleep(for: .milliseconds(100))
                asking = true
            }
        }
    }

    /// The player asked for the report here, and has not closed it
    private var wanted: Bool {
        place.map { $0.notices.reportIn == $0.window } ?? false
    }

    private var shown: Binding<Bool> {
        Binding(
            get: { wanted && asking },
            // Not from a sheet dropped before it showed, which no one has closed
            set: { if !$0 && appeared { close() } })
    }

    private func gone() {
        appeared = false
        if !wanted { place?.notices.reportGone() }
    }

    private func close() {
        place?.notices.reportClosed()
    }
}
