import MudletCore
import SwiftUI

/// The game screen: the main console's text and the input line. The console's colours, scrollback and VoiceOver come
/// with the game screen's own pull request; this shows the text as it comes.
struct GameView: View {
    let game: GameSession

    @State private var input = ""
    @FocusState private var inputFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 0) {
                        ForEach(game.lines) { line in
                            Text(verbatim: line.text)
                                .id(line.id)
                        }
                        if let tail = game.tailLine {
                            Text(verbatim: tail.text)
                                .id(tail.id)
                        }
                    }
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)
                }
                .onChange(of: game.lines.count) {
                    if let last = game.tailLine?.id ?? game.lines.last?.id {
                        proxy.scrollTo(last, anchor: .bottom)
                    }
                }
            }
            Divider()
            Group {
                if game.hidesInput {
                    SecureField(text: $input) { Text(.gameInput) }
                } else {
                    TextField(text: $input) { Text(.gameInput) }
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
            }
            .focused($inputFocused)
            .submitLabel(.send)
            .onSubmit(send)
            .padding()
        }
        .navigationTitle(Text(verbatim: game.name))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { inputFocused = true }
    }

    private func send() {
        if game.hidesInput {
            game.engine.sendHidden(input)
        } else {
            game.engine.send(input)
        }
        input = ""
        inputFocused = true
    }
}
