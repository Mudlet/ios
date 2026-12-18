// The Qt value types native/api passes, as plain Swift values. CoreGraphics' types are not used, as they are not
// Sendable on every platform the package builds for, and QRect and QSize are whole pixels where CGRect is not.

/// QSize: whole pixels; an empty size (either side 0 or less) is Qt's empty, which native/api uses for "none".
public struct Size: Sendable, Hashable {
    public var width: Int
    public var height: Int

    public init(width: Int, height: Int) {
        self.width = width
        self.height = height
    }

    public static let zero = Size(width: 0, height: 0)

    public var isEmpty: Bool { width <= 0 || height <= 0 }
}

/// QRect: x and y from the parent's top left corner, in whole pixels.
public struct Rect: Sendable, Hashable {
    public var x: Int
    public var y: Int
    public var width: Int
    public var height: Int

    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public static let zero = Rect(x: 0, y: 0, width: 0, height: 0)

    public var size: Size { Size(width: width, height: height) }
    public var isEmpty: Bool { width <= 0 || height <= 0 }
}

/// QPointF.
public struct Point: Sendable, Hashable {
    public var x: Double
    public var y: Double

    public init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    public static let zero = Point(x: 0, y: 0)
}

/// A QVariant as native/api's QVariantMaps carry it: Lua's getConfig() values, and the fields of a script item.
public enum Variant: Sendable, Hashable {
    case bool(Bool)
    case int(Int)
    case double(Double)
    case string(String)
    case list([Variant])
    case map([String: Variant])
}

/// Why the engine did not do what it was asked: native/api's refusal, a QString that is empty once done, or the
/// QString side of a std::variant. Its text is the engine's own, in English, for the UI to show or log.
public struct EngineRefusal: Error, Sendable, Hashable, CustomStringConvertible {
    public var reason: String

    public init(_ reason: String) {
        self.reason = reason
    }

    public var description: String { reason }

    /// Turns native/api's "why not, empty once done" into a throw, for the bridge over the C++.
    public static func check(_ reason: String) throws(EngineRefusal) {
        if !reason.isEmpty {
            throw EngineRefusal(reason)
        }
    }
}
