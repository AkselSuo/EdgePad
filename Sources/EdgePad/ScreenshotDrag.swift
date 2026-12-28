import EdgePadCore
import SwiftUI

/// Small versions of the screenshots, shared by the panel and the pictures shown while dragging.
enum Thumbnails {
    private static let cache = NSCache<NSURL, NSImage>()
    static subscript(url: URL) -> NSImage? {
        get { cache.object(forKey: url as NSURL) }
        set { if let newValue { cache.setObject(newValue, forKey: url as NSURL) } }
    }
}

/// Handles the mouse on one screenshot. SwiftUI's own drag carries a single item, so this uses
/// AppKit's, where every screenshot is a file of its own. Apps receive them as from the Finder.
struct ScreenshotMouse: NSViewRepresentable {
    let shot: Screenshot
    let actions: ScreenshotActions
    var onHover: (Bool) -> Void

    func makeNSView(context: Context) -> ScreenshotMouseView { ScreenshotMouseView() }
    func updateNSView(_ view: ScreenshotMouseView, context: Context) {
        view.shot = shot
        view.actions = actions
        view.onHover = onHover
        actions.views.setObject(view, forKey: shot.id as NSString)
    }
}

final class ScreenshotMouseView: NSView, NSDraggingSource {
    var shot: Screenshot?
    var actions: ScreenshotActions?
    var onHover: ((Bool) -> Void)?
    private var pressed: NSEvent?

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(
            rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) { return rightMouseDown(with: event) }
        pressed = event
    }

    override func mouseUp(with event: NSEvent) {
        guard pressed != nil, let shot else { return }
        pressed = nil
        guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
        actions?.click(shot, adding: Self.adds(event))
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressed, let shot, let actions else { return }
        let from = start.locationInWindow, to = event.locationInWindow
        guard hypot(to.x - from.x, to.y - from.y) >= 4 else { return }
        pressed = nil
        actions.drag(shot, adding: Self.adds(start), from: self, event: start)
    }

    static func adds(_ event: NSEvent) -> Bool { !event.modifierFlags.isDisjoint(with: [.shift, .command]) }

    override func menu(for event: NSEvent) -> NSMenu? { shot.flatMap { actions?.menu(for: $0) } }

    // MARK: Dragging

    func draggingSession(_: NSDraggingSession, sourceOperationMaskFor _: NSDraggingContext) -> NSDragOperation { .copy }
    /// Shift may still be held from selecting.
    func ignoreModifierKeys(for _: NSDraggingSession) -> Bool { true }
    func draggingSession(_: NSDraggingSession, movedTo _: NSPoint) { actions?.gathering.follow(NSEvent.mouseLocation) }
    func draggingSession(_: NSDraggingSession, endedAt _: NSPoint, operation: NSDragOperation) {
        actions?.dragEnded(dropped: !operation.isEmpty, at: NSEvent.mouseLocation)
    }
}

/// What can be done with the screenshots in the panel. Main thread only.
final class ScreenshotActions {
    let library: ScreenshotLibrary
    let state: ScreenshotPanel.State
    let close: () -> Void
    let views = NSMapTable<NSString, ScreenshotMouseView>.strongToWeakObjects()
    let gathering = GatheringOverlay()
    /// The picture of the folder while several are dragged.
    private var folder: NSImage?
    /// Replaced by the self-test, which must not start a real drag.
    var begin: (NSView, [NSDraggingItem], NSEvent, NSDraggingSource) -> Void = { view, items, event, source in
        let session = view.beginDraggingSession(with: items, event: event, source: source)
        session.draggingFormation = .none
        // One screenshot slides back by itself. A folder opens instead, see `dragEnded`.
        session.animatesToStartingPositionsOnCancelOrFail = items.count == 1
    }

    init(library: ScreenshotLibrary, state: ScreenshotPanel.State, close: @escaping () -> Void) {
        self.library = library
        self.state = state
        self.close = close
    }

    func click(_ shot: Screenshot, adding: Bool) {
        if !state.selection.click(shot.id, adding: adding) { copy([shot]) }
    }

    func copy(_ shots: [Screenshot]) {
        guard library.copy(shots) else { return NSSound.beep() }
        state.copied = Set(shots.map(\.id))
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.65) { [state, close] in
            state.copied = []
            close()
        }
    }

    func drag(_ shot: Screenshot, adding: Bool, from view: ScreenshotMouseView, event: NSEvent) {
        let ids = state.selection.drag(shot.id, adding: adding)
        let shots = library.screenshots.filter { ids.contains($0.id) }
        guard !shots.isEmpty else { return }
        let items = shots.map { NSDraggingItem(pasteboardWriter: $0.url as NSURL) }
        if shots.count == 1 {
            items[0].setDraggingFrame(view.bounds, contents: Self.picture(
                DraggedThumbnail(image: Thumbnails[shot.url], size: view.bounds.size)))
        } else {
            // One folder stands for all of them. The one under the pointer is on top.
            let size = FolderView.size, mouse = view.convert(event.locationInWindow, from: nil)
            let frame = CGRect(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2, width: size.width, height: size.height)
            let folder = Self.picture(FolderView(
                images: ([shot] + shots.filter { $0.id != shot.id }).prefix(3).map { Thumbnails[$0.url] }, count: shots.count))
            items[0].setDraggingFrame(frame, contents: folder)
            self.folder = folder
            for item in items.dropFirst() {
                item.draggingFrame = frame
                item.imageComponentsProvider = { [] }
            }
            gathering.gather(shots.compactMap(place), at: NSEvent.mouseLocation)
        }
        state.dragged = ids
        begin(view, items, event, view)
    }

    /// Dropped nowhere, the folder opens and every screenshot goes back to its place.
    func dragEnded(dropped: Bool, at point: CGPoint) {
        let folder = folder
        self.folder = nil
        if dropped { state.selection.clear() }
        guard !dropped, let folder else { return state.dragged = [] }
        let places = library.screenshots.filter { state.dragged.contains($0.id) }.compactMap(place)
        gathering.scatter(places, folder: folder, from: point) { [state] in state.dragged = [] }
    }

    /// Where a screenshot is on screen, if it is not scrolled away.
    private func place(_ shot: Screenshot) -> GatheringOverlay.Item? {
        guard let view = views.object(forKey: shot.id as NSString), view.shot?.id == shot.id, let window = view.window,
              view.visibleRect.height > view.bounds.height / 3 else { return nil }
        let frame = window.convertToScreen(view.convert(view.bounds, to: nil))
        let inset = (1 - ScreenshotPanel.pickedScale) / 2
        return .init(id: shot.id, image: Thumbnails[shot.url], frame: frame.insetBy(dx: frame.width * inset, dy: frame.height * inset))
    }

    static func picture(_ view: some View) -> NSImage? {
        MainActor.assumeIsolated {
            let renderer = ImageRenderer(content: view)
            renderer.scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
            return renderer.nsImage
        }
    }

    // MARK: Menu

    /// On a picked screenshot the menu is about all the picked ones.
    func menu(for shot: Screenshot) -> NSMenu {
        let shots = state.selection.contains(shot.id)
            ? library.screenshots.filter { state.selection.contains($0.id) } : [shot]
        let menu = NSMenu()
        func add(_ title: String, _ symbol: String, _ action: @escaping () -> Void) {
            menu.addItem(ActionItem(shots.count > 1 ? "\(title) \(shots.count) Screenshots" : title, symbol, action))
        }
        add("Copy", "doc.on.doc") { [self] in copy(shots) }
        add("Open", "arrow.up.forward.app") { [self] in shots.forEach { NSWorkspace.shared.open($0.url) }; close() }
        menu.addItem(ActionItem("Show in Finder", "folder") { [self] in
            NSWorkspace.shared.activateFileViewerSelecting(shots.map(\.url)); close()
        })
        menu.addItem(.separator())
        menu.addItem(ActionItem(shots.count > 1 ? "Move \(shots.count) Screenshots to Trash" : "Move to Trash", "trash") {
            [self] in shots.forEach(library.trash)
        })
        return menu
    }

    private final class ActionItem: NSMenuItem {
        private let run: () -> Void
        init(_ title: String, _ symbol: String, _ run: @escaping () -> Void) {
            self.run = run
            super.init(title: title, action: #selector(perform as () -> Void), keyEquivalent: "")
            target = self
            image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)
        }
        required init(coder: NSCoder) { fatalError("not used") }
        @objc private func perform() { run() }
    }
}

// MARK: Pictures

/// Fills its frame and shows the top of tall screenshots, where they are easiest to recognise.
private struct Filled: View {
    let image: NSImage?
    let size: CGSize

    var body: some View {
        Color(white: 0.55)
            .overlay(alignment: .top) { if let image { Image(nsImage: image).resizable().scaledToFill() } }
            .frame(width: size.width, height: size.height)
            .clipped()
    }
}

struct DraggedThumbnail: View {
    let image: NSImage?
    let size: CGSize
    var body: some View {
        Filled(image: image, size: size).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}

/// The folder that several screenshots collapse into while they are dragged.
struct FolderView: View {
    static let size = CGSize(width: 168, height: 150)

    /// Up to three, the front one first.
    let images: [NSImage?]
    let count: Int

    private static let tilts = [(-3.0, 0.0, 0.0), (7.0, 13.0, -7.0), (-10.0, -13.0, -9.0)] // degrees, x, y

    var body: some View {
        ZStack(alignment: .bottom) {
            FolderBack()
                .fill(LinearGradient(colors: [Color(red: 0.22, green: 0.56, blue: 0.92), Color(red: 0.13, green: 0.43, blue: 0.80)],
                                     startPoint: .top, endPoint: .bottom))
                .frame(width: 132, height: 96)
            ForEach(Array(images.enumerated().reversed()), id: \.offset) { index, image in
                let tilt = Self.tilts[index]
                Filled(image: image, size: CGSize(width: 92, height: 62))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(.white, lineWidth: 2))
                    .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
                    .rotationEffect(.degrees(tilt.0))
                    .offset(x: tilt.1, y: tilt.2 - 44)
            }
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(LinearGradient(colors: [Color(red: 0.47, green: 0.78, blue: 1), Color(red: 0.24, green: 0.60, blue: 0.96)],
                                     startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(LinearGradient(colors: [.white.opacity(0.7), .white.opacity(0.05)], startPoint: .top, endPoint: .bottom)))
                .overlay(Text("\(count) screenshots").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.2), radius: 1, y: 0.5))
                .frame(width: 138, height: 62)
                .shadow(color: .black.opacity(0.18), radius: 3, y: -1)
        }
        .padding(.bottom, 14)
        .frame(width: Self.size.width, height: Self.size.height, alignment: .bottom)
        .compositingGroup()
        .shadow(color: .black.opacity(0.3), radius: 8, y: 4)
    }
}

/// A folder's back, with its tab at the top left.
private struct FolderBack: Shape {
    func path(in rect: CGRect) -> Path {
        let tab = CGRect(x: rect.minX, y: rect.minY, width: rect.width * 0.42, height: 30)
        let body = CGRect(x: rect.minX, y: rect.minY + 10, width: rect.width, height: rect.height - 10)
        return Path(roundedRect: tab, cornerRadius: 9, style: .continuous)
            .union(Path(roundedRect: body, cornerRadius: 12, style: .continuous))
    }
}

/// The picked screenshots flying from their places in the panel into the folder, and back again
/// when it is dropped nowhere.
final class GatheringOverlay {
    struct Item: Identifiable {
        let id: String
        let image: NSImage?
        /// On screen, with the origin at the bottom left.
        let frame: CGRect
    }

    final class Model: ObservableObject {
        @Published var items: [Item] = []
        /// Where the folder is.
        @Published var target = CGPoint.zero
        @Published var gathered = false
        /// The folder that opens on the way back. On the way in, the drag itself shows it.
        @Published var folder: NSImage?
        @Published var landed = false
    }

    static let gatherDuration = 0.3
    static let scatterDuration = 0.42
    static func delay(_ index: Int) -> Double { Double(min(index, 5)) * 0.03 }

    let model = Model()
    /// One window per screen, because a window can't reach across two.
    private var panels: [NSPanel] = []
    private var next: DispatchWorkItem?

    func gather(_ items: [Item], at point: CGPoint, on screens: [NSScreen] = NSScreen.screens) {
        guard !items.isEmpty, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        begin(items, at: point, gathered: false, folder: nil, on: screens)
        after(Self.gatherDuration + 0.1) { $0.finish() }
    }

    /// - Parameter landed: called when the screenshots are back, or at once if there is nothing to show.
    func scatter(_ items: [Item], folder: NSImage, from point: CGPoint, on screens: [NSScreen] = NSScreen.screens, landed: @escaping () -> Void) {
        guard !items.isEmpty, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            finish()
            return landed()
        }
        begin(items, at: point, gathered: true, folder: folder, on: screens)
        after(Self.scatterDuration + Self.delay(items.count - 1) + 0.05) { overlay in
            landed()
            overlay.model.landed = true
            overlay.after(0.2) { $0.finish() }
        }
    }

    func follow(_ point: CGPoint) { if !model.items.isEmpty, model.folder == nil { model.target = point } }

    private func begin(_ items: [Item], at point: CGPoint, gathered: Bool, folder: NSImage?, on screens: [NSScreen]) {
        next?.cancel()
        closePanels()
        model.items = items
        model.target = point
        model.gathered = gathered
        model.folder = folder
        model.landed = false
        panels = screens.map { screen in
            let panel = HUD.overlayPanel()
            panel.level = NSWindow.Level(NSWindow.Level.floating.rawValue + 1) // under the dragged folder
            let host = NSHostingView(rootView: GatheringView(model: model, screen: screen.frame))
            host.sizingOptions = []
            panel.contentView = host
            panel.setFrame(screen.frame, display: true)
            panel.orderFrontRegardless()
            return panel
        }
        // The starting positions have to be on screen first, or there is nothing to animate from.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.02) { [model] in model.gathered = !gathered }
    }

    private func after(_ delay: Double, _ run: @escaping (GatheringOverlay) -> Void) {
        let work = DispatchWorkItem { [weak self] in if let self { run(self) } }
        next = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func finish() {
        next?.cancel()
        closePanels()
        model.items = []
        model.folder = nil
    }

    private func closePanels() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
    }
}

struct GatheringView: View {
    @ObservedObject var model: GatheringOverlay.Model
    /// The part of the desktop this view covers.
    let screen: CGRect

    var body: some View {
        let returns = model.folder != nil
        ZStack(alignment: .topLeading) {
            Color.clear
            ForEach(Array(model.items.enumerated()), id: \.element.id) { index, item in
                let move = returns
                    ? Animation.spring(duration: GatheringOverlay.scatterDuration, bounce: 0.12).delay(GatheringOverlay.delay(index))
                    : .snappy(duration: GatheringOverlay.gatherDuration)
                DraggedThumbnail(image: item.image, size: item.frame.size)
                    .shadow(color: .black.opacity(model.landed ? 0 : 0.3), radius: 6, y: 3)
                    .opacity(model.landed || (model.gathered && !returns) ? 0 : 1)
                    .animation(.easeIn(duration: returns ? 0.15 : GatheringOverlay.gatherDuration), value: model.gathered)
                    .animation(.easeOut(duration: 0.15), value: model.landed)
                    .scaleEffect(model.gathered ? (returns ? 0.6 : 0.4) : 1)
                    .position(local(model.gathered ? model.target : CGPoint(x: item.frame.midX, y: item.frame.midY)))
                    .animation(move, value: model.gathered)
                    .animation(.snappy(duration: 0.1), value: model.target)
            }
            if let folder = model.folder {
                Image(nsImage: folder)
                    .scaleEffect(model.gathered ? 1 : 0.7)
                    .opacity(model.gathered ? 1 : 0)
                    .position(local(model.target))
                    .animation(.easeOut(duration: 0.22), value: model.gathered)
            }
        }
        .accessibilityHidden(true)
    }

    private func local(_ point: CGPoint) -> CGPoint { CGPoint(x: point.x - screen.minX, y: screen.maxY - point.y) }
}
