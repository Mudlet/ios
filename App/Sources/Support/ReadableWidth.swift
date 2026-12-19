import SwiftUI

/// Margins that keep a list of text to a readable line length on a wide screen, as an iPad's at regular width, where
/// lines would otherwise run the whole width
struct ReadableWidth: ViewModifier {
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        content.contentMargins(.horizontal, sizeClass == .regular ? 100 : nil, for: .scrollContent)
    }
}

extension View {
    func readableWidth() -> some View {
        modifier(ReadableWidth())
    }
}
