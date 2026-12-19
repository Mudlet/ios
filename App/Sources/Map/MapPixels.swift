import CoreGraphics
import MudletCore
import UIKit

/// A map frame's pixels, for weighing its colours against the console's text (MapBehindText, TextBehindMap) and cutting
/// its background out: decoded off the main thread, as a frame is millions of pixels
enum MapPixels {
    /// What a frame makes for the map behind the text and the text behind the map
    struct Decoded: @unchecked Sendable {
        // UIImage is immutable and safe to use from any thread (UIKit's documentation), whether or not the SDK marks
        // it Sendable
        let image: UIImage?
        let tones: MapBehindText.Tones?
        /// The frame with its background cut out, and what it was weighed against, where asked for
        let cutOut: UIImage?
        let ground: TextBehindMap.Ground?
    }

    /// Decodes png, finds its tones, and with cutOut cuts its background out too
    static func decode(_ png: Data, cutOut wantsCutOut: Bool) -> Decoded {
        guard let image = UIImage(data: png), let cg = image.cgImage, var pixels = abgr(cg) else {
            return Decoded(image: nil, tones: nil, cutOut: nil, ground: nil)
        }
        let width = cg.width
        let height = cg.height
        let tones = MapBehindText.tones(width: width, height: height) { y, row in
            for x in 0..<width { row[x] = argb(pixels[y * width + x]) }
        }
        guard wantsCutOut else {
            return Decoded(image: image.preparingForDisplay() ?? image, tones: tones, cutOut: nil, ground: nil)
        }
        let ground = TextBehindMap.cutOut(&pixels, width: width, height: height, layout: .abgr)
        return Decoded(
            image: image.preparingForDisplay() ?? image, tones: tones,
            cutOut: makeImage(pixels, width: width, height: height),
            ground: ground)
    }

    // The bitmap info of red-first bytes, premultiplied: what TextBehindMap's abgr layout reads on a little-endian
    // device, as every iPhone and iPad is
    private static let bitmapInfo = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue

    private static func abgr(_ image: CGImage) -> [UInt32]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt32](repeating: 0, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard
                let context = CGContext(
                    data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: bitmapInfo)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? pixels : nil
    }

    private static func makeImage(_ pixels: [UInt32], width: Int, height: Int) -> UIImage? {
        let data = pixels.withUnsafeBytes { Data($0) }
        guard let provider = CGDataProvider(data: data as CFData),
            let image = CGImage(
                width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo),
                provider: provider,
                decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: image)
    }

    // A premultiplied abgr pixel as 0xAARRGGBB, not premultiplied, as MapBehindText weighs it: premultiplied, a
    // translucent pixel would count as darker than it shows over a background that is not black
    static func argb(_ pixel: UInt32) -> UInt32 {
        let alpha = pixel >> 24
        func channel(_ shift: UInt32) -> UInt32 {
            let value = pixel >> shift & 0xFF
            return alpha == 0 || alpha == 0xFF ? value : min((value * 0xFF + alpha / 2) / alpha, 0xFF)
        }
        return alpha << 24 | channel(0) << 16 | channel(8) << 8 | channel(16)
    }
}
