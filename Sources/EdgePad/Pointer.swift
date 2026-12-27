import AppKit
import EdgePadCore

/// Keeps the pointer still during a zone gesture and swallows the click that "Tap to click"
/// makes. Holding the pointer works without permission, swallowing clicks needs Accessibility.
final class Pointer {
    private let lock = NSLock()
    private var clicks = ClickGuard()
    private var anchor: CGPoint?
    private var clickTap: CFMachPort?
    private var moveTap: CFMachPort?
    private var tapThread: CFRunLoop?

    /// Called when the trackpad is physically pressed, on the event thread.
    var onPress: (() -> Void)?

    static var now: Double { ProcessInfo.processInfo.systemUptime }

    var hasTap: Bool { lock.withLock { clickTap != nil } }

    func hold() {
        guard let location = CGEvent(source: nil)?.location else { return }
        let tap = lock.withLock { anchor = location; return moveTap }
        CGAssociateMouseAndMouseCursorPosition(0)
        if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
    }

    /// Puts the pointer back if it drifted.
    func keepStill() {
        guard let anchor = lock.withLock({ anchor }), let location = CGEvent(source: nil)?.location else { return }
        if abs(location.x - anchor.x) > 0.5 || abs(location.y - anchor.y) > 0.5 { CGWarpMouseCursorPosition(anchor) }
    }

    func release() {
        let tap: CFMachPort?? = lock.withLock {
            guard anchor != nil else { return nil }
            anchor = nil
            return .some(moveTap)
        }
        guard let tap else { return }
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        CGAssociateMouseAndMouseCursorPosition(1)
    }

    func zoneTapped() { lock.withLock { clicks.zoneTapped(at: Self.now) } }

    func installTap() {
        guard !hasTap else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        let callback: CGEventTapCallBack = { _, type, event, context in
            Unmanaged<Pointer>.fromOpaque(context!).takeUnretainedValue().handle(type, event)
        }
        func make(_ types: [CGEventType]) -> CFMachPort? {
            CGEvent.tapCreate(
                tap: .cghidEventTap, place: .headInsertEventTap, options: .defaultTap,
                eventsOfInterest: types.reduce(0) { $0 | 1 << CGEventMask($1.rawValue) },
                callback: callback, userInfo: context)
        }
        guard let click = make([.leftMouseDown, .leftMouseUp]), let move = make([.mouseMoved]) else { return }
        // Only listens to movement while a zone is held, so normal pointing costs nothing.
        CGEvent.tapEnable(tap: move, enable: false)
        lock.withLock { clickTap = click; moveTap = move }

        let thread = Thread { [weak self] in
            let loop = CFRunLoopGetCurrent()
            for tap in [click, move] {
                CFRunLoopAddSource(loop, CFMachPortCreateRunLoopSource(nil, tap, 0), .commonModes)
            }
            self?.lock.withLock { self?.tapThread = loop }
            CFRunLoopRun()
        }
        thread.name = "EdgePad events"
        thread.qualityOfService = .userInteractive
        thread.start()
    }

    /// Must run when Accessibility is turned off: a tap without permission can block input.
    func removeTap() {
        let (taps, loop) = lock.withLock {
            defer { clickTap = nil; moveTap = nil; tapThread = nil }
            return ([clickTap, moveTap].compactMap { $0 }, tapThread)
        }
        for tap in taps {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let loop { CFRunLoopStop(loop) }
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .leftMouseDown:
            if lock.withLock({ clicks.shouldSwallowDown(at: Self.now) }) { return nil }
            onPress?()
        case .leftMouseUp:
            if lock.withLock({ clicks.shouldSwallowUp() }) { return nil }
        case .mouseMoved:
            if lock.withLock({ anchor != nil }) { return nil }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            let (click, move, held) = lock.withLock { (clickTap, moveTap, anchor != nil) }
            if let click { CGEvent.tapEnable(tap: click, enable: true) }
            if let move, held { CGEvent.tapEnable(tap: move, enable: true) }
        default: break
        }
        return pass
    }
}
