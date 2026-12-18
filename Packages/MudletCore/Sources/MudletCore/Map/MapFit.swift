import Foundation

/// A rectangle in the game area's pixels, its origin at the area's top left, or, for a window in a scroll box, at the
/// top left of the box's content
public struct PxRect: Sendable, Hashable {
    public var x: Double
    public var y: Double
    public var w: Double
    public var h: Double

    public init(_ x: Double, _ y: Double, _ w: Double, _ h: Double) {
        self.x = x
        self.y = y
        self.w = w
        self.h = h
    }

    public var right: Double { x + w }
    public var bottom: Double { y + h }

    /// The part of this inside other, or nil for none
    public func intersect(_ other: PxRect) -> PxRect? {
        let left = max(x, other.x)
        let top = max(y, other.y)
        let r = min(right, other.right)
        let b = min(bottom, other.bottom)
        return r > left && b > top ? PxRect(left, top, r - left, b - top) : nil
    }

    /// Whether all of other lies inside this
    public func contains(_ other: PxRect) -> Bool {
        other.x >= x && other.y >= y && other.right <= right && other.bottom <= bottom
    }

    /// This rectangle moved dx across and dy down
    public func offset(_ dx: Double, _ dy: Double) -> PxRect {
        PxRect(x + dx, y + dy, w, h)
    }
}

/// A point of a map frame, in its pixels from its top left: what mapPointer takes
public struct MapPoint: Sendable, Hashable {
    public var x: Double
    public var y: Double

    public init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// Where the game screen draws a map frame frameW by frameH pixels in box, in the pixels of what draws it: scaled
/// alike across and down and centred, so a touch on it goes back to the point of the frame under it. As large as fits;
/// or, asRedrawn, a frame the engine drew for a box of another size as it will draw the map for this one. Mudlet sizes
/// its rooms by the shorter side of what it draws in and keeps the map's middle in its middle (T2DMap::paintEvent()),
/// so that frame is scaled by the shorter sides of the two: the map stays where it is, and as large, when the frame for
/// this box comes, cut off where the frame is larger than the box and short of its edges where it is smaller.
public struct MapFit: Sendable, Hashable {
    /// The largest setMapScale the engine takes: IEngine::maxMapScale
    public static let maxRenderScale = 8.0

    public let frameW: Int
    public let frameH: Int
    public let box: PxRect

    /// Screen pixels per pixel of the frame; 0 for a frame or box with no size
    public let scale: Double

    /// What to ask the engine to draw the mapper's map at (setMapScale): scale in hundredths, down, so a box a
    /// fraction of a pixel larger asks for no new map; at least 1 and at most maxRenderScale, which the engine takes
    public let renderScale: Double

    /// Where the frame is drawn, inside box
    public let drawn: PxRect

    /// The frame's middle, where the zoom buttons zoom about
    public let centre: MapPoint

    public init(frameW: Int, frameH: Int, box: PxRect, asRedrawn: Bool = false) {
        self.frameW = frameW
        self.frameH = frameH
        self.box = box
        let w = Double(frameW)
        let h = Double(frameH)
        let scale: Double
        if frameW <= 0 || frameH <= 0 || box.w <= 0 || box.h <= 0 {
            scale = 0
        } else if asRedrawn {
            scale = min(box.w, box.h) / min(w, h)
        } else {
            scale = min(box.w / w, box.h / h)
        }
        self.scale = scale
        renderScale = min(max((scale * 100).rounded(.down) / 100, 1), MapFit.maxRenderScale)
        drawn = PxRect(box.x + (box.w - w * scale) / 2, box.y + (box.h - h * scale) / 2, w * scale, h * scale)
        centre = MapPoint(w / 2, h / 2)
    }

    /// The point of the frame, as drawn unmoved, at x, y in box's pixels, off it or not; nil for a fit with no size
    public func toMap(_ x: Double, _ y: Double) -> MapPoint? {
        scale > 0 ? MapPoint((x - drawn.x) / scale, (y - drawn.y) / scale) : nil
    }

    /// The point of the frame under x, y, in box's pixels; nil off what is drawn
    public func toFrame(_ x: Double, _ y: Double) -> MapPoint? {
        if scale <= 0 || x < drawn.x || y < drawn.y || x >= drawn.right || y >= drawn.bottom { return nil }
        // Kept inside the frame, which floating-point rounding at its far edges could leave
        return MapPoint(
            min(max((x - drawn.x) / scale, 0), Double(frameW) - 1),
            min(max((y - drawn.y) / scale, 0), Double(frameH) - 1)
        )
    }

    /// A frame the engine drew for whole, as large as it is drawn there (asRedrawn) but with its middle in box's
    /// middle, cut off where it is larger than the box: the map behind the text shown in the corner, its rooms as
    /// large as they are drawn behind the text and the player, whom it follows, in the box's middle.
    public static func centred(frameW: Int, frameH: Int, whole: PxRect, box: PxRect) -> MapFit {
        let scale = MapFit(frameW: frameW, frameH: frameH, box: whole, asRedrawn: true).scale
        let w = Double(frameW) * scale
        let h = Double(frameH) * scale
        return MapFit(frameW: frameW, frameH: frameH, box: PxRect(box.x + (box.w - w) / 2, box.y + (box.h - h) / 2, w, h))
    }
}

/// A pinch as turns of a mouse wheel, which is how Mudlet's map zooms: each notch (wheelNotch) zooms it by 7%
/// (TMapPainter::zoomAtPoint()), in unless the player inverted the map's zoom. What does not make a whole notch yet
/// is kept for the pinch's next step, so a slow pinch zooms as far as a quick one.
public struct ZoomNotches: Sendable, Hashable {
    /// A notch of the wheel, in wheelY's eighths of a degree
    public static let wheelNotch = 120

    // What one notch scales the map by
    private static let lnNotch = log(1.07)

    private var logZoom = 0.0

    public init() {}

    /// Adds a step of the pinch that scaled it by zoom; the whole notches it now makes, positive spreading the fingers
    public mutating func add(_ zoom: Double) -> Int {
        if zoom <= 0 || !zoom.isFinite { return 0 }
        logZoom += log(zoom)
        let notches = Int(logZoom / ZoomNotches.lnNotch)
        logZoom -= Double(notches) * ZoomNotches.lnNotch
        return notches
    }
}
