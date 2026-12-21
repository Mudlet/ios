import SwiftUI

extension View {
    /// The screen's inline bar title, whole where a long name or a long language's words leave it less room than the
    /// bar's buttons: the bar's own title is cut there, and cannot shrink or wrap
    func barTitle(_ title: Text) -> some View {
        modifier(BarTitle(title: title))
    }
}

private struct BarTitle: ViewModifier {
    let title: Text

    /// Compact in a phone's landscape bar, about 32 points high: room for one line
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    func body(content: Content) -> some View {
        content
            // Names the bar for VoiceOver's rotor, the back button and the UI tests
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    // Each at a smaller size that fits whole before one shrunk to fit, which the audit takes for cut
                    ViewThatFits(in: .horizontal) {
                        title.font(.headline).lineLimit(1)
                        title.font(.footnote.weight(.semibold)).lineLimit(1)
                        title.font(.footnote.weight(.semibold))
                            .lineLimit(verticalSizeClass == .compact ? 1 : 2)
                            .multilineTextAlignment(.center)
                            .minimumScaleFactor(0.5)
                    }
                    // At most the size a bar's title grows to, which the bar's height holds
                    .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                    .accessibilityShowsLargeContentViewer()
                    .accessibilityAddTraits(.isHeader)
                }
            }
    }
}
