import EdgePadCore
import Foundation
import ObjectiveC

/// The built-in keyboard's backlight, through the private CoreBrightness framework. It lights
/// all keys at once. A pulse is never saved, and the old level comes back after each touch. Only
/// `keep` changes the level for good, when a side edge is set to keyboard brightness.
/// Main thread only.
final class KeyboardLight {
    static let shared = KeyboardLight()

    private typealias Get = @convention(c) (NSObject, Selector, UInt64) -> Float
    private typealias Ask = @convention(c) (NSObject, Selector, UInt64) -> Bool
    private typealias Set = @convention(c) (NSObject, Selector, Float, Int32, Bool, UInt64) -> Bool

    private let client: NSObject
    private let keyboard: UInt64
    private var original: Double?
    private var giveBack: DispatchWorkItem?

    /// Nil on a Mac without a keyboard backlight, or if macOS no longer offers these calls.
    init?() {
        guard dlopen("/System/Library/PrivateFrameworks/CoreBrightness.framework/CoreBrightness", RTLD_NOW) != nil,
              let type = NSClassFromString("KeyboardBrightnessClient") as? NSObject.Type else { return nil }
        let client = type.init()
        let needed = ["copyKeyboardBacklightIDs", "isKeyboardBuiltIn:", "isBacklightSuppressedOnKeyboard:",
                      "brightnessForKeyboard:", "setBrightness:fadeSpeed:commit:forKeyboard:"]
        guard needed.allSatisfy({ client.responds(to: NSSelectorFromString($0)) }),
              let ids = client.perform(NSSelectorFromString("copyKeyboardBacklightIDs"))?
                  .takeRetainedValue() as? [NSNumber] else { return nil }
        self.client = client
        guard let id = ids.map(\.uint64Value).first(where: { id in
            let ask = NSSelectorFromString("isKeyboardBuiltIn:")
            return unsafeBitCast(client.method(for: ask), to: Ask.self)(client, ask, id)
        }) else { return nil }
        keyboard = id
    }

    var level: Double {
        let get = NSSelectorFromString("brightnessForKeyboard:")
        return Double(unsafeBitCast(client.method(for: get), to: Get.self)(client, get, keyboard))
    }

    /// In a bright room macOS turns the backlight off, and then there is nothing to pulse.
    private var isSuppressed: Bool {
        let ask = NSSelectorFromString("isBacklightSuppressedOnKeyboard:")
        return unsafeBitCast(client.method(for: ask), to: Ask.self)(client, ask, keyboard)
    }

    @discardableResult
    private func set(_ level: Double, fade: Int32, commit: Bool = false) -> Bool {
        let set = NSSelectorFromString("setBrightness:fadeSpeed:commit:forKeyboard:")
        return unsafeBitCast(client.method(for: set), to: Set.self)(client, set, Float(level), fade, commit, keyboard)
    }

    /// The level outside of a pulse.
    var chosen: Double { original ?? level }

    /// A level the user picked. It stays, so a waiting pulse has nothing to give back.
    @discardableResult
    func keep(_ level: Double) -> Bool {
        giveBack?.cancel()
        original = nil
        return set(level, fade: 80, commit: true)
    }

    /// Remembers the level to go back to. During a pulse that is still the level from before it.
    private func begin() -> Double? {
        giveBack?.cancel()
        if original == nil {
            let now = level
            guard now > 0, !isSuppressed else { return nil }
            original = now
        }
        return original
    }

    func pulse() {
        guard let peak = begin().flatMap(KeyboardPulse.peak) else { return }
        set(peak, fade: 50)
        restore(after: 0.14)
    }

    func follow(_ level: Double) {
        guard begin() != nil else { return }
        set(KeyboardPulse.following(level), fade: 80)
    }

    func restore(after delay: Double) {
        giveBack?.cancel()
        guard original != nil else { return }
        let work = DispatchWorkItem { [weak self] in self?.restoreNow() }
        giveBack = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    func restoreNow() {
        giveBack?.cancel()
        guard let original else { return }
        self.original = nil
        set(original, fade: 250)
    }
}
