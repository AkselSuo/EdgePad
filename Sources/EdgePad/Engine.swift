import AppKit
import EdgePadCore
import ServiceManagement

/// Finger positions in millimetres. Separate from the engine and the toolbar's model so that a
/// moving finger redraws only what follows it.
final class LiveFingers: ObservableObject {
    @Published var points: [CGPoint] = []
}

/// Every touch and its size, updated only while settings are open.
final class LiveTouches: ObservableObject {
    struct Touch: Equatable { var finger: Finger, isPalm: Bool }
    @Published var all: [Touch] = []
}

/// Connects touches to gestures, gestures to actions, and holds the settings.
final class Engine: ObservableObject {
    @Published var config: Config { didSet { configChanged() } }
    @Published private(set) var trusted = AXIsProcessTrusted()
    @Published private(set) var padCount = 0
    @Published private(set) var padSize = CGSize(width: 156, height: 96)
    let liveTouches = LiveTouches()
    @Published private(set) var launchesAtLogin = SMAppService.mainApp.status == .enabled

    let pointer = Pointer()
    let hud = HUD()
    let toolbar = Toolbar()
    /// Nil when this Mac has no keyboard backlight.
    let keyboard = KeyboardLight.shared
    private let screenshots = ScreenshotPanel(library: ScreenshotLibrary())
    private let typingPause = 0.5

    // Shared with the trackpad and event threads.
    private let lock = NSLock()
    private var liveConfig: Config
    private var recognizers: [UnsafeMutableRawPointer: GestureRecognizer] = [:]
    private var lastFrame = 0.0
    private var sharesFingers = false

    // Main thread only.
    private var slideLevel: Double?
    private var slideStart: Double?
    private var watchdog: Timer?
    private var permissionTimer: Timer?
    private var hardwarePort: IONotificationPortRef?
    private var restart: DispatchWorkItem?

    private static let configKey = "config"

    private let savesConfig: Bool

    /// - Parameter savesConfig: false starts from the defaults and leaves saved settings alone.
    init(savesConfig: Bool = true) {
        self.savesConfig = savesConfig
        let saved = !savesConfig ? nil : UserDefaults.standard.data(forKey: Self.configKey)
            .flatMap { try? JSONDecoder().decode(Config.self, from: $0) }
        config = saved ?? Config()
        liveConfig = saved ?? Config()
    }

    private func configChanged() {
        lock.withLock { liveConfig = config }
        if !config.enabled { cancelGestures() }
        if config.display != .toolbar { toolbar.vanish() }
        if !config.keyboardLight { keyboard?.restoreNow() }
        if savesConfig { screenshots.library.setCollecting(config.collectsScreenshots) }
        if savesConfig, let data = try? JSONEncoder().encode(config) { UserDefaults.standard.set(data, forKey: Self.configKey) }
    }

    // MARK: Running

    func start() {
        Multitouch.shared.onFrame = { [weak self] pad, fingers in self?.handle(pad, fingers) }
        pointer.onPress = { [weak self] in self?.cancelGestures() }
        screenshots.library.setCollecting(config.collectsScreenshots)
        restartPads()
        watchHardware()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.scheduleRestart() }

        checkPermission()
        permissionTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            self?.checkPermission()
        }
    }

    func stop() {
        Multitouch.shared.stop()
        pointer.release()
        pointer.removeTap()
        keyboard?.restoreNow()
    }

    private func restartPads() {
        cancelGestures()
        lock.withLock { recognizers = [:] }
        Multitouch.shared.start()
        padCount = Multitouch.shared.padCount
    }

    private func scheduleRestart() {
        restart?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.restartPads() }
        restart = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// Picks up a Magic Trackpad when it connects or disconnects.
    private func watchHardware() {
        guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return }
        hardwarePort = port
        IONotificationPortSetDispatchQueue(port, .main)
        let context = Unmanaged.passUnretained(self).toOpaque()
        for kind in [kIOFirstMatchNotification, kIOTerminatedNotification] {
            var iterator: io_iterator_t = 0
            let callback: IOServiceMatchingCallback = { context, iterator in
                Engine.drain(iterator)
                Unmanaged<Engine>.fromOpaque(context!).takeUnretainedValue().scheduleRestart()
            }
            IOServiceAddMatchingNotification(
                port, kind, IOServiceMatching("AppleMultitouchDevice"), callback, context, &iterator)
            Self.drain(iterator) // arms the notification
        }
    }

    private static func drain(_ iterator: io_iterator_t) {
        while case let service = IOIteratorNext(iterator), service != 0 { IOObjectRelease(service) }
    }

    // MARK: Permission

    private func checkPermission() {
        let now = AXIsProcessTrusted()
        if now != trusted { trusted = now }
        if now { pointer.installTap() } else if pointer.hasTap { pointer.removeTap() }
    }

    func askForPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    func setLaunchesAtLogin(_ on: Bool) {
        do { on ? try SMAppService.mainApp.register() : try SMAppService.mainApp.unregister() } catch { NSSound.beep() }
        launchesAtLogin = SMAppService.mainApp.status == .enabled
    }

    func shareFingers(_ on: Bool) {
        lock.withLock { sharesFingers = on }
        if !on { liveTouches.all = [] }
    }

    // MARK: Gestures

    /// Runs on the trackpad thread.
    func handle(_ pad: Multitouch.Pad, _ fingers: [Finger], time: Double = Pointer.now) {
        let (events, held, palms, shares, showsToolbar) = lock.withLock { () -> ([GestureEvent], Int?, Set<Int>, Bool, Bool) in
            lastFrame = Pointer.now
            let config = liveConfig
            guard config.enabled else { return ([], nil, [], sharesFingers, false) }
            var recognizer = recognizers[pad.device] ?? GestureRecognizer()
            let events = recognizer.process(
                fingers: fingers, time: time,
                layout: config.layout(width: pad.width, height: pad.height),
                palmLimit: config.palmLimit,
                isActive: config.active,
                blocked: { [typingPause] in
                    CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < typingPause
                })
            recognizers[pad.device] = recognizer
            return (events, recognizer.held, recognizer.palms, sharesFingers, config.display == .toolbar)
        }
        // Only a quick tap can also click. Armed here, not on the main thread, because the click can follow within milliseconds.
        if events.contains(where: { if case .tapped = $0 { true } else { false } }) { pointer.zoneTapped() }
        if held != nil { pointer.keepStill() }
        if !events.isEmpty { DispatchQueue.main.async { self.perform(events, on: pad) } }
        if showsToolbar, let held, let finger = fingers.first(where: { $0.id == held }) {
            DispatchQueue.main.async {
                self.toolbar.track(CGPoint(x: finger.x, y: finger.y), padSize: CGSize(width: pad.width, height: pad.height))
            }
        }
        if shares {
            let touches = fingers.map { LiveTouches.Touch(finger: $0, isPalm: palms.contains($0.id)) }
            DispatchQueue.main.async {
                let size = CGSize(width: pad.width, height: pad.height)
                if self.padSize != size { self.padSize = size }
                if self.liveTouches.all != touches { self.liveTouches.all = touches }
            }
        }
    }

    private func cancelGestures() {
        let events = lock.withLock {
            recognizers.keys.flatMap { key in
                recognizers[key]!.isHolding ? recognizers[key]!.cancel(fingersDown: true) : []
            }
        }
        if !events.isEmpty { DispatchQueue.main.async { self.perform(events, on: nil) } }
    }

    private func perform(_ events: [GestureEvent], on pad: Multitouch.Pad?) {
        for event in events {
            switch event {
            case let .grabbed(index):
                pointer.hold()
                startWatchdog()
                if config.display == .toolbar, let index { toolbar.rest(on: index, config: config) }
            case .released:
                watchdog?.invalidate()
                pointer.release()
                toolbar.end()
            case let .choosing(index):
                if index != nil { play(.light, on: pad) }
                if config.display == .toolbar { toolbar.choose(index) }
                if config.display == .messages, let index, config.top.indices.contains(index) {
                    let action = config.top[index]
                    hud.show(Feedback(symbol: action.kind.symbol, text: action.title), at: .section(index, of: config.top.count, config.toolbarEdge))
                }
            case let .tapped(index), let .chosen(index):
                guard config.top.indices.contains(index) else { continue }
                play(.medium, on: pad)
                if config.top[index].kind == .recentScreenshots { screenshots.toggle() }
                if config.keyboardLight { keyboard?.pulse() }
                let takesPicture = [.screenshotArea, .screenshotScreen, .screenshotTools].contains(config.top[index].kind)
                if takesPicture { toolbar.vanish() }
                let feedback = config.top[index].run()
                if config.display == .toolbar, feedback != nil || !takesPicture {
                    toolbar.press(index, feedback)
                } else {
                    show(feedback, at: .section(index, of: config.top.count, config.toolbarEdge))
                }
            case let .slideBegan(side):
                toolbar.hide()
                let action = config.slide(for: side)
                slideLevel = action.level
                slideStart = slideLevel
                if let level = slideLevel {
                    play(.light, on: pad)
                    show(action.feedback(level), at: .side(side))
                    // Not when the slide sets the keyboard itself: the pulse would undo it.
                    if config.keyboardLight, action != .keyboardBrightness { keyboard?.follow(level) }
                } else {
                    let failed = Feedback(symbol: "exclamationmark.triangle.fill", text: "Not adjustable")
                    show(failed, at: .section(side == .left ? 0 : 1, of: 2, .top))
                }
            case let .slid(side, delta):
                guard let old = slideLevel else { continue }
                let action = config.slide(for: side)
                let new = Level.adjusted(old, by: delta, sensitivity: config.sensitivity)
                guard new != old, action.set(new) else { continue }
                slideLevel = new
                let tick = Level.tick(from: old, to: new)
                if config.keyboardLight, action != .keyboardBrightness, tick != .none { keyboard?.follow(new) }
                switch tick {
                case .none: break
                case .step: play(.light, on: pad)
                case .end: play(.strong, on: pad)
                }
                show(action.feedback(new), at: .side(side))
            case let .slideUndone(side):
                if let slideStart, slideStart != slideLevel { _ = config.slide(for: side).set(slideStart) }
                hud.vanish()
                slideLevel = nil
                keyboard?.restore(after: 0)
            case .slideEnded:
                slideLevel = nil
                keyboard?.restore(after: 0.3)
            }
        }
    }

    /// Lets go of the pointer if the trackpad goes silent in the middle of a gesture.
    private func startWatchdog() {
        watchdog?.invalidate()
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            guard let self, Pointer.now - lock.withLock({ self.lastFrame }) > 1 else { return }
            cancelGestures()
        }
    }

    private func play(_ haptic: Multitouch.Haptic, on pad: Multitouch.Pad?) {
        if config.haptics, let pad { Multitouch.shared.play(haptic, on: pad) }
    }

    private func show(_ feedback: Feedback?, at place: HUD.Place) {
        if let feedback, config.display != .none { hud.show(feedback, at: place) }
    }
}
