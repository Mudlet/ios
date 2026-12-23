import SwiftUI

extension Color {
    /// The system's red and orange for text, nearer the text's own colour: on a form's white they are 3.6:1 and 2.3:1,
    /// and on a selected row less, short of the 4.5:1 that text of their size needs
    static let errorText = Color.red.mix(with: .primary, by: 0.25)
    static let warningText = Color.orange.mix(with: .primary, by: 0.35)
    /// Red under white text, in a dark appearance too
    static let badge = Color.red.mix(with: .black, by: 0.2)
}
