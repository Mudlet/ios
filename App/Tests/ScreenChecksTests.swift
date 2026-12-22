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

    @Test func aTextFieldNamedOnlyByItsPlaceholderIsFound() async throws {
        let screen = VStack {
            heading
            TextField(text: .constant("23")) { Text(verbatim: "Port") }.frame(height: 44)
        }
        #expect(try await found(screen) == [.unlabelled])
    }

    // On frames of the test's own, as iOS draws no field as low as the lowest
    @Test func aTextFieldALineHighNeedsRoomAroundIt() {
        func checks(gap: CGFloat, width: CGFloat = 200, height: CGFloat = 20) -> [ScreenAudit.Check] {
            let window = CGRect(x: 0, y: 0, width: 400, height: 800)
            let title = ScreenAudit.Element(
                label: "Heading", value: "", traits: .header, frame: CGRect(x: 0, y: 0, width: 200, height: 20))
            let fields = (0..<2).map { row in
                ScreenAudit.Element(
                    label: "Field", value: "typed", traits: [],
                    frame: CGRect(x: 0, y: 100 + CGFloat(row) * (height + gap), width: width, height: height),
                    textEntry: true)
            }
            return ScreenAudit.findings([title] + fields, inside: window).map(\.check)
        }
        #expect(checks(gap: 30).isEmpty)
        // Their middles 23 points apart, a point too near
        #expect(checks(gap: 3) == [.smallTarget, .smallTarget])
        #expect(checks(gap: 30, width: 8) == [.smallTarget, .smallTarget])
        #expect(checks(gap: 30, height: 10) == [.smallTarget, .smallTarget])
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

    @Test func aControlExactlyOverAnotherIsFound() async throws {
        let screen = VStack {
            heading
            ZStack {
                Button {
                } label: {
                    Text(verbatim: "Under").frame(width: 80, height: 44)
                }
                Button {
                } label: {
                    Text(verbatim: "Over").frame(width: 80, height: 44)
                }
            }
        }
        #expect(try await found(screen) == [.overlappingControls])
    }

    // Each with the start of a label it shows once it has loaded, near its top, and one for the largest text where
    // that one is below the screen: a list makes no rows far below it, and there the report's introduction fills it.
    // What is below the screen is not checked, loaded or not, as the UI tests' audit checks what is on it
    @Test(
        arguments: [
            ("about", "Version", nil), ("changelog", "No release notes yet", nil),
            ("report", "Share", "Below is everything a report holds"),
            ("profileEditor", "Address", nil), ("newProfile", "Address", nil), ("listedGame", "Close", nil),
            ("switcher", "Open games", nil), ("certificate", "Certificate not trusted", nil),
            ("certificateOthers", "Certificate not trusted", nil), ("selfTest", "Self-test", nil),
        ] as [(String, String, String?)])
    func theScreenPassesEachCheck(_ name: String, ready: String, readyLargest: String?) async throws {
        let findings = try await ScreenHost.check(name, ready: ready, readyLargest: readyLargest)
        #expect(findings.isEmpty, "\(name): \(findings.joined(separator: "; "))")
    }
}
