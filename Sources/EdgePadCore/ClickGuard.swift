import Foundation

/// With "Tap to click" on, macOS also clicks whatever is under the pointer when a zone is
/// tapped. This swallows exactly that one click and lets every other click through.
public struct ClickGuard: Sendable {
    public static let window = 0.3

    private var armedUntil = -Double.infinity
    private var swallowingUp = false

    public init() {}

    public mutating func zoneTapped(at time: Double) { armedUntil = time + Self.window }

    public mutating func shouldSwallowDown(at time: Double) -> Bool {
        guard time <= armedUntil else {
            swallowingUp = false
            return false
        }
        armedUntil = -.infinity
        swallowingUp = true
        return true
    }

    public mutating func shouldSwallowUp() -> Bool {
        defer { swallowingUp = false }
        return swallowingUp
    }
}
