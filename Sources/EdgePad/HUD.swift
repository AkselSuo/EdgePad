import EdgePadCore
import SwiftUI

/// The brief on-screen message. It appears on the edge of the screen that matches the
/// edge of the trackpad.
final class HUD {
    enum Place: Equatable {
        case side(Side)
        /// Above or below the matching part of the screen, like the toolbar on the trackpad.
        case section(Int, of: Int, ToolbarEdge)
    }

    fileprivate final class Model: ObservableObject {
        @Published var feedback = Feedback(symbol: "circle", text: "")
    }

    private let model = Model()
    private var panel: NSPanel?
    private var hide: DispatchWorkItem?

    /// Where the message is on screen, and what it says, while it is visible.
    var showing: (frame: CGRect, feedback: Feedback)? {
        panel.flatMap { $0.isVisible && $0.alphaValue > 0 ? ($0.frame, model.feedback) : nil }
    }

    func show(_ feedback: Feedback, at place: Place) {
        let panel = panel ?? makePanel()
        self.panel = panel
        model.feedback = feedback

        let mouse = NSEvent.mouseLocation
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main else { return }
        let area = screen.visibleFrame
        let frame: CGRect
        switch place {
        case let .side(side):
            let size = CGSize(width: 52, height: 216)
            frame = CGRect(
                x: side == .left ? area.minX + 16 : area.maxX - 16 - size.width,
                y: area.midY - size.height / 2, width: size.width, height: size.height)
        case let .section(index, count, edge):
            let size = CGSize(width: Self.messageWidth(feedback.text), height: 44)
            let center = area.minX + area.width * (Double(index) + 0.5) / Double(count)
            frame = CGRect(
                x: min(max(center - size.width / 2, area.minX + 16), area.maxX - 16 - size.width),
                y: edge == .top ? area.maxY - 12 - size.height : area.minY + 12, width: size.width, height: size.height)
        }
        if panel.frame != frame { panel.setFrame(frame, display: true) }
        panel.alphaValue = 1
        panel.orderFrontRegardless()

        hide?.cancel()
        let work = DispatchWorkItem { [weak panel] in
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.2
                panel?.animator().alphaValue = 0
            }
        }
        hide = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    /// Gone at once, because what it says is no longer true.
    func vanish() {
        hide?.cancel()
        panel?.orderOut(nil)
    }

    /// Measured from the text, because the view itself updates only after this frame.
    static func messageWidth(_ text: String) -> Double {
        let font = NSFont.systemFont(ofSize: 14, weight: .medium)
        let icon = 26.0, spacing = 8.0, padding = 36.0
        return ((text as NSString).size(withAttributes: [.font: font]).width + icon + spacing + padding).rounded(.up)
    }

    /// A see-through window above everything that never takes clicks or focus.
    static func overlayPanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.level = .screenSaver
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        return panel
    }

    private func makePanel() -> NSPanel {
        let panel = Self.overlayPanel()
        let host = NSHostingView(rootView: LiveHUDView(model: model))
        host.sizingOptions = []
        panel.contentView = host
        return panel
    }
}

private struct LiveHUDView: View {
    @ObservedObject var model: HUD.Model
    var body: some View { HUDView(feedback: model.feedback) }
}

struct HUDView: View {
    var feedback: Feedback

    var body: some View {
        if let level = feedback.level { slider(level) } else { message }
    }

    private var message: some View {
        HStack(spacing: 8) {
            Image(systemName: feedback.symbol)
            Text(feedback.text).lineLimit(1).fixedSize()
        }
        .font(.system(size: 14, weight: .medium))
        .padding(.horizontal, 18)
        .frame(maxWidth: .infinity, minHeight: 44)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
    }

    private func slider(_ level: Double) -> some View {
        VStack(spacing: 10) {
            Text(feedback.text)
                .font(.system(size: 13, weight: .medium).monospacedDigit())
            GeometryReader { space in
                ZStack(alignment: .bottom) {
                    Capsule().fill(.primary.opacity(0.15))
                    Capsule().fill(.primary).frame(height: level > 0 ? max(space.size.height * level, 6) : 0)
                }
            }
            .frame(width: 6)
            Image(systemName: feedback.symbol)
                .font(.system(size: 15, weight: .medium))
                .frame(height: 18)
        }
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().strokeBorder(.primary.opacity(0.1)))
    }
}
