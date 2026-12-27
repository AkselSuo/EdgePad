import AudioToolbox
import CoreAudio
import Foundation

/// Volume and mute for the current default speaker and microphone.
enum Audio {
    enum Direction: String {
        case output, input
        var selector: AudioObjectPropertySelector {
            self == .output ? kAudioHardwarePropertyDefaultOutputDevice : kAudioHardwarePropertyDefaultInputDevice
        }
        var scope: AudioObjectPropertyScope {
            self == .output ? kAudioObjectPropertyScopeOutput : kAudioObjectPropertyScopeInput
        }
    }

    private static func device(_ direction: Direction) -> AudioObjectID? {
        var address = AudioObjectPropertyAddress(
            mSelector: direction.selector, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        var id = AudioObjectID(kAudioObjectUnknown)
        var size = UInt32(MemoryLayout<AudioObjectID>.size)
        let status = AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id)
        return status == noErr && id != kAudioObjectUnknown ? id : nil
    }

    private static func get<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ direction: Direction, initial: T) -> T? {
        guard let device = device(direction) else { return nil }
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: direction.scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(device, &address) else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(device, &address, 0, nil, &size, &value) == noErr ? value : nil
    }

    private static func set<T: BitwiseCopyable>(_ selector: AudioObjectPropertySelector, _ direction: Direction, to value: T) -> Bool {
        guard let device = device(direction) else { return false }
        var address = AudioObjectPropertyAddress(
            mSelector: selector, mScope: direction.scope, mElement: kAudioObjectPropertyElementMain)
        var settable: DarwinBoolean = false
        guard AudioObjectHasProperty(device, &address),
              AudioObjectIsPropertySettable(device, &address, &settable) == noErr, settable.boolValue
        else { return false }
        var value = value
        return AudioObjectSetPropertyData(device, &address, 0, nil, UInt32(MemoryLayout<T>.size), &value) == noErr
    }

    static func level(_ direction: Direction) -> Double? {
        get(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, direction, initial: Float32(0)).map(Double.init)
    }

    @discardableResult
    static func setLevel(_ level: Double, _ direction: Direction) -> Bool {
        set(kAudioHardwareServiceDeviceProperty_VirtualMainVolume, direction, to: Float32(level))
    }

    /// Whether the device is silent, by its mute switch or because it is turned down to zero.
    static func isMuted(_ direction: Direction) -> Bool {
        if get(kAudioDevicePropertyMute, direction, initial: UInt32(0)) == 1 { return true }
        return level(direction) == 0
    }

    /// Devices without a mute switch are turned down to zero, and back to where they were.
    @discardableResult
    static func setMuted(_ muted: Bool, _ direction: Direction) -> Bool {
        let key = "levelBeforeMute.\(direction.rawValue)"
        let hasSwitch = set(kAudioDevicePropertyMute, direction, to: UInt32(muted ? 1 : 0))
        if muted {
            if hasSwitch { return true }
            guard let level = level(direction) else { return false }
            if level > 0 { UserDefaults.standard.set(level, forKey: key) }
            return setLevel(0, direction)
        }
        if level(direction) == 0 {
            let saved = UserDefaults.standard.double(forKey: key)
            return setLevel(saved > 0 ? saved : 0.5, direction)
        }
        return hasSwitch
    }
}
