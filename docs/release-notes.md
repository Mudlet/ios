# Release notes

What each stable release of Mudlet for iOS says is new, as Android's `docs/release-notes.md` does for it. The app
carries this file (`project.yml` copies it into the bundle) and its Changelog shows each release's section, the newest
first, as desktop Mudlet's Help > "Show changelog" does (`ReleaseNotes.parse`, `App/Sources/Support/ChangelogView.swift`).
A section is headed `## <version>`, three numbers and nothing else, and holds plain lines (a leading "- " reads fine
as a list), in English, at most 4,000 characters, the most the App Store's "What's New in This Version" takes.

Each release has a section below this example, the newest first:

```text
## x.y.z

- What a player will notice first.
- Then the rest, in a line each.
```
