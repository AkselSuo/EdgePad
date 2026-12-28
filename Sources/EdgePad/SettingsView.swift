import EdgePadCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var engine: Engine
    @State private var selection: Zone = .top(0)
    @State private var shortcuts: [String] = []

    enum Zone: Hashable {
        case side(Side), top(Int)
    }

    var body: some View {
        VStack(spacing: 0) {
            if !engine.trusted { permission }
            PadView(engine: engine, selection: $selection)
                .padding(.horizontal, 40)
                .padding(.top, 24)
                .padding(.bottom, 4)
            Form {
                Section { zoneSettings }
                Section("Zones") {
                    Stepper("Top sections: \(engine.config.top.count)", value: topCount, in: Config.topRange)
                    slider("Top edge depth", $engine.config.topHeight, 5...20, "\(Int(engine.config.topHeight)) mm")
                    slider("Side edge width", $engine.config.sideWidth, 5...20, "\(Int(engine.config.sideWidth)) mm")
                    slider("Slide speed", $engine.config.sensitivity, 0.5...2.5,
                           "\(Int(engine.config.sensitivity * 100)) %")
                }
                Section("General") {
                    Toggle("Vibrate on each step", isOn: $engine.config.haptics)
                    Picker("Show on screen", selection: $engine.config.display) {
                        Text("Toolbar and level bars").tag(Display.toolbar)
                        Text("Small messages").tag(Display.messages)
                        Text("Nothing").tag(Display.none)
                    }
                    if engine.keyboard != nil {
                        Toggle("Pulse the keyboard backlight", isOn: $engine.config.keyboardLight)
                    }
                    Toggle("Open at login", isOn: Binding(
                        get: { engine.launchesAtLogin }, set: engine.setLaunchesAtLogin))
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
        }
        .frame(width: 560)
        .fixedSize(horizontal: false, vertical: true)
        .task { shortcuts = await Self.loadShortcuts() }
    }

    private var permission: some View {
        HStack(spacing: 12) {
            Image(systemName: "hand.raised.fill").foregroundStyle(.orange)
            Text("Allow EdgePad in Accessibility. Without it, zone taps also click, and media, screenshot and lock actions don't work.")
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button("Allow…", action: engine.askForPermission)
        }
        .padding(14)
        .background(.orange.opacity(0.12))
    }

    private func slider(
        _ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ text: String
    ) -> some View {
        LabeledContent(title) {
            HStack {
                Slider(value: value, in: range).labelsHidden().accessibilityLabel(title).frame(width: 200)
                Text(text).monospacedDigit().foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            }
        }
    }

    private var topCount: Binding<Int> {
        Binding(get: { engine.config.top.count }, set: { count in
            engine.config.setTopCount(count)
            if case let .top(index) = selection, index >= count { selection = .top(count - 1) }
        })
    }

    @ViewBuilder private var zoneSettings: some View {
        switch selection {
        case let .side(side):
            Picker("Slide on the \(side.rawValue) edge",
                   selection: side == .left ? $engine.config.left : $engine.config.right) {
                ForEach(SlideAction.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        case let .top(index) where engine.config.top.indices.contains(index):
            Picker("Tap on top section \(index + 1)", selection: $engine.config.top[index].kind) {
                ForEach(TapAction.Kind.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
            .onChange(of: engine.config.top[index].kind) { engine.config.top[index].value = "" }
            if engine.config.top[index].kind == .openApp {
                LabeledContent("App") {
                    Button(engine.config.top[index].value.isEmpty ? "Choose…" : engine.config.top[index].title) {
                        chooseApp(for: index)
                    }
                }
            } else if engine.config.top[index].kind == .runShortcut {
                Picker("Shortcut", selection: $engine.config.top[index].value) {
                    Text("Choose…").tag("")
                    ForEach(shortcuts, id: \.self) { Text($0).tag($0) }
                }
            }
        case .top: EmptyView()
        }
    }

    private func chooseApp(for index: Int) {
        let panel = NSOpenPanel()
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        panel.allowedContentTypes = [.application]
        if panel.runModal() == .OK, let url = panel.url { engine.config.top[index].value = url.path }
    }

    private static func loadShortcuts() async -> [String] {
        await Task.detached {
            let process = Process(), pipe = Pipe()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
            process.arguments = ["list"]
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return [] }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            return Array(Set(String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))).sorted()
        }.value
    }
}

/// The trackpad, drawn to scale. Click a zone to change it. Touches show up live.
private struct PadView: View {
    @ObservedObject var engine: Engine
    @Binding var selection: SettingsView.Zone

    var body: some View {
        GeometryReader { space in
            let config = engine.config
            let scale = space.size.width / engine.padSize.width
            let side = config.sideWidth * scale
            let top = config.topHeight * scale
            let sectionWidth = space.size.width / Double(config.top.count)

            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 14).fill(.quaternary.opacity(0.5))

                HStack(spacing: 0) {
                    zone(.side(.left), config.left.symbol, config.left == .none, "Left edge: \(config.left.title)")
                        .frame(width: side)
                    Spacer(minLength: 0)
                    zone(.side(.right), config.right.symbol, config.right == .none, "Right edge: \(config.right.title)")
                        .frame(width: side)
                }
                .padding(.top, top)

                HStack(spacing: 0) {
                    ForEach(Array(config.top.enumerated()), id: \.offset) { index, action in
                        zone(.top(index), action.kind.symbol, !action.isReady, "Top section \(index + 1): \(action.title)")
                            .frame(width: sectionWidth, height: top)
                    }
                }

                Text(caption)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)

                FingerDots(fingers: engine.liveFingers, scale: scale)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.2)))
        }
        .aspectRatio(engine.padSize.width / engine.padSize.height, contentMode: .fit)
    }

    private var caption: String {
        if engine.padCount == 0 { return "No trackpad found" }
        return engine.config.enabled ? "Click a zone to change it" : "EdgePad is paused"
    }

    private func zone(_ zone: SettingsView.Zone, _ symbol: String, _ empty: Bool, _ label: String) -> some View {
        let selected = selection == zone
        return Button { selection = zone } label: {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? IconColor.selected : empty ? IconColor.empty : IconColor.normal)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(selected ? Color.accentColor : Color.primary.opacity(0.06))
                .border(.primary.opacity(0.12), width: 0.5)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(label)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private enum IconColor {
        static let selected = Color.white
        static let normal = Color.primary
        static let empty = Color.secondary.opacity(0.6)
    }
}

private struct FingerDots: View {
    @ObservedObject var fingers: LiveFingers
    let scale: Double

    var body: some View {
        Canvas { context, size in
            for point in fingers.points {
                let center = CGPoint(x: point.x * scale, y: size.height - point.y * scale)
                let dot = CGRect(x: center.x - 13, y: center.y - 13, width: 26, height: 26)
                context.fill(Path(ellipseIn: dot), with: .color(.accentColor.opacity(0.6)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
