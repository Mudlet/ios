import SwiftUI
import Testing

@testable import Mudlet

@MainActor
struct TextColoursTests {
    /// A form's rows and what is round them, and a selected row's, as screenshots of an iPad have it
    private static let light = [Color.white, Color(red: 0.95, green: 0.95, blue: 0.97), rgb(232, 227, 217)]
    /// And in a dark appearance, a sheet's lighter rows among them
    private static let dark = [Color.black, rgb(28, 28, 30), rgb(44, 44, 46)]

    @Test(arguments: [ColorScheme.light, .dark])
    func redAndOrangeTextIsPlainEnoughToRead(_ scheme: ColorScheme) {
        for ground in scheme == .light ? Self.light : Self.dark {
            for text in [Color.errorText, .warningText] {
                #expect(Self.contrast(text, ground, scheme) >= 4.5, "\(text) on \(ground)")
            }
        }
        #expect(Self.contrast(.white, .badge, scheme) >= 4.5)
    }

    @Test func theSystemsAreNot() {
        for text in [Color.red, .orange] { #expect(Self.contrast(text, .white, .light) < 4.5, "\(text)") }
    }

    private static func rgb(_ red: Double, _ green: Double, _ blue: Double) -> Color {
        Color(red: red / 255, green: green / 255, blue: blue / 255)
    }

    private static func contrast(_ first: Color, _ second: Color, _ scheme: ColorScheme) -> Double {
        var environment = EnvironmentValues()
        environment.colorScheme = scheme
        let luminances = [first, second].map { color in
            let color = color.resolve(in: environment)
            return 0.2126 * Double(color.linearRed) + 0.7152 * Double(color.linearGreen)
                + 0.0722 * Double(color.linearBlue)
        }
        return ((luminances.max() ?? 0) + 0.05) / ((luminances.min() ?? 0) + 0.05)
    }
}
