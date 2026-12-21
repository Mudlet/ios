import SwiftUI
import Testing

@testable import Mudlet

// The in-process screen checks: each shown red by a screen broken for it, then the app's screens, each in the ways the
// UI tests check them. One at a time: each shows a window of its own, made key, which another test's would cover
@MainActor
@Suite(.serialized)
struct ScreenChecksTests {
    private func found(_ view: some View) async throws -> Set<ScreenAudit.Check> {
        let (elements, bounds) = try await ScreenHost.show(view, .plain)
        #expect(!elements.isEmpty, "no accessibility elements")
        return Set(ScreenAudit.findings(elements, inside: bounds).map(\.check))
    }

    private var heading: some View { Text(verbatim: "Heading").accessibilityAddTraits(.isHeader) }

    @Test func aScreenWithAHeadingAndALabelledControlPasses() async throws {
        let screen = VStack {
            heading
            Button {
            } label: {
                Text(verbatim: "Go").frame(width: 60, height: 44)
            }
        }
        #expect(try await found(screen).isEmpty)
    }

    @Test func aControlWithNoWordsIsFound() async throws {
        let screen = VStack {
            heading
            Color.red.frame(width: 44, height: 44).accessibilityAddTraits(.isButton).onTapGesture {}
        }
        #expect(try await found(screen) == [.unlabelled])
    }

    @Test func aControlSmallerThanAFingerIsFound() async throws {
        let screen = VStack {
            heading
            Button {
            } label: {
                Color.red.frame(width: 10, height: 10)
            }
            .accessibilityLabel(Text(verbatim: "Tiny"))
        }
        #expect(try await found(screen) == [.smallTarget])
    }

    @Test func aScreenWithNoHeadingIsFound() async throws {
        #expect(try await found(Text(verbatim: "Nothing to name it")) == [.noHeading])
    }

    @Test func controlsOverEachOtherAreFound() async throws {
        let screen = VStack {
            heading
            ZStack {
                Button {
                } label: {
                    Text(verbatim: "One").frame(width: 80, height: 44)
                }
                Button {
                } label: {
                    Text(verbatim: "Two").frame(width: 80, height: 44)
                }
                .offset(x: 40)
            }
        }
        #expect(try await found(screen) == [.overlappingControls])
    }

    // Each with the start of a label it shows once it has loaded, near its top: a list makes no rows far below the
    // screen, where the largest text puts the report's "Ready to send"
    @Test(arguments: [("about", "Version"), ("changelog", "No release notes yet"), ("report", "Share")])
    func theScreenPassesEachCheck(_ name: String, ready: String) async throws {
        let findings = try await ScreenHost.check(name, ready: ready)
        #expect(findings.isEmpty, "\(name): \(findings.joined(separator: "; "))")
    }
}
