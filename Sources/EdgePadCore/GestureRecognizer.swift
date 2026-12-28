import Foundation

public struct Finger: Equatable, Sendable {
    public var id: Int
    public var x: Double
    public var y: Double
    /// The longest side of the touch in mm. 0 when unknown.
    public var size: Double
    public init(id: Int, x: Double, y: Double, size: Double = 0) { self.id = id; self.x = x; self.y = y; self.size = size }
}

public enum GestureEvent: Equatable, Sendable {
    /// A finger landed in a zone: hold the pointer still until `released`.
    /// Carries the top section it is on, if any.
    case grabbed(Int?)
    case released
    /// A quick tap on a top section. macOS may turn it into a click as well.
    case tapped(Int)
    /// The finger moves along the toolbar and is on this section, or on none.
    case choosing(Int?)
    /// The finger lifted from this section after resting or moving along the toolbar.
    case chosen(Int)
    case slideBegan(Side)
    /// Movement since the last event as a fraction of the pad height. Up is positive.
    case slid(Side, Double)
    case slideEnded(Side)
    /// The slide turned out to be a palm, so what it changed has to go back.
    case slideUndone(Side)
}

/// Turns trackpad frames into zone gestures. Only a single finger that lands in a zone
/// counts, so ordinary pointing and two-finger scrolling are left alone. Palms are left out
/// completely: they start nothing, and a finger still works while one rests on the pad.
public struct GestureRecognizer: Sendable {
    public static let tapMaxDuration = 0.35
    public static let moveThreshold = 2.5 // mm
    /// A faster sideways swipe is someone moving the pointer, not choosing a section.
    public static let chooseMinDuration = 0.2
    /// A palm lands small and grows within moments. A slide older than this is a finger, however flat it gets.
    public static let palmWindow = 0.5
    /// A palm can touch in several places. Small touches this close to it are part of it.
    public static let palmReach = 30.0 // mm

    private enum State: Sendable {
        case idle
        case pending(start: Finger, time: Double, hit: Hit)
        case choosing(id: Int, began: Double, section: Int?)
        case sliding(id: Int, side: Side, lastY: Double, began: Double)
        case ignoring
    }

    private var state = State.idle
    /// Touches that are or were as big as a palm. They stay here until they lift.
    public private(set) var palms: Set<Int> = []

    public init() {}

    public var isHolding: Bool { held != nil }

    /// The finger that is using a zone.
    public var held: Int? {
        switch state {
        case let .pending(start, _, _): start.id
        case let .choosing(id, _, _), let .sliding(id, _, _, _): id
        case .idle, .ignoring: nil
        }
    }

    /// - Parameters:
    ///   - fingers: every finger touching the pad in this frame.
    ///   - palmLimit: touches at least this wide, in mm, are palms.
    ///   - isActive: whether a top section or a side has an action assigned.
    ///   - blocked: true ignores the finger, for example while typing. Asked until a slide begins,
    ///     so a hand resting on the toolbar does nothing when it lifts.
    public mutating func process(
        fingers: [Finger],
        time: Double,
        layout: PadLayout,
        palmLimit: Double? = nil,
        isActive: (Hit) -> Hit? = { $0 },
        blocked: () -> Bool = { false }
    ) -> [GestureEvent] {
        findPalms(among: fingers, time: time, limit: palmLimit)
        let all = fingers, fingers = fingers.filter { !palms.contains($0.id) }
        if let held, palms.contains(held) {
            defer { state = fingers.isEmpty ? .idle : .ignoring }
            if case let .sliding(_, side, _, _) = state { return [.slideUndone(side), .released] }
            return [.released]
        }

        switch state {
        case .idle:
            guard let finger = fingers.first else { return [] }
            guard fingers.count == 1,
                  let hit = layout.hit(x: finger.x, y: finger.y).flatMap(isActive),
                  !all.contains(where: { palms.contains($0.id) && hypot($0.x - finger.x, $0.y - finger.y) < Self.palmReach }),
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
                state = .sliding(id: finger.id, side: side, lastY: finger.y, began: began)
                return [.slideBegan(side)]
            }
            // Moving from the toolbar into the pad is ordinary pointing.
            let inward = layout.toolbarEdge == .top ? -dy : dy
            guard let top = hit.top, inward < abs(dx) else { return cancel(fingersDown: true) }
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

        case let .sliding(id, side, lastY, began):
            guard fingers.count == 1, let finger = fingers.first, finger.id == id else {
                return cancel(fingersDown: !fingers.isEmpty)
            }
            guard finger.y != lastY else { return [] }
            state = .sliding(id: id, side: side, lastY: finger.y, began: began)
            return [.slid(side, (finger.y - lastY) / layout.height)]

        case .ignoring:
            if fingers.isEmpty { state = .idle }
            return []
        }
    }

    private mutating func findPalms(among fingers: [Finger], time: Double, limit: Double?) {
        palms.formIntersection(fingers.map(\.id))
        guard let limit else { return palms = [] }
        var settled: Int?
        if case let .sliding(id, _, _, began) = state, time - began > Self.palmWindow { settled = id }
        for finger in fingers where finger.size >= limit && finger.id != settled { palms.insert(finger.id) }
    }

    private func section(under finger: Finger, current: Int?, layout: PadLayout, isActive: (Hit) -> Hit?) -> Int? {
        layout.section(x: finger.x, y: finger.y, current: current).flatMap { isActive(Hit(top: $0))?.top }
    }

    /// Drops the current gesture and ignores the fingers until they lift.
    public mutating func cancel(fingersDown: Bool) -> [GestureEvent] {
        defer { state = fingersDown ? .ignoring : .idle }
        switch state {
        case .pending, .choosing: return [.released]
        case let .sliding(_, side, _, _): return [.slideEnded(side), .released]
        case .idle, .ignoring: return []
        }
    }
}
