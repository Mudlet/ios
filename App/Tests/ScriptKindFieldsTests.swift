import MudletCore
import SwiftUI
import Testing
import UIKit

@testable import Mudlet

@MainActor
struct ScriptKindFieldsTests {
    @Test func whatAMenuIsSetToIsDarkEnoughToRead() async throws {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the test host has no window scene")
        // A key binding's: beside its menu are only switches, whose ends have no dark part
        let key = ScriptItem(kind: .key, fields: [:])
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        window.overrideUserInterfaceStyle = .light
        window.rootViewController = UIHostingController(
            rootView: Form { ScriptKindFields(item: .constant(key), siblings: []) })
        window.isHidden = false
        defer {
            window.isHidden = true
            window.rootViewController = nil
        }
        var darkest = 1.0
        for _ in 0..<30 where darkest > 0.18 {
            try await Task.sleep(for: .milliseconds(100))
            darkest = try Self.darkestAtTheEnd(of: window)
        }
        // On white, 0.18 is WCAG's 4.5:1 and the system's grey for a menu's value 0.25
        #expect(darkest <= 0.18, "\(1.05 / (darkest + 0.05)):1")
    }

    /// The least luminance, from 0 to 1, in the window's trailing half, where a menu's value is
    private static func darkestAtTheEnd(of window: UIWindow) throws -> Double {
        let format = UIGraphicsImageRendererFormat()
        // Fine enough that a letter's strokes are drawn in full somewhere
        format.scale = 3
        let image = UIGraphicsImageRenderer(bounds: window.bounds, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
        let whole = try #require(image.cgImage)
        let half = try #require(
            whole.cropping(to: CGRect(x: whole.width / 2, y: 0, width: whole.width / 2, height: whole.height)))
        let context = try #require(
            CGContext(
                data: nil, width: half.width, height: half.height, bitsPerComponent: 8, bytesPerRow: half.width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.draw(half, in: CGRect(x: 0, y: 0, width: half.width, height: half.height))
        let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
        func linear(_ value: UInt8) -> Double {
            let part = Double(value) / 255
            return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        return stride(from: 0, to: half.width * half.height * 4, by: 4).map {
            0.2126 * linear(pixels[$0]) + 0.7152 * linear(pixels[$0 + 1]) + 0.0722 * linear(pixels[$0 + 2])
        }.min() ?? 1
    }
}
