import MudletCore
import SwiftUI

enum CameraAccess {
    case allowed
    /// The player said no, which only the Settings app takes back
    case denied
    case unavailable
}

/// The device's camera, as the scanner uses it.
@MainActor
protocol CodeCamera: AnyObject {
    /// Each QR code in sight, again and again while it stays there
    var onCode: ((String) -> Void)? { get set }
    /// Whether the camera still runs: another app, or another window beside this one, may take it
    var onRunning: ((Bool) -> Void)? { get set }
    /// What the camera sees; nil until it has started
    var preview: UIView? { get }
    /// Asks the player the first time
    func access() async -> CameraAccess
    /// Whether it could
    func start() async -> Bool
    func stop()
}

/// Looks for the pairing link in the QR codes the camera sees. No code is logged: a pairing link holds the secret.
@MainActor
@Observable
final class PairingScanner {
    enum State { case waiting, scanning, denied, unavailable }

    private(set) var state = State.waiting
    /// Whether a code of something else's was seen
    private(set) var sawOther = false

    let camera: any CodeCamera
    // It may be taken while it still starts
    @ObservationIgnored private var taken = false
    @ObservationIgnored private var done = false

    init(camera: any CodeCamera) { self.camera = camera }

    /// Until `stop()`. found is given the text of the first pairing link seen, once.
    func start(found: @escaping (String) -> Void) async {
        camera.onCode = { [weak self] in self?.saw($0, found: found) }
        camera.onRunning = { [weak self] running in
            guard let self else { return }
            taken = !running
            if state != .waiting { state = running ? .scanning : .unavailable }
        }
        let access = await camera.access()
        // Closed while iOS asked: a camera started now would run with no screen to show it
        guard !done else { return }
        switch access {
        case .denied: state = .denied
        case .unavailable: state = .unavailable
        case .allowed:
            let started = await camera.start()
            guard !done else { return }
            state = started && !taken ? .scanning : .unavailable
        }
    }

    func stop() {
        done = true
        camera.stop()
    }

    private func saw(_ text: String, found: (String) -> Void) {
        guard !done else { return }
        guard RemotePairing.parse(text) != nil else { return sawOther = true }
        done = true
        found(text)
    }
}

/// The camera, looking for the code of desktop Mudlet's "Play from your phone".
struct PairingScannerView: View {
    let found: (String) -> Void

    @State private var scanner: PairingScanner
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    init(camera: any CodeCamera, found: @escaping (String) -> Void) {
        self.found = found
        _scanner = State(initialValue: PairingScanner(camera: camera))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if scanner.state == .scanning, let preview = scanner.camera.preview {
                    CameraPreview(view: preview)
                        .ignoresSafeArea(edges: .horizontal)
                        .accessibilityElement()
                        .accessibilityLabel(Text(.remoteScanCamera))
                        .accessibilityAddTraits(.isImage)
                }
                // All its lines, scrolled where the camera leaves them no room
                ViewThatFits(in: .vertical) {
                    words
                    ScrollView { words }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .navigationTitle(Text(.remoteScan))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        dismiss()
                    } label: {
                        Text(.cancel)
                    }
                    .keyboardShortcut(.cancelAction)
                }
            }
        }
        .onChange(of: said) { GameSession.post(said, assertive: true) }
        .task { await scanner.start(found: found) }
        .onDisappear { scanner.stop() }
    }

    private var said: String {
        switch scanner.state {
        case .waiting, .scanning: String(localized: scanner.sawOther ? .remoteScanOther : .remoteScanHint)
        case .unavailable: String(localized: .remoteScanUnavailable)
        case .denied: String(localized: .remoteScanDenied)
        }
    }

    private var words: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(verbatim: said)
            if scanner.state == .denied, let settings = URL(string: UIApplication.openSettingsURLString) {
                Button {
                    openURL(settings)
                } label: {
                    Text(.remoteScanOpenSettings)
                }
                .buttonStyle(FilledButtonStyle())
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
    }
}

private struct CameraPreview: UIViewRepresentable {
    let view: UIView

    func makeUIView(context: Context) -> UIView { view }
    func updateUIView(_ view: UIView, context: Context) {}
}
