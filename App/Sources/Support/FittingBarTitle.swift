import SwiftUI

extension View {
    /// The screen's title in its navigation bar, whole beside the bar's buttons in a long language or for a long
    /// name: the system's is cut there
    func fittingBarTitle(_ title: Text) -> some View {
        navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    FittingBarTitle(title: title)
                        // At most the size a bar's title grows to, which the bar's height holds; a long press shows
                        // it larger
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .accessibilityShowsLargeContentViewer { title }
                }
            }
    }
}

/// A bar title at the largest size that fits its room on one line. Each at a smaller size that fits whole comes before
/// one shrunk to fit: the audit takes text drawn shrunk in the bar for cut
struct FittingBarTitle: View {
    let title: Text

    var body: some View {
        ViewThatFits(in: .horizontal) {
            title.font(.headline)
            title.font(.footnote.weight(.semibold))
            title.font(.footnote.weight(.semibold)).minimumScaleFactor(0.5)
        }
        .lineLimit(1)
        .accessibilityAddTraits(.isHeader)
    }
}
