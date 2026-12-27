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
}
