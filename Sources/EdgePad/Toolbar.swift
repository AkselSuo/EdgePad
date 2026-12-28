import EdgePadCore
import SwiftUI

/// The buttons of the top or bottom edge, shown at the bottom of the screen while a finger is on them.
/// The side edges show a level bar instead, see `HUD`. Main thread only.
final class Toolbar {
    static let restDelay = 0.16
    static let width = 380.0
    /// Room around the buttons for their glow and shadow.
    static let margin = 40.0
    static let size = CGSize(width: width + 2 * margin, height: ToolbarView.height + 42 + 2 * margin)

    final class Model: ObservableObject {
        @Published var config = Config()
        @Published var padSize = CGSize(width: 156, height: 96)
        /// The highlighted section. Nil when letting go would do nothing.
        @Published var lit: Int?
        /// The section the label points at. It stays when the finger leaves the edge.
        @Published var labelled = 0
        @Published var pressed = false
        @Published var feedback: Feedback?
        @Published var visible = false
    }

    let model = Model()
    let finger = LiveFingers()
    private var panel: NSPanel?
    private var appear: DispatchWorkItem?
    private var fade: DispatchWorkItem?

    var frame: CGRect? { panel.flatMap { $0.isVisible ? $0.frame : nil } }

    /// A finger landed on a section. A quick tap is over before this shows anything.
    func rest(on index: Int, config: Config) {
        fade?.cancel()
        appear?.cancel()
        if model.config != config { model.config = config }
        model.pressed = false
        model.feedback = nil
        light(index)
        guard !model.visible else { return }
        let work = DispatchWorkItem { [weak self] in self?.show() }
        appear = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.restDelay, execute: work)
    }

    /// Follows the finger. Called for every frame while a zone is held.
    func track(_ point: CGPoint, padSize: CGSize) {
        if model.padSize != padSize { model.padSize = padSize }
        if finger.points != [point] { finger.points = [point] }
    }

    /// The finger moves along the edge. Nil when letting go would do nothing.
    func choose(_ index: Int?) {
        light(index)
        show()
    }

    func press(_ index: Int, _ feedback: Feedback?) {
        light(index)
        model.pressed = true
        model.feedback = feedback
        show()
    }

    /// The finger lifted. What just happened stays readable for a moment.
    func end() {
        appear?.cancel()
        finger.points = []
        guard model.visible else { return }
        fade?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.hide() }
        fade = work
        DispatchQueue.main.asyncAfter(
            deadline: .now() + (model.feedback != nil ? 0.8 : model.pressed ? 0.35 : 0.12), execute: work)
    }

    /// The touch turned out to be a slide on a side edge.
    func hide() {
        appear?.cancel()
        fade?.cancel()
        guard model.visible else { return }
        model.visible = false
        let work = DispatchWorkItem { [weak self] in self?.panel?.orderOut(nil) }
        fade = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35, execute: work)
    }

    /// Gone at once, so that it is never part of a screenshot.
    func vanish() {
        appear?.cancel()
        fade?.cancel()
        model.visible = false
        panel?.orderOut(nil)
    }

    private func light(_ index: Int?) {
        if model.lit != index { model.lit = index }
        if let index, model.labelled != index { model.labelled = index }
    }

    private func show() {
        appear?.cancel()
        fade?.cancel()
        guard !model.visible else { return }
        let panel = panel ?? makePanel()
        self.panel = panel
        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        panel.setFrame(CGRect(origin: CGPoint(x: area.midX - Self.size.width / 2, y: area.minY), size: Self.size), display: true)
        panel.orderFrontRegardless()
        model.visible = true
    }

    private func makePanel() -> NSPanel {
        let panel = HUD.overlayPanel()
        let host = NSHostingView(rootView: LiveToolbarView(model: model, finger: finger))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

private struct LiveToolbarView: View {
    @ObservedObject var model: Toolbar.Model
    let finger: LiveFingers

    var body: some View {
        ToolbarView(config: model.config, padSize: model.padSize, lit: model.lit, labelled: model.labelled,
                    pressed: model.pressed, feedback: model.feedback, finger: finger)
            .padding(Toolbar.margin)
            .opacity(model.visible ? 1 : 0)
            .scaleEffect(model.visible ? 1 : 0.97, anchor: .bottom)
            .animation(.easeOut(duration: model.visible ? 0.14 : 0.3), value: model.visible)
            .accessibilityHidden(true)
    }
}

/// The buttons in the colours of the launch film, with the name of the lit one above them.
struct ToolbarView: View {
    var config: Config
    var padSize: CGSize
    var lit: Int?
    var labelled: Int
    var pressed = false
    var feedback: Feedback?
    var finger: LiveFingers

    static let height = 54.0
    static let light = Color(red: 0.71, green: 0.73, blue: 1)
    static let indigo = Color(red: 0.38, green: 0.41, blue: 0.86)
    static let surface = LinearGradient(
        colors: [Color(red: 0.13, green: 0.135, blue: 0.17).opacity(0.94), Color(red: 0.055, green: 0.058, blue: 0.08).opacity(0.94)],
        startPoint: .top, endPoint: .bottom)

    var body: some View {
        let count = Double(max(config.top.count, 1))
        let shape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        VStack(spacing: 10) {
            CenteredOver(fraction: (Double(labelled) + 0.5) / count) { label }
            HStack(spacing: 0) {
                ForEach(Array(config.top.enumerated()), id: \.offset) { index, action in button(index, action) }
            }
            .background {
                // One highlight that glides from button to button.
                GeometryReader { space in
                    let width = space.size.width / count
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .fill(Self.indigo)
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .fill(Self.light.opacity(pressed ? 0.35 : 0)))
                        .overlay(RoundedRectangle(cornerRadius: 13, style: .continuous)
                            .strokeBorder(Self.light.opacity(0.7), lineWidth: 0.5))
                        .padding(5)
                        .frame(width: width)
                        .offset(x: width * Double(labelled))
                        .opacity(lit == nil ? 0 : 1)
                }
            }
            .frame(height: Self.height)
            .background(Self.surface)
            .overlay {
                FingerGlow(finger: finger) { point, size in
                    CGPoint(x: point.x / padSize.width * size.width,
                            y: (config.toolbarEdge == .top ? (padSize.height - point.y) / config.topHeight
                                : 1 - point.y / config.topHeight) * size.height)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(Self.light.opacity(0.45), lineWidth: 1))
            .shadow(color: Self.indigo.opacity(lit == nil ? 0.15 : pressed ? 0.75 : 0.45), radius: 18)
        }
        .animation(.snappy(duration: 0.18), value: labelled)
        .animation(.easeOut(duration: 0.12), value: lit)
        .animation(.easeOut(duration: 0.12), value: pressed)
        .environment(\.colorScheme, .dark)
    }

    private func button(_ index: Int, _ action: TapAction) -> some View {
        let on = lit == index
        return Image(systemName: on ? feedback?.symbol ?? action.kind.symbol : action.kind.symbol)
            .font(.system(size: 18, weight: .semibold))
            .foregroundStyle(on ? .white : Self.light.opacity(!action.isReady ? 0.25 : lit == nil ? 0.45 : 0.75))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var label: some View {
        Text(text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(.white.opacity(lit == nil ? 0.7 : 1))
            .lineLimit(1)
            .padding(.horizontal, 14)
            .frame(height: 32)
            .background(Self.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Self.light.opacity(0.3), lineWidth: 1))
    }

    private var text: String {
        if let feedback { return feedback.text }
        guard let index = lit, config.top.indices.contains(index) else { return "Let go to cancel" }
        return config.top[index].title
    }
}

/// Centres its content over a point along the width, without letting it stick out at the ends.
private struct CenteredOver: Layout {
    var fraction: Double
    var animatableData: Double {
        get { fraction }
        set { fraction = newValue }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let content = subviews.first?.sizeThatFits(proposal) ?? .zero
        return CGSize(width: proposal.width ?? content.width, height: content.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard let view = subviews.first else { return }
        let width = min(view.sizeThatFits(ProposedViewSize(bounds.size)).width.rounded(.up), bounds.width)
        let x = min(max(bounds.width * fraction - width / 2, 0), bounds.width - width)
        view.place(at: CGPoint(x: bounds.minX + x, y: bounds.minY), proposal: ProposedViewSize(width: width, height: bounds.height))
    }
}

private struct FingerGlow: View {
    @ObservedObject var finger: LiveFingers
    /// Turns a position on the trackpad, in millimetres, into a point in this view.
    let place: (CGPoint, CGSize) -> CGPoint

    var body: some View {
        Canvas { context, size in
            for point in finger.points {
                let center = place(point, size), radius = 26.0
                context.fill(
                    Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)),
                    with: .radialGradient(
                        Gradient(stops: [.init(color: .white.opacity(0.42), location: 0), .init(color: .white.opacity(0.34), location: 0.4),
                                         .init(color: ToolbarView.light.opacity(0.22), location: 0.55), .init(color: .clear, location: 1)]),
                        center: center, startRadius: 0, endRadius: radius))
            }
        }
    }
}
