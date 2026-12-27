import Foundation

/// A 0...1 value driven by a slide, with 16 steps like the keyboard volume keys.
public enum Level {
    public static let steps = 16.0

    public static func adjusted(_ value: Double, by delta: Double, sensitivity: Double) -> Double {
        min(max(value + delta * sensitivity, 0), 1)
    }

    public enum Tick: Equatable, Sendable { case none, step, end }

    /// The haptic tick to play when a value moves from `old` to `new`.
    public static func tick(from old: Double, to new: Double) -> Tick {
        guard old != new else { return .none }
        if new <= 0 || new >= 1 { return .end }
        return Int(old * steps) == Int(new * steps) ? .none : .step
    }
}
