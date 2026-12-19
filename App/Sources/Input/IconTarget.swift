import SwiftUI

/// An icon-only button's label with the 44-point square touch target the HIG asks for, which a bare symbol is not.
/// The system's icon-only style underneath keeps the title as its accessibility label.
struct IconTargetLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label(configuration)
            .labelStyle(.iconOnly)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

extension LabelStyle where Self == IconTargetLabelStyle {
    static var iconTarget: IconTargetLabelStyle { IconTargetLabelStyle() }
}
