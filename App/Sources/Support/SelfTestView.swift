#if DEBUG
    import MudletCore
    import SwiftUI
    import UIKit

    /// The developers' screen, in debug builds only, as Android's `SelfTestScreen`: connect to any game, see its text,
    /// send commands and Lua, and, behind "Show debug", every status the engine and the profile give, and a button that
    /// crashes the app, to try the offer to report it as the app starts again. Android's buttons that stop or kill the
    /// engine's process have no counterpart: the engine runs in the app's process. session is the self-test profile's,
    /// while it is open.
    struct SelfTestView: View {
        let selfTest: SelfTest
        let control: any IEngineControl
        let session: () -> (any IEngine)?

        @State private var host = SelfTest.suggestedHost
        @State private var port = String(SelfTest.telnetPort)
        @State private var tls = false
        @State private var command = ""
        @State private var showDebug = false
        @State private var refusal: String?
        @State private var consoleSize = CGSize.zero
        @FocusState private var typing: Bool
        // The most the settings above the console take, so the console keeps most of the screen; they scroll within it
        @ScaledMetric(relativeTo: .body) private var settingsHeight: CGFloat = 220
        @ScaledMetric(relativeTo: .footnote) private var cellWidth = Self.cell.width
        @ScaledMetric(relativeTo: .footnote) private var cellHeight = Self.cell.height

        var body: some View {
            VStack(spacing: 8) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        TextField(text: $host) { Text(.selfTestHost) }
                            .textContentType(.URL)
                            .keyboardType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                        TextField(text: $port) { Text(.selfTestPort) }
                            .keyboardType(.numberPad)
                        Toggle(isOn: $tls) { Text(.selfTestTls) }
                        Button(.selfTestConnect, action: connect)
                            .disabled(host.trimmingCharacters(in: .whitespaces).isEmpty)
                        Button(.selfTestDisconnect) { session()?.disconnectFromGame() }
                        Toggle(isOn: $showDebug) { Text(.selfTestShowDebug) }
                        if let refusal {
                            // The engine's own words
                            Text(verbatim: refusal)
                                .foregroundStyle(.red)
                        }
                        if showDebug {
                            Text(.selfTestDebugHeading)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Text(.selfTestProcess(Int(ProcessInfo.processInfo.processIdentifier)))
                            // The engine's and the profile's lists may share a line, so each is told apart by its place
                            ForEach(Array(selfTest.statusLines.enumerated()), id: \.offset) { _, line in
                                // The engine's keys and values, as it gives them
                                Text(verbatim: line)
                                    .font(.footnote.monospaced())
                            }
                            Button(role: .destructive) {
                                fatalError("the self-test's crash")
                            } label: {
                                Text(.selfTestCrash)
                            }
                        }
                    }
                    .textFieldStyle(.roundedBorder)
                    .padding(.horizontal)
                }
                .frame(maxHeight: showDebug ? .infinity : settingsHeight)
                console
                HStack {
                    TextField(text: $command) { Text(.selfTestCommand) }
                        .focused($typing)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .onSubmit(submit)
                        .submitLabel(.send)
                    Button(.selfTestSend, action: submit)
                }
                .padding(.horizontal)
            }
            .navigationTitle(Text(.selfTestTitle))
        }

        private var console: some View {
            ScrollViewReader { reader in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        // The game's text, as it sends it
                        // Each line by its number, so the rows stay put as the oldest are dropped
                        let first = selfTest.firstLine
                        ForEach(first..<(first + selfTest.lines.count), id: \.self) { number in
                            let line = selfTest.lines[number - first]
                            // An empty Text takes no height, and the game's blank line is a row
                            Text(verbatim: line.isEmpty ? " " : line)
                        }
                        if let tail = selfTest.tail {
                            Text(verbatim: tail)
                        }
                        Color.clear.frame(height: 1).id(Self.end)
                    }
                    .font(.footnote.monospaced())
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self, of: \.size.width) { consoleSize.width = $0 }
                    .padding(.horizontal, 4)
                }
                .onGeometryChange(for: CGFloat.self, of: \.size.height) { consoleSize.height = $0 }
                .background(.background.secondary)
                .onChange(of: selfTest.received) { reader.scrollTo(Self.end, anchor: .bottom) }
                .onChange(of: selfTest.tail) { reader.scrollTo(Self.end, anchor: .bottom) }
            }
            .onChange(of: consoleSize) { tellScreenSize() }
            // The profile's session comes as it opens, which its statuses say, after connect() has returned
            .onChange(of: selfTest.statusLines) { tellScreenSize() }
            .onChange(of: typing) { tellScreenSize() }
            .onChange(of: cellWidth) { tellScreenSize() }
            .onChange(of: cellHeight) { tellScreenSize() }
        }

        // The columns and rows of the console's font that fit, which a game that asks is told; again as the profile
        // opens, as the console or the text size changes. Not while the keyboard is up for the command line, which
        // leaves the console a few rows: the game would be told those, and its full size again as it goes
        private func tellScreenSize() {
            if !typing,
                let screen = SelfTest.screenSize(
                    width: consoleSize.width, height: consoleSize.height, cellWidth: cellWidth, cellHeight: cellHeight)
            {
                session()?.setScreenSize(columns: screen.width, rows: screen.height)
            }
        }

        private func connect() {
            do {
                refusal = nil
                if try selfTest.connect(control, host: host, port: port, tls: tls) { tellScreenSize() }
            } catch {
                refusal = error.reason
            }
        }

        private func submit() {
            guard let engine = session() else { return }
            selfTest.submit(command, to: engine)
            command = ""
        }

        private static let end = "end"

        // A character of the console's font at the footnote size of Dynamic Type's default, which @ScaledMetric takes
        // for its base and scales with the player's text size
        private static var cell: CGSize {
            let base = UITraitCollection(preferredContentSizeCategory: .large)
            let size = UIFontDescriptor.preferredFontDescriptor(withTextStyle: .footnote, compatibleWith: base)
                .pointSize
            let font = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
            return ("M" as NSString).size(withAttributes: [.font: font])
        }
    }
#endif
