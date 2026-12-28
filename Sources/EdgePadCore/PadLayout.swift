import Foundation

public enum Side: String, Codable, Hashable, Sendable { case left, right }

/// What a finger landing at a point could become. A top corner is both: a tap there
/// belongs to the top strip, a vertical slide belongs to the side.
public struct Hit: Equatable, Sendable {
    public var top: Int?
    public var side: Side?
    public init(top: Int? = nil, side: Side? = nil) { self.top = top; self.side = side }
}

/// Zone geometry in millimetres. The origin is the bottom left corner of the trackpad.
public struct PadLayout: Equatable, Sendable {
    public var width: Double
    public var height: Double
    public var sideWidth: Double
    public var topHeight: Double
    public var topCount: Int

    public init(width: Double, height: Double, sideWidth: Double, topHeight: Double, topCount: Int) {
        self.width = width
        self.height = height
        self.sideWidth = sideWidth
        self.topHeight = topHeight
        self.topCount = topCount
    }

    public func hit(x: Double, y: Double) -> Hit? {
        var hit = Hit()
        if topCount > 0, y >= height - topHeight {
            hit.top = min(max(Int(x / width * Double(topCount)), 0), topCount - 1)
        }
        if x <= sideWidth { hit.side = .left } else if x >= width - sideWidth { hit.side = .right }
        return hit == Hit() ? nil : hit
    }

    /// How far below the strip a finger may stray while it moves along the top edge.
    public static let strayDepth = 8.0 // mm
    /// How far past a border a finger must go to change section, so that it cannot flicker.
    public static let borderGrip = 1.5 // mm

    /// The top section for a finger moving along the top edge, or nil once it has left the edge.
    public func section(x: Double, y: Double, current: Int?) -> Int? {
        guard topCount > 0, y >= height - topHeight - Self.strayDepth else { return nil }
        let size = width / Double(topCount)
        if let current, x > Double(current) * size - Self.borderGrip, x < Double(current + 1) * size + Self.borderGrip {
            return current
        }
        return min(max(Int(x / size), 0), topCount - 1)
    }
}
