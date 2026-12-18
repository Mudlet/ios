import SwiftUI

/// An icon-only button's label with the 44-point square touch target the HIG asks for, which a bare symbol is not:
/// the title stays its accessibility label
struct IconTargetLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.icon
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
            .accessibilityLabel(configuration.title)
    }
}

extension LabelStyle where Self == IconTargetLabelStyle {
    static var iconTarget: IconTargetLabelStyle { IconTargetLabelStyle() }
}
