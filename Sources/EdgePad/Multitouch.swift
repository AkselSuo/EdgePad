import EdgePadCore
import Foundation

/// Raw touches from Apple's private MultitouchSupport framework. There is no public API for
/// where a finger is on the trackpad. Everything is looked up at run time, so if Apple
/// removes it the app reports "no trackpad" instead of crashing.
final class Multitouch {
    static let shared = Multitouch()

    struct Pad {
        let device: UnsafeMutableRawPointer
        let width: Double // mm
        let height: Double
        let actuator: CFTypeRef?
    }

    /// Called on the framework's own thread.
    var onFrame: ((Pad, [Finger]) -> Void)?

    private typealias Callback = @convention(c) (
        UnsafeMutableRawPointer?, UnsafeMutableRawPointer?, Int32, Double, Int32
    ) -> Int32
    private typealias CreateList = @convention(c) () -> Unmanaged<CFArray>?
    private typealias Register = @convention(c) (UnsafeMutableRawPointer, Callback) -> Void
    private typealias Start = @convention(c) (UnsafeMutableRawPointer, Int32) -> Int32
    private typealias Stop = @convention(c) (UnsafeMutableRawPointer) -> Int32
    private typealias Dimensions = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutablePointer<Int32>, UnsafeMutablePointer<Int32>
    ) -> Int32
    private typealias DeviceID = @convention(c) (UnsafeMutableRawPointer, UnsafeMutablePointer<UInt64>) -> Int32
    private typealias CreateActuator = @convention(c) (UInt64) -> Unmanaged<CFTypeRef>?
    private typealias OpenActuator = @convention(c) (CFTypeRef) -> Int32
    private typealias Actuate = @convention(c) (CFTypeRef, Int32, UInt32, Float, Float) -> Int32

    private let handle = dlopen(
        "/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW)
    private let lock = NSLock()
    private var pads: [UnsafeMutableRawPointer: Pad] = [:]
    private var deviceList: CFArray? // keeps the devices alive

    private func symbol<T>(_ name: String, as type: T.Type) -> T? {
        guard let handle, let pointer = dlsym(handle, name) else { return nil }
        return unsafeBitCast(pointer, to: type)
    }

    var padCount: Int { lock.withLock { pads.count } }

    /// Finds the connected trackpads and listens to them. Safe to call again after a change.
    func start() {
        stop()
        guard let createList = symbol("MTDeviceCreateList", as: CreateList.self),
              let register = symbol("MTRegisterContactFrameCallback", as: Register.self),
              let start = symbol("MTDeviceStart", as: Start.self),
              let dimensions = symbol("MTDeviceGetSensorSurfaceDimensions", as: Dimensions.self),
              let list = createList()?.takeRetainedValue()
        else { return }

        var found: [Pad] = []
        for index in 0..<CFArrayGetCount(list) {
            guard let raw = CFArrayGetValueAtIndex(list, index) else { continue }
            let device = UnsafeMutableRawPointer(mutating: raw)
            var width: Int32 = 0, height: Int32 = 0
            _ = dimensions(device, &width, &height)
            // Hundredths of a millimetre. Skips the Magic Mouse and the Touch Bar.
            guard width > 8000, height > 5000 else { continue }
            found.append(Pad(
                device: device, width: Double(width) / 100, height: Double(height) / 100,
                actuator: makeActuator(for: device)))
        }
        lock.withLock {
            deviceList = list
            pads = Dictionary(uniqueKeysWithValues: found.map { ($0.device, $0) })
        }
        for pad in found {
            register(pad.device, multitouchCallback)
            _ = start(pad.device, 0)
        }
    }

    func stop() {
        let old = lock.withLock {
            defer { pads = [:] }
            return Array(pads.values)
        }
        let unregister = symbol("MTUnregisterContactFrameCallback", as: Register.self)
        let stop = symbol("MTDeviceStop", as: Stop.self)
        for pad in old {
            unregister?(pad.device, multitouchCallback)
            _ = stop?(pad.device)
        }
    }

    private func makeActuator(for device: UnsafeMutableRawPointer) -> CFTypeRef? {
        guard let deviceID = symbol("MTDeviceGetDeviceID", as: DeviceID.self),
              let create = symbol("MTActuatorCreateFromDeviceID", as: CreateActuator.self),
              let open = symbol("MTActuatorOpen", as: OpenActuator.self)
        else { return nil }
        var id: UInt64 = 0
        guard deviceID(device, &id) == 0, let actuator = create(id)?.takeRetainedValue(), open(actuator) == 0
        else { return nil }
        return actuator
    }

    enum Haptic: Int32 { case light = 3, medium = 4, strong = 6 }

    /// NSHapticFeedbackManager only works for the frontmost app, so this drives the pad directly.
    func play(_ haptic: Haptic, on pad: Pad) {
        guard let actuator = pad.actuator, let actuate = symbol("MTActuatorActuate", as: Actuate.self) else { return }
        _ = actuate(actuator, haptic.rawValue, 0, 0, 0)
    }

    // Layout of one touch record. Undocumented, so check it first if touches look wrong.
    // Byte 24 holds macOS's guess of which finger it is. It can't tell palms apart: a fingertip
    // on the rim gets the same number as a palm. Only the size does.
    private enum Record {
        static let stride = 96, id = 16, state = 20, x = 32, y = 36, majorAxis = 60
        static let touchingStates: ClosedRange<Int32> = 3...4 // making contact, touching
    }

    fileprivate func receive(device: UnsafeMutableRawPointer, data: UnsafeMutableRawPointer?, count: Int) {
        guard let pad = lock.withLock({ pads[device] }) else { return }
        var fingers: [Finger] = []
        if let data {
            for index in 0..<count {
                let record = data + index * Record.stride
                guard Record.touchingStates.contains(record.load(fromByteOffset: Record.state, as: Int32.self))
                else { continue }
                fingers.append(Finger(
                    id: Int(record.load(fromByteOffset: Record.id, as: Int32.self)),
                    x: Double(record.load(fromByteOffset: Record.x, as: Float.self)) * pad.width,
                    y: Double(record.load(fromByteOffset: Record.y, as: Float.self)) * pad.height,
                    size: Double(record.load(fromByteOffset: Record.majorAxis, as: Float.self))))
            }
        }
        onFrame?(pad, fingers)
    }
}

private func multitouchCallback(
    device: UnsafeMutableRawPointer?, data: UnsafeMutableRawPointer?, count: Int32, time: Double, frame: Int32
) -> Int32 {
    if let device { Multitouch.shared.receive(device: device, data: data, count: Int(count)) }
    return 0
}
