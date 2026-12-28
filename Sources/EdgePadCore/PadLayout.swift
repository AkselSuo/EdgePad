import Foundation

public enum Side: String, Codable, Hashable, Sendable { case left, right }

/// Where the toolbar's sections are. They are called `top` in the code and in saved settings, because that is where they started.
public enum ToolbarEdge: String, Codable, CaseIterable, Sendable { case top, bottom }

/// What a finger landing at a point could become. A corner is both: a tap there
/// belongs to the toolbar, a vertical slide belongs to the side.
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
    public var toolbarEdge: ToolbarEdge

    public init(
        width: Double, height: Double, sideWidth: Double, topHeight: Double, topCount: Int, toolbarEdge: ToolbarEdge = .top
    ) {
        self.width = width
        self.height = height
        self.sideWidth = sideWidth
        self.topHeight = topHeight
        self.topCount = topCount
        self.toolbarEdge = toolbarEdge
    }

    /// How far a point is from the toolbar's edge.
    private func depth(_ y: Double) -> Double { toolbarEdge == .top ? height - y : y }

    public func hit(x: Double, y: Double) -> Hit? {
        var hit = Hit()
        if topCount > 0, depth(y) <= topHeight {
            hit.top = min(max(Int(x / width * Double(topCount)), 0), topCount - 1)
        }
        if x <= sideWidth { hit.side = .left } else if x >= width - sideWidth { hit.side = .right }
        return hit == Hit() ? nil : hit
    }

    /// How far off the toolbar a finger may stray while it moves along the edge.
    public static let strayDepth = 8.0 // mm
    /// How far past a border a finger must go to change section, so that it cannot flicker.
    public static let borderGrip = 1.5 // mm

    /// The section for a finger moving along the toolbar, or nil once it has left the edge.
    public func section(x: Double, y: Double, current: Int?) -> Int? {
        guard topCount > 0, depth(y) <= topHeight + Self.strayDepth else { return nil }
        let size = width / Double(topCount)
        if let current, x > Double(current) * size - Self.borderGrip, x < Double(current + 1) * size + Self.borderGrip {
            return current
        }
        return min(max(Int(x / size), 0), topCount - 1)
    }
}
