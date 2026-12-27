import Foundation

public struct Finger: Equatable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    public init(id: Int, x: Double, y: Double) { self.id = id; self.x = x; self.y = y }
}

public enum GestureEvent: Equatable, Sendable {
    /// A finger landed in a zone: hold the pointer still until `released`.
    case grabbed
    case released
    case tapped(Int)
    case slideBegan(Side)
    /// Movement since the last event as a fraction of the pad height. Up is positive.
    case slid(Side, Double)
    case slideEnded(Side)
}

/// Turns trackpad frames into zone gestures. Only a single finger that lands in a zone
/// counts, so ordinary pointing and two-finger scrolling are left alone.
public struct GestureRecognizer: Sendable {
    public static let tapMaxDuration = 0.35
    public static let moveThreshold = 2.5 // mm

    private enum State: Sendable {
        case idle
        case pending(start: Finger, time: Double, hit: Hit)
        case sliding(id: Int, side: Side, lastY: Double)
        case ignoring
    }

    private var state = State.idle

    public init() {}

    public var isHolding: Bool {
        switch state {
        case .pending, .sliding: true
        case .idle, .ignoring: false
        }
    }

    /// - Parameters:
    ///   - fingers: every finger touching the pad in this frame.
    ///   - isActive: whether a top section or a side has an action assigned.
    ///   - blocked: asked when a finger lands; true ignores it (for example while typing).
    public mutating func process(
        fingers: [Finger],
        time: Double,
        layout: PadLayout,
        isActive: (Hit) -> Hit? = { $0 },
        blocked: () -> Bool = { false }
    ) -> [GestureEvent] {
        switch state {
        case .idle:
            guard let finger = fingers.first else { return [] }
            guard fingers.count == 1,
                  let hit = layout.hit(x: finger.x, y: finger.y).flatMap(isActive),
                  !blocked()
            else {
                state = .ignoring
                return []
            }
            state = .pending(start: finger, time: time, hit: hit)
            return [.grabbed]

        case let .pending(start, began, hit):
            guard !fingers.isEmpty else {
                state = .idle
                if let top = hit.top, time - began <= Self.tapMaxDuration { return [.tapped(top), .released] }
                return [.released]
            }
            guard fingers.count == 1, let finger = fingers.first, finger.id == start.id else {
                return cancel(fingersDown: true)
            }
            let dx = finger.x - start.x, dy = finger.y - start.y
            guard (dx * dx + dy * dy).squareRoot() >= Self.moveThreshold else { return [] }
            guard let side = hit.side, abs(dy) > abs(dx) * 1.5 else { return cancel(fingersDown: true) }
            // Counting starts here, so the value does not jump by the threshold distance.
            state = .sliding(id: finger.id, side: side, lastY: finger.y)
            return [.slideBegan(side)]

        case let .sliding(id, side, lastY):
            guard fingers.count == 1, let finger = fingers.first, finger.id == id else {
                return cancel(fingersDown: !fingers.isEmpty)
            }
            guard finger.y != lastY else { return [] }
            state = .sliding(id: id, side: side, lastY: finger.y)
            return [.slid(side, (finger.y - lastY) / layout.height)]

        case .ignoring:
            if fingers.isEmpty { state = .idle }
            return []
        }
    }

    /// Drops the current gesture and ignores the fingers until they lift.
    public mutating func cancel(fingersDown: Bool) -> [GestureEvent] {
        defer { state = fingersDown ? .ignoring : .idle }
        switch state {
        case .pending: return [.released]
        case let .sliding(_, side, _): return [.slideEnded(side), .released]
        case .idle, .ignoring: return []
        }
    }
}
