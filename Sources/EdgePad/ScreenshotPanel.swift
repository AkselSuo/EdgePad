import EdgePadCore
import QuickLookThumbnailing
import SwiftUI

/// Recent screenshots in the bottom right corner. Closes on Escape or a click elsewhere.
/// Holding Shift picks several, to drag or copy them together.
final class ScreenshotPanel {
    private final class Panel: NSPanel {
        var onEscape: (() -> Void)?
        override var canBecomeKey: Bool { true } // for Escape, without activating the app
        override func cancelOperation(_: Any?) { onEscape?() }
    }

    final class State: ObservableObject {
        @Published var isOpen = false
        @Published var selection = ScreenshotSelection()
        /// Shift is held, so a click would pick.
        @Published var isAdding = false
        @Published var copied: Set<String> = []
        @Published var dragged: Set<String> = []
    }

    /// The largest the card gets. The window is bigger, to leave room for the card's shadow.
    static let card = CGSize(width: 348, height: 540)
    static let margin = 12.0
    static let shadow = 36.0
    /// Picked screenshots shrink a little.
    static let pickedScale = 0.95

    let library: ScreenshotLibrary
    let state = State()
    private var panel: Panel?
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var closedByClickAt = -Double.infinity

    private(set) lazy var actions = ScreenshotActions(library: library, state: state) { [weak self] in self?.close() }

    init(library: ScreenshotLibrary) { self.library = library }

    var window: NSWindow? { panel }

    /// The window's frame, or nil when it is closed.
    var frame: CGRect? { state.isOpen ? panel?.frame : nil }

    func toggle() {
        if state.isOpen { return close() }
        // Without Accessibility the zone tap also clicks, which has then just closed the panel.
        guard Pointer.now - closedByClickAt > 0.4 else { return }
        show()
    }

    private func show() {
        let panel = panel ?? makePanel()
        self.panel = panel
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let size = CGSize(
            width: Self.card.width + Self.margin + Self.shadow,
            height: min(Self.card.height + Self.margin + Self.shadow, area.height))
        panel.setFrame(CGRect(origin: CGPoint(x: area.maxX - size.width, y: area.minY), size: size), display: true)
        library.setShowing(true)
        panel.makeKeyAndOrderFront(nil)
        DispatchQueue.main.async { self.state.isOpen = true }
        state.isOpen = false
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [state] event in
                state.isAdding = ScreenshotMouseView.adds(event)
                return event
            }
        }

        // Starts late so that the tap that opened the panel does not close it again.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self, state.isOpen, clickMonitor == nil else { return }
            clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
                self?.closedByClickAt = Pointer.now
                self?.close()
            }
        }
    }

    func close() {
        if let clickMonitor { NSEvent.removeMonitor(clickMonitor) }
        clickMonitor = nil
        if let keyMonitor { NSEvent.removeMonitor(keyMonitor) }
        keyMonitor = nil
        state.isAdding = false
        state.selection.clear()
        library.setShowing(false)
        guard state.isOpen else { return }
        state.isOpen = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !state.isOpen else { return }
            panel?.orderOut(nil)
        }
    }

    private func makePanel() -> Panel {
        let panel = Panel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .floating
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.onEscape = { [weak self] in
            guard let self else { return }
            if state.selection.isEmpty { close() } else { state.selection.clear() }
        }
        let root = ScreenshotCorner(library: library, state: state, actions: actions)
        let host = NSHostingView(rootView: root)
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

/// Places the card in the corner and moves it in and out.
struct ScreenshotCorner: View {
    @ObservedObject var library: ScreenshotLibrary
    @ObservedObject var state: ScreenshotPanel.State
    let actions: ScreenshotActions
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScreenshotCard(library: library, state: state, actions: actions)
            .frame(width: ScreenshotPanel.card.width)
            .frame(maxHeight: ScreenshotPanel.card.height, alignment: .bottom)
            .scaleEffect(state.isOpen || reduceMotion ? 1 : 0.9, anchor: .bottomTrailing)
            .opacity(state.isOpen ? 1 : 0)
            .padding([.bottom, .trailing], ScreenshotPanel.margin)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            .animation(state.isOpen ? .spring(duration: 0.32, bounce: 0.18) : .easeOut(duration: 0.18), value: state.isOpen)
    }
}

private struct ScreenshotCard: View {
    @ObservedObject var library: ScreenshotLibrary
    @ObservedObject var state: ScreenshotPanel.State
    let actions: ScreenshotActions
    @State private var contentHeight = 0.0

    private static let radius = 26.0
    private static let inset = 12.0
    private let columns = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]

    var body: some View {
        content
            .modifier(GlassCard(radius: Self.radius))
            .animation(.snappy, value: library.screenshots)
            .animation(.snappy(duration: 0.2), value: state.selection)
            .animation(.snappy(duration: 0.2), value: state.isAdding)
            .animation(.snappy, value: state.copied)
            .animation(.easeOut(duration: 0.15), value: state.dragged)
            .onChange(of: library.screenshots) { _, now in state.selection.keep(now.map(\.id)) }
    }

    @ViewBuilder private var content: some View {
        if library.screenshots.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "photo.on.rectangle.angled")
                    .font(.system(size: 28))
                    .foregroundStyle(.secondary)
                Text("No Screenshots").font(.headline)
                Text("Take one and it appears here.").font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 40)
        } else {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Period.group(library.screenshots), id: \.period) { group in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(group.period.title)
                                .font(.headline)
                                .padding(.leading, 4)
                                .accessibilityAddTraits(.isHeader)
                            LazyVGrid(columns: columns, spacing: 8) {
                                ForEach(group.screenshots) { shot in
                                    ScreenshotCell(
                                        shot: shot, isCopied: state.copied.contains(shot.id),
                                        isPicking: state.isAdding || !state.selection.isEmpty,
                                        isPicked: state.selection.contains(shot.id),
                                        isDragged: state.dragged.contains(shot.id),
                                        radius: Self.radius - Self.inset, actions: actions)
                                }
                            }
                        }
                    }
                }
                .padding(Self.inset)
                .padding(.top, 2)
                .onGeometryChange(for: Double.self) { $0.size.height } action: { contentHeight = $0 }
            }
            .scrollIndicators(.never)
            .scrollBounceBehavior(.basedOnSize)
            .frame(maxHeight: contentHeight > 0 ? contentHeight : nil)
        }
    }

}

private extension Period {
    var title: String {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .week: "Previous 7 Days"
        case .earlier: "Earlier"
        }
    }
}

/// Liquid Glass where the system has it, the older blurred material elsewhere.
private struct GlassCard: ViewModifier {
    let radius: Double

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        // Liquid Glass needs the macOS 26 SDK (Swift 6.2) to compile at all.
        #if compiler(>=6.2)
        if #available(macOS 26, *) {
            content.clipShape(shape).glassEffect(.regular, in: shape)
        } else {
            material(content, shape)
        }
        #else
        material(content, shape)
        #endif
    }

    private func material(_ content: Content, _ shape: RoundedRectangle) -> some View {
        content
            .background(.regularMaterial, in: shape)
            .clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(0.12)))
            .shadow(color: .black.opacity(0.25), radius: 16, y: 6)
    }
}

private struct ScreenshotCell: View {
    let shot: Screenshot
    let isCopied: Bool
    /// Shows that clicking picks this one, and whether it is picked.
    let isPicking: Bool
    let isPicked: Bool
    let isDragged: Bool
    let radius: Double
    let actions: ScreenshotActions
    @State private var isHovered = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        Thumbnail(url: shot.url)
            .overlay(alignment: .bottom) { if isHovered, !isCopied { caption } }
            .overlay { if isCopied { confirmation } }
            .clipShape(shape)
            .overlay(shape.strokeBorder(
                isPicked ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.primary.opacity(0.1)), lineWidth: isPicked ? 3 : 0.5))
            .overlay(alignment: .topTrailing) { if isPicking, !isCopied { mark } }
            .scaleEffect(isPicked ? ScreenshotPanel.pickedScale : 1)
            .opacity(isDragged ? 0.35 : 1)
            .overlay(ScreenshotMouse(shot: shot, actions: actions) { inside in
                withAnimation(.easeOut(duration: 0.12)) { isHovered = inside }
            })
            .transition(.scale(scale: 0.8).combined(with: .opacity))
            .accessibilityElement()
            .accessibilityLabel(
                "\(shot.source == .clipboard ? "Clipboard screenshot" : shot.url.lastPathComponent), \(time)")
            .accessibilityHint("Copies it")
            .accessibilityAddTraits(isPicked ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction(.default) { actions.copy([shot]) }
            .accessibilityAction(named: isPicked ? "Deselect" : "Select") { actions.click(shot, adding: true) }
    }

    private var time: String { shot.date.formatted(.relative(presentation: .named)) }

    private var caption: some View {
        HStack(spacing: 4) {
            Image(systemName: shot.source == .clipboard ? "clipboard" : "folder")
            Text(time).lineLimit(1)
            Spacer(minLength: 0)
            if !isPicking { Image(systemName: "doc.on.doc") }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.top, 20)
        .padding(.bottom, 8)
        .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
        .transition(.opacity)
    }

    private var mark: some View {
        Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
            .font(.system(size: 20, weight: .medium))
            .symbolRenderingMode(.palette)
            .foregroundStyle(.white, isPicked ? Color.accentColor : .white)
            .shadow(color: .black.opacity(0.45), radius: 2)
            .padding(8)
            .transition(.opacity)
    }

    private var confirmation: some View {
        ZStack {
            Color.black.opacity(0.35)
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 30))
                .symbolRenderingMode(.palette)
                .foregroundStyle(.white, Color.accentColor)
        }
        .transition(.opacity)
    }
}

/// Fills its frame and shows the top of tall screenshots, where they are easiest to recognise.
private struct Thumbnail: View {
    let url: URL
    @State private var image: NSImage?

    var body: some View {
        Color.primary.opacity(0.06)
            .aspectRatio(1.5, contentMode: .fit)
            .overlay(alignment: .top) {
                if let image { Image(nsImage: image).resizable().scaledToFill() }
            }
            .clipped()
            .task(id: url) {
                let request = QLThumbnailGenerator.Request(
                    fileAt: url, size: CGSize(width: 320, height: 320), scale: 2, representationTypes: .thumbnail)
                image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).nsImage
                Thumbnails[url] = image
            }
    }
}
