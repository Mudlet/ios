import MudletCore
import SwiftUI

/// What each stable release up to this build said is new, from docs/release-notes.md, as desktop Mudlet's Help >
/// "Show changelog" shows its own: a heading for each version, the newest first, and its lines under it, a row each for
/// VoiceOver to read and move through. As Android's `ChangelogScreen`.
struct ChangelogView: View {
    /// nil while it is read
    @State private var releases: [ReleaseNotes]?

    var body: some View {
        List {
            switch releases {
            case nil:
                Text(.changelogLoading)
            case let shown? where shown.isEmpty:
                Text(.changelogNone)
            case let shown?:
                ForEach(shown, id: \.version) { release in
                    Section {
                        ForEach(Array(release.lines.enumerated()), id: \.offset) { _, line in
                            // The notes are written in English alone, as the App Store's are
                            Text(Self.english(line))
                                .inEnglish()
                        }
                    } header: {
                        Text(.changelogVersion(release.version))
                            .accessibilityAddTraits(.isHeader)
                    }
                }
            }
        }
        .textSelection(.enabled)
        .readableWidth()
        .navigationTitle(Text(.changelogTitle))
        .task {
            releases = await Self.load(Bundle.main.url(forResource: ReleaseNotes.asset, withExtension: nil))
        }
    }

    /// text marked as English, so that VoiceOver reads it in an English voice whatever the app's language
    static func english(_ text: String) -> AttributedString {
        var marked = AttributedString(text)
        marked.languageIdentifier = "en"
        return marked
    }

    /// The releases in the file at url, read off the main thread; none where the bundle lacks it, which
    /// `ChangelogTests` keeps from happening.
    nonisolated static func load(_ url: URL?) async -> [ReleaseNotes] {
        // Detached, as a nonisolated async function runs on its caller's actor where approachable concurrency is on
        await Task.detached(priority: .userInitiated) {
            guard let url, let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
            return ReleaseNotes.parse(text)
        }.value
    }
}

/// Help and about's row for the Changelog, as desktop's Help > "Show changelog", at the end of its Help section as on
/// Android
struct ChangelogLink: View {
    var body: some View {
        NavigationLink {
            ChangelogView()
        } label: {
            Label {
                Text(.helpChangelog)
            } icon: {
                Image(systemName: "list.bullet.rectangle")
            }
        }
        .opensOnReturn()
    }
}

#Preview {
    NavigationStack {
        ChangelogView()
    }
}
