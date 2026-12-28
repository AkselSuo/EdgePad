import Foundation

/// What EdgePad draws on the screen while you use an edge. Side edges show a level bar with both `messages` and `toolbar`.
public enum Display: String, Codable, CaseIterable, Sendable {
    case none, messages, toolbar
}

/// How the keyboard backlight answers a touch. Levels run from 0 to 1.
public enum KeyboardPulse {
    /// A bright keyboard dips and a dim one flares, so the pulse shows either way.
    /// Nil when the backlight is off: then it stays off.
    public static func peak(from level: Double) -> Double? {
        guard level > 0 else { return nil }
        return level > 0.5 ? level * 0.2 : min(level + 0.5, 1)
    }

    /// The backlight during a slide. It never goes fully dark, so the keys stay readable.
    public static func following(_ level: Double) -> Double { 0.08 + 0.92 * min(max(level, 0), 1) }
}
