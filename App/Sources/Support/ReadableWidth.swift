import SwiftUI

/// Margins that keep a list of text to a readable line length on a wide screen, as an iPad's at regular width, where
/// lines would otherwise run the whole width. The length grows with the text size, so the largest sizes get the whole
/// width.
struct ReadableWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .body) private var readable: CGFloat = 672
    @State private var width: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .contentMargins(
                .horizontal, sizeClass == .regular ? max(0, (width - readable) / 2) : nil, for: .scrollContent
            )
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }
}

extension View {
    func readableWidth() -> some View {
        modifier(ReadableWidth())
    }

    /// Text that is in English whatever the app's language, as the release notes and a report are: in English's locale,
    /// and left to right in a right-to-left language
    func inEnglish() -> some View {
        environment(\.locale, Locale(identifier: "en")).environment(\.layoutDirection, .leftToRight)
    }
}
