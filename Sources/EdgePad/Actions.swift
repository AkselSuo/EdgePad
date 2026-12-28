import AppKit
import EdgePadCore

/// What an action did, for the on-screen message.
struct Feedback: Equatable {
    var symbol: String
    var text: String
    var level: Double?
}

extension SlideAction {
    var title: String {
        switch self {
        case .none: "Nothing"
        case .volume: "Volume"
        case .brightness: "Screen brightness"
        case .micLevel: "Microphone level"
        case .keyboardBrightness: "Keyboard brightness"
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.dashed"
        case .volume: "speaker.wave.2.fill"
        case .brightness: "sun.max.fill"
        case .micLevel: "mic.fill"
        case .keyboardBrightness: "light.max"
        }
    }

    var level: Double? {
        switch self {
        case .none: nil
        case .volume: Audio.isMuted(.output) ? 0 : Audio.level(.output)
        case .brightness: Brightness.level
        case .micLevel: Audio.isMuted(.input) ? 0 : Audio.level(.input)
        case .keyboardBrightness: KeyboardLight.shared?.chosen
        }
    }

    func set(_ level: Double) -> Bool {
        switch self {
        case .none: return false
        case .brightness: return Brightness.set(level)
        case .keyboardBrightness: return KeyboardLight.shared?.keep(level) ?? false
        case .volume, .micLevel:
            let direction: Audio.Direction = self == .volume ? .output : .input
            guard Audio.setLevel(level, direction) else { return false }
            // Turning the level up also unmutes, like the keyboard keys.
            if level > 0, Audio.isMuted(direction) { Audio.setMuted(false, direction) }
            return true
        }
    }

    func feedback(_ level: Double) -> Feedback {
        let symbol = switch self {
        case .volume: level == 0 ? "speaker.slash.fill" : level < 0.5 ? "speaker.wave.1.fill" : "speaker.wave.3.fill"
        case .micLevel: level == 0 ? "mic.slash.fill" : "mic.fill"
        case .brightness: level < 0.5 ? "sun.min.fill" : "sun.max.fill"
        case .keyboardBrightness: level < 0.5 ? "light.min" : "light.max"
        case .none: self.symbol
        }
        return Feedback(symbol: symbol, text: "\(Int((level * 100).rounded()))", level: level)
    }
}

extension TapAction.Kind {
    var title: String {
        switch self {
        case .none: "Nothing"
        case .muteSound: "Mute sound"
        case .muteMic: "Mute microphone"
        case .muteAll: "Mute sound and microphone"
        case .playPause: "Play or pause"
        case .nextTrack: "Next track"
        case .previousTrack: "Previous track"
        case .screenshotArea: "Screenshot of an area"
        case .screenshotScreen: "Screenshot of the screen"
        case .screenshotTools: "Screenshot and recording tools"
        case .recentScreenshots: "Recent screenshots"
        case .missionControl: "Mission Control"
        case .showDesktop: "Show desktop"
        case .lockScreen: "Lock screen"
        case .displaySleep: "Turn display off"
        case .openApp: "Open an app"
        case .runShortcut: "Run a shortcut"
        }
    }

    var symbol: String {
        switch self {
        case .none: "circle.dashed"
        case .muteSound: "speaker.slash.fill"
        case .muteMic: "mic.slash.fill"
        case .muteAll: "bell.slash.fill"
        case .playPause: "playpause.fill"
        case .nextTrack: "forward.fill"
        case .previousTrack: "backward.fill"
        case .screenshotArea: "rectangle.dashed"
        case .screenshotScreen: "camera.fill"
        case .screenshotTools: "record.circle"
        case .recentScreenshots: "photo.on.rectangle.angled"
        case .missionControl: "rectangle.3.group.fill"
        case .showDesktop: "menubar.dock.rectangle"
        case .lockScreen: "lock.fill"
        case .displaySleep: "moon.fill"
        case .openApp: "app.fill"
        case .runShortcut: "square.stack.3d.up.fill"
        }
    }

    /// These press keys on the user's behalf, which macOS allows only with Accessibility.
    var needsAccessibility: Bool {
        switch self {
        case .playPause, .nextTrack, .previousTrack, .screenshotArea, .screenshotScreen, .lockScreen: true
        default: false
        }
    }
}

extension TapAction {
    var title: String {
        switch kind {
        case .openApp where !value.isEmpty:
            FileManager.default.displayName(atPath: value).replacingOccurrences(of: ".app", with: "")
        case .runShortcut where !value.isEmpty: value
        default: kind.title
        }
    }

    /// Runs the action. Returns nil when what happens is visible by itself.
    func run() -> Feedback? {
        if kind.needsAccessibility, !AXIsProcessTrusted() {
            return Feedback(symbol: "hand.raised.fill", text: "Allow EdgePad in Accessibility")
        }
        switch kind {
        case .none, .recentScreenshots: return nil // the engine opens the screenshots
        case .muteSound: return Self.toggleMute([.output])
        case .muteMic: return Self.toggleMute([.input])
        case .muteAll: return Self.toggleMute([.output, .input])
        case .playPause: Keys.media(16); return Feedback(symbol: kind.symbol, text: "Play or pause")
        case .nextTrack: Keys.media(17); return Feedback(symbol: kind.symbol, text: "Next track")
        case .previousTrack: Keys.media(18); return Feedback(symbol: kind.symbol, text: "Previous track")
        // Uses the keyboard shortcut, so screenshots go wherever yours normally go.
        case .screenshotArea: if !Keys.systemShortcut([30, 31]) { Self.open("/System/Applications/Utilities/Screenshot.app") }
        case .screenshotScreen: if !Keys.systemShortcut([28, 29]) { Self.open("/System/Applications/Utilities/Screenshot.app") }
        case .screenshotTools: Self.open("/System/Applications/Utilities/Screenshot.app")
        case .missionControl: Self.open("/System/Applications/Mission Control.app")
        case .showDesktop: Self.open("/System/Applications/Mission Control.app", arguments: ["1"])
        case .lockScreen: Keys.press(12, [.maskControl, .maskCommand]) // Control Command Q
        case .displaySleep: Self.launch("/usr/bin/pmset", ["displaysleepnow"])
        case .openApp: Self.open(value)
        case .runShortcut:
            Self.launch("/usr/bin/shortcuts", ["run", value])
            return Feedback(symbol: kind.symbol, text: value)
        }
        return nil
    }

    /// With several devices, mutes all unless all are muted already.
    private static func toggleMute(_ directions: [Audio.Direction]) -> Feedback {
        let mute = !directions.allSatisfy(Audio.isMuted)
        let worked = directions.map { Audio.setMuted(mute, $0) }.contains(true)
        let mic = directions == [.input]
        guard worked else {
            return Feedback(symbol: "exclamationmark.triangle.fill", text: "This device can't be muted")
        }
        let name = directions.count > 1 ? "Sound and mic" : mic ? "Microphone" : "Sound"
        let symbol = mic ? (mute ? "mic.slash.fill" : "mic.fill") : (mute ? "speaker.slash.fill" : "speaker.wave.2.fill")
        return Feedback(symbol: symbol, text: "\(name) \(mute ? "off" : "on")")
    }

    private static func open(_ path: String, arguments: [String] = []) {
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.arguments = arguments
        NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: path), configuration: configuration)
    }

    private static func launch(_ path: String, _ arguments: [String]) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        try? process.run()
    }
}

enum Keys {
    static func press(_ key: CGKeyCode, _ flags: CGEventFlags) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Presses a media key, the way the keyboard's own F7 to F9 do.
    static func media(_ key: Int) {
        for state in [0xA, 0xB] { // down, up
            NSEvent.otherEvent(
                with: .systemDefined, location: .zero, modifierFlags: .init(rawValue: UInt(state << 8)),
                timestamp: 0, windowNumber: 0, context: nil, subtype: 8,
                data1: key << 16 | state << 8, data2: -1
            )?.cgEvent?.post(tap: .cghidEventTap)
        }
    }

    struct Shortcut: Equatable { var key: CGKeyCode; var flags: CGEventFlags }

    // Apple's defaults, used when the user never changed the shortcut.
    private static let defaults: [Int: Shortcut] = [
        28: Shortcut(key: 20, flags: [.maskCommand, .maskShift]), // screen to file
        30: Shortcut(key: 21, flags: [.maskCommand, .maskShift]), // area to file
    ]

    /// The first of these system shortcuts that is turned on in System Settings.
    static func resolve(_ ids: [Int]) -> Shortcut? {
        let all = UserDefaults(suiteName: "com.apple.symbolichotkeys")?.dictionary(forKey: "AppleSymbolicHotKeys")
        for id in ids {
            guard let entry = all?["\(id)"] as? [String: Any] else {
                if let shortcut = defaults[id] { return shortcut }
                continue
            }
            guard (entry["enabled"] as? NSNumber)?.boolValue == true else { continue }
            guard let parameters = (entry["value"] as? [String: Any])?["parameters"] as? [NSNumber],
                  parameters.count >= 3, parameters[1].intValue < 0xFFFF
            else {
                if let shortcut = defaults[id] { return shortcut }
                continue
            }
            return Shortcut(
                key: CGKeyCode(parameters[1].intValue), flags: CGEventFlags(rawValue: parameters[2].uint64Value))
        }
        return nil
    }

    static func systemShortcut(_ ids: [Int]) -> Bool {
        guard let shortcut = resolve(ids) else { return false }
        press(shortcut.key, shortcut.flags)
        return true
    }
}
