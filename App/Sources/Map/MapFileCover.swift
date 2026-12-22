import MudletCore
import SwiftUI

extension View {
    /// Holds the app while the engine loads or saves a map file, as desktop's progress dialog does: the engine does
    /// nothing else until it is done, so anything the player did would hold the main thread until then, and Cancel with
    /// it. run is the file's, nil while the engine has none.
    func mapFileCover(_ run: MapFileRun?) -> some View {
        modifier(MapFileCover(run: run))
    }
}

private struct MapFileCover: ViewModifier {
    let run: MapFileRun?
    @State private var shown = false

    func body(content: Content) -> some View {
        let up = shown && run != nil
        content
            .accessibilityHidden(up)
            // Nor do keys reach it
            .disabled(up)
            .overlay {
                if up, let run {
                    ZStack {
                        Color.black.opacity(0.4).ignoresSafeArea()
                        MapFileProgress(run: run)
                            // Its one control's, Cancel
                            .keyboardShortcut(.cancelAction)
                            .frame(maxWidth: 420)
                            .padding()
                    }
                    .accessibilityAddTraits(.isModal)
                }
            }
            // A small map is done before this would be read
            .task(id: run != nil) {
                shown = false
                guard run != nil else { return }
                try? await Task.sleep(for: .milliseconds(300))
                shown = !Task.isCancelled
            }
    }
}

private struct MapFileProgress: View {
    let run: MapFileRun
    @AccessibilityFocusState private var focused: Bool

    var body: some View {
        // Scrolled where the largest text sizes or a phone on its side leave no room for it
        ViewThatFits(in: .vertical) {
            bar
            ScrollView { bar }
        }
        .accessibilityFocused($focused)
        .onAppear { focused = true }
    }

    @ViewBuilder private var bar: some View {
        if let job = run.job {
            MapProgressBar(
                label: MapTransfers.label(job, progress: run.progress),
                progress: Text(.mapFileProgress), fraction: run.fraction,
                cancel: run.cancelable ? Text(.mapFileCancel) : nil
            ) {
                run.cancel()
            }
        }
    }
}
