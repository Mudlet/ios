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
    @Environment(\.launchNoticesWindow) private var window

    func body(content: Content) -> some View {
        content.sheet(isPresented: shown) {
            NavigationStack {
                ReportProblemView(engine: engine)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button {
                                LaunchNotices.shared.reportClosed()
                            } label: {
                                Text(.close)
                            }
                            .keyboardShortcut(.cancelAction)
                        }
                    }
            }
        }
    }

    private var shown: Binding<Bool> {
        Binding(
            get: { window != nil && LaunchNotices.shared.reportIn == window },
            set: { if !$0 { LaunchNotices.shared.reportClosed() } })
    }
}
