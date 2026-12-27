import AppKit
import EdgePadCore
import ScreenCaptureKit
import SwiftUI

/// `EdgePad --selftest` plays simulated touches through the real engine and checks that the
/// Mac's volume, brightness and mute follow. Everything is put back afterwards.
enum SelfTest {
    static func run() -> Never {
        var failures = 0
        func check(_ name: String, _ passed: Bool, _ detail: String = "") {
            if !passed { failures += 1 }
            print("\(passed ? "ok  " : "FAIL") \(name)\(detail.isEmpty ? "" : "  (\(detail))")")
        }
        func wait(_ seconds: Double) { RunLoop.main.run(until: Date().addingTimeInterval(seconds)) }

        _ = NSApplication.shared
        let engine = Engine(savesConfig: false)
        engine.config.showHUD = false
        engine.config.haptics = false

        Multitouch.shared.start()
        check("trackpad found", Multitouch.shared.padCount > 0, "\(Multitouch.shared.padCount)")
        Multitouch.shared.stop()

        let pad = Multitouch.Pad(
            device: UnsafeMutableRawPointer(bitPattern: 1)!, width: 156, height: 96, actuator: nil)
        var time = Pointer.now
        func touch(_ points: [(Double, Double)]) {
            for (x, y) in points {
                time += 0.01
                engine.handle(pad, [Finger(id: 1, x: x, y: y)], time: time)
                wait(0.01)
            }
            time += 0.01
            engine.handle(pad, [], time: time)
            wait(0.15)
        }
        func slide(x: Double, from: Double, to: Double) {
            touch((0...20).map { (x, from + (to - from) * Double($0) / 20) })
        }
        func measure(_ name: String, x: Double, _ level: () -> Double?, restore: (Double) -> Void) {
            guard let before = level() else { return check(name, false, "not adjustable on this device") }
            let down = before > 0.3
            slide(x: x, from: down ? 60 : 30, to: down ? 40 : 50)
            let after = level() ?? before
            check(name, down ? after < before - 0.1 : after > before + 0.1,
                  String(format: "%.2f to %.2f", before, after))
            restore(before)
        }

        wait(0.6) // clear of the "ignore while typing" pause
        // A muted Mac counts as level 0, so there the slide goes up and has to unmute.
        let wasMuted = Audio.isMuted(.output), volumeBefore = Audio.level(.output)
        measure("right edge changes volume", x: 153, { SlideAction.volume.level }) { _ in
            if let volumeBefore { Audio.setLevel(volumeBefore, .output) }
            if wasMuted { Audio.setMuted(true, .output) }
        }
        measure("left edge changes brightness", x: 3, { Brightness.level }) { Brightness.set($0) }

        for (name, x, direction) in [("sound", 15.0, Audio.Direction.output), ("microphone", 45, .input)] {
            let before = Audio.isMuted(direction), level = Audio.level(direction)
            touch([(x, 92), (x, 92)])
            let toggled = Audio.isMuted(direction)
            touch([(x, 92), (x, 92)])
            check("top section mutes \(name)", toggled != before && Audio.isMuted(direction) == before)
            if let level, !before { Audio.setLevel(level, direction) }
        }

        let volume = Audio.level(.output)
        slide(x: 78, from: 30, to: 60)
        check("middle of the pad does nothing", Audio.level(.output) == volume)

        // Uses its own clipboard and folder, so yours are not touched.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("edgepad-selftest-\(getpid())")
        let saved = folder.appendingPathComponent("saved")
        try? FileManager.default.createDirectory(at: saved, withIntermediateDirectories: true)
        let board = NSPasteboard.withUniqueName()
        let library = ScreenshotLibrary(pasteboard: board, folder: folder, savedFolder: saved)
        let store = ClipboardStore(folder: folder)
        board.clearContents(); board.setData(samplePNG(.systemBlue), forType: .png)
        library.checkClipboard(); wait(0.2)
        check("clipboard screenshot is collected", store.all().count == 1)
        board.clearContents(); board.setData(samplePNG(.systemRed), forType: .png); board.setString("x", forType: .html)
        library.checkClipboard(); wait(0.2)
        check("image copied from a web page is not", store.all().count == 1)
        if let shot = store.all().first {
            check("copying it back works", library.copy(shot) && board.data(forType: .png) == samplePNG(.systemBlue))
            library.checkClipboard(); wait(0.2)
            check("and is not collected again", store.all().first?.date == shot.date)
        }
        let panel = ScreenshotPanel(library: library)
        panel.toggle(); wait(0.6)
        let corner = panel.frame.map { frame in
            NSScreen.screens.contains {
                abs($0.visibleFrame.maxX - frame.maxX) < 1 && abs(frame.minY - $0.visibleFrame.minY) < 1
            }
        }
        check("panel opens in the bottom right corner", corner == true)
        print("info screenshots listed: \(library.screenshots.count), saved files: \(library.screenshots.filter { $0.source == .file }.count)")
        board.clearContents(); board.setData(samplePNG(.systemGreen), forType: .png)
        wait(0.6)
        check("open panel shows a new clipboard screenshot", library.screenshots.first?.source == .clipboard
            && (library.screenshots.first.flatMap { try? Data(contentsOf: $0.url) }) == samplePNG(.systemGreen))
        let file = saved.appendingPathComponent("Screenshot.png")
        try? samplePNG(.systemPink).write(to: folder.appendingPathComponent("new.tmp"))
        setxattr(folder.appendingPathComponent("new.tmp").path, "com.apple.metadata:kMDItemIsScreenCapture", "1", 1, 0, 0)
        try? FileManager.default.moveItem(at: folder.appendingPathComponent("new.tmp"), to: file)
        wait(0.8)
        check("open panel shows a new saved screenshot",
              library.screenshots.contains { $0.url.lastPathComponent == file.lastPathComponent && $0.source == .file })
        panel.toggle()
        check("second tap closes it", panel.frame == nil)
        board.releaseGlobally()
        try? FileManager.default.removeItem(at: folder)

        for (name, ids) in [("area", [30, 31]), ("screen", [28, 29])] {
            print("info screenshot \(name) shortcut: \(Keys.resolve(ids).map { "key \($0.key), flags \($0.flags.rawValue)" } ?? "off, opens the Screenshot app instead")")
        }
        print("info accessibility allowed: \(AXIsProcessTrusted())")
        exit(failures == 0 ? 0 : 1)
    }

    /// Glass only looks right composited by the system, so this captures the app's own windows:
    /// the card over a backdrop. macOS lets an app capture itself without permission.
    private static func capture(_ library: ScreenshotLibrary, to file: URL) {
        let area = CGRect(x: 200, y: 200, width: 460, height: 640)
        let state = ScreenshotPanel.State()
        let backdrop = LinearGradient(
            colors: [.indigo, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
        let root = ZStack { backdrop; ScreenshotCorner(library: library, state: state, close: {}) }
        let window = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: root)
        window.setFrame(area, display: true)
        window.orderFrontRegardless()
        state.isOpen = true
        var done = false
        Task { @MainActor in
            defer { done = true }
            guard #available(macOS 14.4, *) else { return }
            try? await Task.sleep(for: .seconds(1.5))
            do {
                let content = try await SCShareableContent.currentProcess
                guard let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) })
                else { return print("capture: own window not listed") }
                let configuration = SCStreamConfiguration()
                configuration.width = Int(area.width) * 2
                configuration.height = Int(area.height) * 2
                let image = try await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(desktopIndependentWindow: own), configuration: configuration)
                try NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?.write(to: file)
            } catch { print("capture: \(error.localizedDescription)") }
        }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }
        window.orderOut(nil)
    }

    private static func samplePNG(_ color: NSColor, width: Int = 320, height: Int = 200) -> Data {
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        return bitmap.representation(using: .png, properties: [:])!
    }

    /// `EdgePad --snapshot <folder>` draws the settings window and on-screen messages to PNG files.
    static func snapshot(to folder: String) -> Never {
        _ = NSApplication.shared
        func write(_ view: some View, _ name: String, size: CGSize? = nil) {
            let host = NSHostingView(rootView: view)
            if size != nil { host.sizingOptions = [] }
            let window = NSWindow(contentRect: .zero, styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = host
            window.setContentSize(size ?? host.fittingSize)
            RunLoop.main.run(until: Date().addingTimeInterval(1))
            guard let bitmap = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try? bitmap.representation(using: .png, properties: [:])?
                .write(to: URL(fileURLWithPath: folder).appendingPathComponent("\(name).png"))
        }
        let engine = Engine(savesConfig: false)
        write(SettingsView(engine: engine).background(Color(nsColor: .windowBackgroundColor)), "settings")
        write(HUDView(feedback: SlideAction.volume.feedback(0.6)).padding(20), "slide", size: CGSize(width: 92, height: 256))
        let longest = "Allow EdgePad in Accessibility"
        write(HUDView(feedback: Feedback(symbol: "hand.raised.fill", text: longest)), "message",
              size: CGSize(width: HUD.messageWidth(longest), height: 44))
        // Sample pictures, so no real screenshot ends up in the image.
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("edgepad-snapshot-\(getpid())")
        let samples: [(NSColor, Int, Int, Double)] = [
            (.systemBlue, 320, 200, 20), (.systemOrange, 200, 300, 400), (.systemGreen, 400, 120, 7200),
            (.systemPurple, 300, 200, 90000), (.systemTeal, 320, 200, 200_000),
        ]
        for (color, width, height, age) in samples {
            try? ClipboardStore(folder: temporary).add(
                png: samplePNG(color, width: width, height: height), at: Date().addingTimeInterval(-age))
        }
        let library = ScreenshotLibrary(pasteboard: .withUniqueName(), folder: temporary)
        library.showOnlyClipboard()
        capture(library, to: URL(fileURLWithPath: folder).appendingPathComponent("screenshots.png"))
        try? FileManager.default.removeItem(at: temporary)
        exit(0)
    }
}
