import SwiftUI

/// Margins that keep a list of text to a readable line length on a wide screen, as an iPad's at regular width, where
/// lines would otherwise run the whole width. The length grows with the text size, so the largest sizes get the whole
/// width.
struct ReadableWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass
    @ScaledMetric(relativeTo: .body) private var readable: CGFloat = 672
    @State private var width: CGFloat = 0

    // The system's own margins (nil) wherever a readable column would need less, as on a narrow window, at the
    // largest text sizes, or before the width is known: a margin set replaces them
    private var margin: CGFloat? {
        let around = (width - readable) / 2
        return sizeClass == .regular && around > Self.systemMargin ? around : nil
    }

    // A list's default margin at regular width, the least a readable margin replaces
    private static let systemMargin: CGFloat = 20

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margin, for: .scrollContent)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
    }
}

extension View {
    func readableWidth() -> some View {
        modifier(ReadableWidth())
    }

    /// A sheet of many rows as large as a page on an iPad, whose form sheet shows a third of an editor's and hides the
    /// screen under it as much; an iPhone's sheets are the one size
    func pageSheet() -> some View {
        presentationSizing(.page)
    }

    /// Text that is in English whatever the app's language, as the release notes and a report are: in English's locale,
    /// and left to right in a right-to-left language
    func inEnglish() -> some View {
        environment(\.locale, Locale(identifier: "en")).environment(\.layoutDirection, .leftToRight)
    }
}
