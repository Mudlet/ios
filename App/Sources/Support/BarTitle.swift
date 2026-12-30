import SwiftUI

extension View {
    /// The screen's inline bar title, whole where a long name or a long language's words leave it less room than the
    /// bar's buttons: the bar's own title is cut there, and cannot shrink
    ///
    /// `short` for a title whole beside the buttons at the usual text size: one text, which shrinks where larger text or
    /// a longer language needs it to. Changed for a smaller one as the text grows, the audit takes it for cut
    ///
    /// Not `narrow` where the bar's own title has the room it needs, as the start screen's on a phone
    ///
    /// VoiceOver goes to it as `focused` says
    func barTitle(
        _ title: Text, short: Bool = false, narrow: Bool = true, focused: AccessibilityFocusState<Bool>.Binding? = nil
    ) -> some View {
        modifier(BarTitle(title: title, short: short, narrow: narrow, focused: focused))
    }

    /// The screen's large title, but in the bar at the accessibility sizes, whole: a phone's width cuts a large one of
    /// more than a word or two there, which never wraps
    func screenTitle(_ title: Text) -> some View {
        modifier(ScreenTitle(title: title))
    }
}

private struct ScreenTitle: ViewModifier {
    let title: Text
    @Environment(\.dynamicTypeSize) private var typeSize

    func body(content: Content) -> some View {
        content.barTitle(title, short: true, narrow: typeSize.isAccessibilitySize)
    }
}

private struct BarTitle: ViewModifier {
    let title: Text
    let short: Bool
    let narrow: Bool
    let focused: AccessibilityFocusState<Bool>.Binding?

    func body(content: Content) -> some View {
        content
            // Names the bar for VoiceOver's rotor, the back button and the UI tests
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(narrow ? .inline : .automatic)
            .toolbar {
                if narrow {
                    ToolbarItem(placement: .principal) {
                        Group {
                            if short {
                                title.font(.headline).minimumScaleFactor(0.5)
                            } else {
                                // Each at a smaller size that fits whole before one shrunk to fit, which the audit
                                // takes for cut
                                ViewThatFits(in: .horizontal) {
                                    title.font(.headline)
                                    title.font(.footnote.weight(.semibold))
                                    // To about half the headline's size and no smaller: past it, a long name's start
                                    // is read
                                    title.font(.footnote.weight(.semibold)).minimumScaleFactor(0.65)
                                }
                            }
                        }
                        .lineLimit(1)
                        // At most the size a bar's title grows to, which the bar's height holds
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .accessibilityShowsLargeContentViewer()
                        .accessibilityAddTraits(.isHeader)
                        .modifier(FocusedAs(focused: focused))
                    }
                }
            }
    }
}

private struct FocusedAs: ViewModifier {
    let focused: AccessibilityFocusState<Bool>.Binding?

    func body(content: Content) -> some View {
        if let focused { content.accessibilityFocused(focused) } else { content }
    }
}
