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
        engine.config.display = .none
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

        // A finger resting on the top edge brings up its toolbar.
        engine.config.display = .toolbar
        engine.config.top = [TapAction(.playPause), TapAction(.missionControl)]
        func hold(_ x: Double, _ y: Double, for seconds: Double) {
            for _ in 0..<Int(seconds / 0.02) {
                time += 0.02
                engine.handle(pad, [Finger(id: 1, x: x, y: y)], time: time)
                wait(0.02)
            }
        }
        func lift() { time += 0.01; engine.handle(pad, [], time: time) }
        hold(120, 92, for: 0.08)
        check("toolbar waits for the finger to rest", engine.toolbar.frame == nil)
        hold(120, 92, for: 0.4)
        let frame = engine.toolbar.frame
        check("toolbar appears at the bottom of the screen", NSScreen.screens.contains { screen in
            frame.map { abs($0.midX - screen.visibleFrame.midX) < 1 && abs($0.minY - screen.visibleFrame.minY) < 1 } == true
        })
        check("toolbar lights the section under the finger", engine.toolbar.model.lit == 1)
        hold(120, 60, for: 0.1) // straight down is pointing, so it lets go
        lift(); wait(0.8)
        check("toolbar fades when the finger moves down, without doing anything",
              engine.toolbar.frame == nil && engine.toolbar.model.feedback == nil && !engine.toolbar.model.pressed)

        // Drag from play/pause to mute: only the section under the finger at the end may act.
        engine.config.top = [TapAction(.playPause), TapAction(.missionControl), TapAction(.muteSound)]
        let mutedBefore = Audio.isMuted(.output), levelBefore = Audio.level(.output)
        for step in 0...20 { hold(20 + Double(step) * 5.5, 92, for: 0.02) }
        check("dragging moves the highlight and does nothing yet",
              engine.toolbar.model.lit == 2 && Audio.isMuted(.output) == mutedBefore && !engine.toolbar.model.pressed)
        lift(); wait(0.2)
        check("letting go acts on the highlighted section", Audio.isMuted(.output) != mutedBefore
            && engine.toolbar.model.lit == 2 && engine.toolbar.model.pressed)
        for step in 0...20 { hold(20 + Double(step) * 5.5, 92, for: 0.02) }
        hold(130, 50, for: 0.1)
        check("leaving the top edge turns the highlight off", engine.toolbar.model.lit == nil)
        lift(); wait(0.2)
        check("letting go there does nothing", Audio.isMuted(.output) != mutedBefore)
        Audio.setMuted(mutedBefore, .output)
        if let levelBefore, !mutedBefore { Audio.setLevel(levelBefore, .output) }
        wait(1)
        // The side edges show only a level bar, even when the touch starts in a corner they share with the top.
        let bright = Brightness.level
        hold(3, 50, for: 0.3)
        var toolbarShown = engine.toolbar.frame != nil
        for step in 0...20 { hold(3, 50 - Double(step) * 0.5, for: 0.02); toolbarShown = toolbarShown || engine.toolbar.frame != nil }
        let bar = engine.hud.showing
        check("a side edge shows its level at the side of the screen, without the toolbar", !toolbarShown
            && bar.map { bar in NSScreen.screens.contains { abs($0.visibleFrame.minX + 16 - bar.frame.minX) < 1 } } == true
            && bar?.feedback.level.map { level in abs(level - (Brightness.level ?? -1)) < 0.05 } == true)
        lift(); wait(1.4)
        check("the level bar fades afterwards", engine.hud.showing == nil)
        hold(3, 92, for: 0.3)
        let cornerShown = engine.toolbar.frame != nil
        for step in 0...20 { hold(3, 92 - Double(step) * 1.5, for: 0.02) }
        check("sliding down from a corner puts the toolbar away", cornerShown && engine.toolbar.frame == nil)
        lift(); wait(0.1)
        if let bright { Brightness.set(bright) }

        // The same toolbar on the bottom edge.
        engine.config.toolbarEdge = .bottom
        for step in 0...20 { hold(20 + Double(step) * 5.5, 5, for: 0.02) }
        check("bottom toolbar follows the finger", engine.toolbar.model.lit == 2 && engine.toolbar.frame != nil)
        lift(); wait(0.2)
        check("and acts when it lifts", Audio.isMuted(.output) != mutedBefore)
        Audio.setMuted(mutedBefore, .output)
        if let levelBefore, !mutedBefore { Audio.setLevel(levelBefore, .output) }
        wait(1)
        hold(120, 92, for: 0.4)
        check("the top edge is ordinary then", engine.toolbar.frame == nil)
        lift(); wait(0.1)

        // A palm that lands small, moves, and then turns out to be big.
        let start = Brightness.level
        func press(_ y: Double, _ size: Double) {
            time += 0.01
            engine.handle(pad, [Finger(id: 1, x: 3, y: y, size: size)], time: time)
            wait(0.02)
        }
        let direction = (start ?? 0) > 0.5 ? -1.0 : 1.0
        for step in 0...10 { press(50 + direction * Double(step), 9) }
        let moved = Brightness.level
        press(50 + direction * 11, 22)
        check("a palm puts the level back and hides the bar", start != nil && moved != start
            && abs((Brightness.level ?? -1) - (start ?? -2)) < 0.02 && engine.hud.showing == nil)
        for step in 0...10 { press(50 - direction * Double(step), 22) }
        check("and changes nothing after that", abs((Brightness.level ?? -1) - (start ?? -2)) < 0.02)
        lift(); wait(0.1)
        if let bright { Brightness.set(bright) }
        engine.config.toolbarEdge = .top
        engine.config.display = .none

        if let keyboard = engine.keyboard {
            let before = keyboard.level
            keyboard.pulse(); wait(0.05)
            let during = keyboard.level
            keyboard.pulse(); wait(0.9) // a second tap in the middle must not keep the pulse's level
            print("info keyboard backlight: \(before) to \(during) and back to \(keyboard.level)")
            check("keyboard backlight comes back after a pulse", abs(keyboard.level - before) < 0.02)
            keyboard.follow(0.3); keyboard.restore(after: 0.1); wait(0.6)
            check("and after a slide", abs(keyboard.level - before) < 0.02)

            engine.config.left = .keyboardBrightness
            engine.config.keyboardLight = true // the pulse setting must not undo the slide
            let down = before > 0.3
            slide(x: 3, from: down ? 60 : 30, to: down ? 40 : 50); wait(0.8)
            let chosen = keyboard.level
            check("left edge can set the keyboard brightness, and it stays",
                  down ? chosen < before - 0.1 : chosen > before + 0.1, String(format: "%.2f to %.2f", before, chosen))
            keyboard.keep(before)
            engine.config.left = .brightness
            engine.config.keyboardLight = false
        } else {
            print("info this Mac has no keyboard backlight")
        }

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

        // Real mouse events through the panel's window. The drag itself is caught before it starts,
        // because a real one would drop the files wherever the pointer happens to be.
        let shots = Array(library.screenshots.prefix(3))
        var dragged: [NSDraggingItem] = []
        panel.actions.begin = { _, items, _, _ in dragged = items }
        func mouse(_ type: NSEvent.EventType, _ shot: Screenshot, _ flags: NSEvent.ModifierFlags = [], dx: Double = 0) {
            guard let window = panel.window, let view = panel.actions.views.object(forKey: shot.id as NSString) else { return }
            let point = view.convert(CGPoint(x: view.bounds.midX + dx, y: view.bounds.midY), to: nil)
            if let event = NSEvent.mouseEvent(
                with: type, location: point, modifierFlags: flags, timestamp: Pointer.now, windowNumber: window.windowNumber,
                context: nil, eventNumber: 0, clickCount: 1, pressure: 1) { window.sendEvent(event) }
            wait(0.05)
        }
        func files() -> [URL] {
            let board = NSPasteboard.withUniqueName()
            defer { board.releaseGlobally() }
            board.clearContents()
            board.writeObjects(dragged.compactMap { $0.item as? NSPasteboardWriting })
            return board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        }
        wait(0.5)
        for shot in shots { mouse(.leftMouseDown, shot, .shift); mouse(.leftMouseUp, shot, .shift) }
        check("Shift-click picks several without closing the panel",
              shots.count == 3 && panel.state.selection.ids == Set(shots.map(\.id)) && panel.frame != nil)
        mouse(.leftMouseDown, shots[1]); mouse(.leftMouseDragged, shots[1], dx: 12)
        check("dragging one takes all of them along as separate files",
              Set(files().map(\.lastPathComponent)) == Set(shots.map(\.url.lastPathComponent)) && files().count == 3)
        check("as one folder", dragged.compactMap { $0.imageComponents?.count }.reduce(0, +) == 1
            && Set(dragged.map { "\($0.draggingFrame)" }).count == 1 && panel.actions.gathering.model.items.count == 3)
        panel.actions.dragEnded(dropped: false, at: CGPoint(x: 500, y: 500))
        let flying = panel.actions.gathering.model.items
        check("dropping it nowhere sends each one back to its place", flying.count == 3 && panel.state.dragged.count == 3
            && zip(flying, shots).allSatisfy { item, shot in
                guard let window = panel.window, let view = panel.actions.views.object(forKey: item.id as NSString) else { return false }
                let place = window.convertToScreen(view.convert(view.bounds, to: nil))
                return item.id == shot.id && abs(place.midX - item.frame.midX) < 1 && abs(place.midY - item.frame.midY) < 1
            })
        wait(1)
        check("and keeps them picked", panel.state.dragged.isEmpty && panel.actions.gathering.model.items.isEmpty
            && panel.state.selection.ids.count == 3)
        check("the menu is about all of them", panel.actions.menu(for: shots[0]).items.first?.title == "Copy 3 Screenshots")
        check("copying them puts three files on the clipboard", library.copy(shots)
            && board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true])?.count == 3)
        panel.actions.dragEnded(dropped: true, at: .zero)
        check("a finished drag clears the picks", panel.state.selection.isEmpty)
        mouse(.leftMouseDown, shots[0]); mouse(.leftMouseDragged, shots[0], dx: 12)
        check("without picking, one screenshot is dragged alone", files().map(\.lastPathComponent) == [shots[0].url.lastPathComponent])
        panel.actions.dragEnded(dropped: true, at: .zero)
        let changes = board.changeCount
        mouse(.leftMouseDown, shots[0]); mouse(.leftMouseUp, shots[0])
        check("a plain click still copies", board.changeCount != changes && panel.state.copied == [shots[0].id])
        wait(0.8)
        check("and closes the panel", panel.frame == nil)
        panel.toggle(); wait(0.1); panel.toggle()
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
    private static func capture(_ library: ScreenshotLibrary, picking: Int = 0, to file: URL) {
        let area = CGRect(x: 200, y: 200, width: 460, height: 640)
        let state = ScreenshotPanel.State()
        for shot in library.screenshots.prefix(picking) { _ = state.selection.click(shot.id, adding: true) }
        let backdrop = LinearGradient(
            colors: [.indigo, .pink, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
        let root = ZStack { backdrop; ScreenshotCorner(library: library, state: state, actions: ScreenshotActions(library: library, state: state, close: {})) }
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

    /// Pictures of the folder opening, taken while it moves.
    private static func film(_ library: ScreenshotLibrary, to folder: URL) {
        let area = CGRect(x: 200, y: 200, width: 760, height: 420)
        let overlay = GatheringOverlay()
        let window = NSWindow(contentRect: area, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: GatheringView(model: overlay.model, screen: area).background(Color(white: 0.9)))
        window.setFrame(area, display: true)
        window.orderFrontRegardless()
        let shots = Array(library.screenshots.prefix(3))
        let items = shots.enumerated().map { index, shot in
            GatheringOverlay.Item(id: shot.id, image: NSImage(contentsOf: shot.url), frame: CGRect(
                x: area.minX + (index == 1 ? 590 : 430), y: area.minY + (index == 2 ? 30 : 140), width: 150, height: 100))
        }
        guard let picture = ScreenshotActions.picture(FolderView(images: items.map(\.image), count: 3)) else { return }
        var done = false
        Task { @MainActor in
            defer { done = true }
            guard #available(macOS 14.4, *), let content = try? await SCShareableContent.currentProcess,
                  let own = content.windows.first(where: { $0.windowID == CGWindowID(window.windowNumber) }) else { return }
            let configuration = SCStreamConfiguration()
            configuration.width = Int(area.width); configuration.height = Int(area.height)
            let start = Pointer.now
            overlay.scatter(items, folder: picture, from: CGPoint(x: area.minX + 150, y: area.minY + 270), on: []) {}
            while Pointer.now - start < 0.9 {
                let time = Int((Pointer.now - start) * 1000)
                guard let image = try? await SCScreenshotManager.captureImage(
                    contentFilter: SCContentFilter(desktopIndependentWindow: own), configuration: configuration) else { continue }
                try? NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])?
                    .write(to: folder.appendingPathComponent(String(format: "opening-%04d.png", time)))
            }
        }
        while !done { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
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
        engine.config.toolbarEdge = .bottom
        engine.liveTouches.all = [
            .init(finger: Finger(id: 1, x: 60, y: 45, size: 9), isPalm: false),
            .init(finger: Finger(id: 2, x: 146, y: 40, size: 24), isPalm: true),
        ]
        write(SettingsView(engine: engine).background(Color(nsColor: .windowBackgroundColor)), "settings-bottom")
        write(HUDView(feedback: SlideAction.volume.feedback(0.6)).padding(20), "slide", size: CGSize(width: 92, height: 256))
        let fingers = LiveFingers()
        func bar(_ name: String, _ lit: Int?, _ labelled: Int, at point: CGPoint, pressed: Bool = false, _ feedback: Feedback? = nil, config: Config = Config()) {
            fingers.points = [point]
            write(ToolbarView(config: config, padSize: CGSize(width: 156, height: 96), lit: lit, labelled: labelled,
                              pressed: pressed, feedback: feedback, finger: fingers)
                .padding(Toolbar.margin).background(Color(red: 0.2, green: 0.25, blue: 0.5)), name, size: Toolbar.size)
        }
        bar("bar-drag", 3, 3, at: CGPoint(x: 92, y: 88))
        bar("bar-end", 5, 5, at: CGPoint(x: 146, y: 88))
        bar("bar-tap", 0, 0, at: CGPoint(x: 13, y: 88), pressed: true, Feedback(symbol: "speaker.slash.fill", text: "Sound muted"))
        var bottom = Config()
        bottom.toolbarEdge = .bottom
        bar("bar-bottom", 3, 3, at: CGPoint(x: 92, y: 6), config: bottom)
        bar("bar-cancel", nil, 2, at: CGPoint(x: 65, y: 70))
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
        capture(library, picking: 3, to: URL(fileURLWithPath: folder).appendingPathComponent("picking.png"))
        for count in [2, 5] {
            let images = library.screenshots.prefix(min(count, 3)).map { NSImage(contentsOf: $0.url) }
            write(FolderView(images: images, count: count).padding(20).background(Color(white: 0.9)), "folder-\(count)")
        }
        film(library, to: URL(fileURLWithPath: folder))
        try? FileManager.default.removeItem(at: temporary)
        exit(0)
    }
}
