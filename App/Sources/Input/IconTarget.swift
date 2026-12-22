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

/// An icon-only toggle drawn as a button of that size, filled while it is on. The system's button style for a toggle
/// adds 12 points beside its label and 7 over and under it, so that a label of 44 points takes 68 by 58.
struct IconTargetToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            configuration.isOn.toggle()
        } label: {
            configuration.label
                .labelStyle(.iconTarget)
                .background {
                    if configuration.isOn {
                        RoundedRectangle(cornerRadius: 8).fill(.tint).opacity(0.2)
                    }
                }
        }
        .buttonStyle(.borderless)
        .accessibilityAddTraits(.isToggle)
        .accessibilityValue(configuration.isOn ? Text(.barsButtonOn) : Text(.barsButtonOff))
    }
}

extension ToggleStyle where Self == IconTargetToggleStyle {
    static var iconTarget: IconTargetToggleStyle { IconTargetToggleStyle() }
}
