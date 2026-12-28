import Foundation

public struct Finger: Equatable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    public init(id: Int, x: Double, y: Double) { self.id = id; self.x = x; self.y = y }
}

public enum GestureEvent: Equatable, Sendable {
    /// A finger landed in a zone: hold the pointer still until `released`.
    /// Carries the top section it is on, if any.
    case grabbed(Int?)
    case released
    /// A quick tap on a top section. macOS may turn it into a click as well.
    case tapped(Int)
    /// The finger moves along the top edge and is on this section, or on none.
    case choosing(Int?)
    /// The finger lifted from this section after resting or moving along the top edge.
    case chosen(Int)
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
    /// A faster sideways swipe is someone moving the pointer, not choosing a section.
    public static let chooseMinDuration = 0.2

    private enum State: Sendable {
        case idle
        case pending(start: Finger, time: Double, hit: Hit)
        case choosing(id: Int, began: Double, section: Int?)
        case sliding(id: Int, side: Side, lastY: Double)
        case ignoring
    }

    private var state = State.idle

    public init() {}

    public var isHolding: Bool {
        switch state {
        case .pending, .choosing, .sliding: true
        case .idle, .ignoring: false
        }
    }

    /// - Parameters:
    ///   - fingers: every finger touching the pad in this frame.
    ///   - isActive: whether a top section or a side has an action assigned.
    ///   - blocked: true ignores the finger, for example while typing. Asked until a slide begins,
    ///     so a hand resting on the top edge does nothing when it lifts.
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
            return [.grabbed(hit.top)]

        case let .pending(start, began, hit):
            guard !blocked() else { return cancel(fingersDown: !fingers.isEmpty) }
            guard !fingers.isEmpty else {
                state = .idle
                guard let top = hit.top else { return [.released] }
                return [time - began <= Self.tapMaxDuration ? .tapped(top) : .chosen(top), .released]
            }
            guard fingers.count == 1, let finger = fingers.first, finger.id == start.id else {
                return cancel(fingersDown: true)
            }
            let dx = finger.x - start.x, dy = finger.y - start.y
            guard (dx * dx + dy * dy).squareRoot() >= Self.moveThreshold else { return [] }
            if let side = hit.side, abs(dy) > abs(dx) * 1.5 {
                // Counting starts here, so the value does not jump by the threshold distance.
                state = .sliding(id: finger.id, side: side, lastY: finger.y)
                return [.slideBegan(side)]
            }
            // Moving down from the top edge is ordinary pointing.
            guard let top = hit.top, -dy < abs(dx) else { return cancel(fingersDown: true) }
            let section = section(under: finger, current: top, layout: layout, isActive: isActive)
            state = .choosing(id: finger.id, began: began, section: section)
            return [.choosing(section)]

        case let .choosing(id, began, section):
            guard !blocked() else { return cancel(fingersDown: !fingers.isEmpty) }
            guard !fingers.isEmpty else {
                state = .idle
                guard let section, time - began >= Self.chooseMinDuration else { return [.released] }
                return [.chosen(section), .released]
            }
            guard fingers.count == 1, let finger = fingers.first, finger.id == id else {
                return cancel(fingersDown: true)
            }
            let now = self.section(under: finger, current: section, layout: layout, isActive: isActive)
            guard now != section else { return [] }
            state = .choosing(id: id, began: began, section: now)
            return [.choosing(now)]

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

    private func section(under finger: Finger, current: Int?, layout: PadLayout, isActive: (Hit) -> Hit?) -> Int? {
        layout.section(x: finger.x, y: finger.y, current: current).flatMap { isActive(Hit(top: $0))?.top }
    }

    /// Drops the current gesture and ignores the fingers until they lift.
    public mutating func cancel(fingersDown: Bool) -> [GestureEvent] {
        defer { state = fingersDown ? .ignoring : .idle }
        switch state {
        case .pending, .choosing: return [.released]
        case let .sliding(_, side, _): return [.slideEnded(side), .released]
        case .idle, .ignoring: return []
        }
    }
}
