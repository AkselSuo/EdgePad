import EdgePadCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    @ObservedObject var engine: Engine
    var updates: Updates?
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
                    Picker("Toolbar", selection: $engine.config.toolbarEdge) {
                        Text("Top edge").tag(ToolbarEdge.top)
                        Text("Bottom edge").tag(ToolbarEdge.bottom)
                    }
                    .pickerStyle(.segmented)
                    Stepper("Toolbar buttons: \(engine.config.top.count)", value: topCount, in: Config.topRange)
                    slider("Toolbar depth", $engine.config.topHeight, 5...20, "\(Int(engine.config.topHeight)) mm")
                    slider("Side edge width", $engine.config.sideWidth, 5...20, "\(Int(engine.config.sideWidth)) mm")
                    slider("Ignore palms from", $engine.config.palmSize, Config.palmRange,
                           engine.config.palmLimit == nil ? "Off" : "\(Int(engine.config.palmSize)) mm")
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
                if let updates { UpdateSettings(updates: updates) }
            }
            .formStyle(.grouped)
        }
        // As tall as the screen allows; the options under the trackpad scroll.
        .frame(width: 560, height: min(960, (NSScreen.main?.visibleFrame.height ?? 800) - 40))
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
                ForEach(SlideAction.allCases.filter { $0 != .keyboardBrightness || engine.keyboard != nil }, id: \.self) { Label($0.title, systemImage: $0.symbol).tag($0) }
            }
        case let .top(index) where engine.config.top.indices.contains(index):
            Picker("Toolbar button \(index + 1)", selection: $engine.config.top[index].kind) {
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
                .padding(config.toolbarEdge == .top ? .top : .bottom, top)

                HStack(spacing: 0) {
                    ForEach(Array(config.top.enumerated()), id: \.offset) { index, action in
                        zone(.top(index), action.kind.symbol, !action.isReady, "Toolbar button \(index + 1): \(action.title)")
                            .frame(width: sectionWidth, height: top)
                    }
                }
                .frame(maxHeight: .infinity, alignment: config.toolbarEdge == .top ? .top : .bottom)

                Text(caption)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .allowsHitTesting(false)

                FingerDots(touches: engine.liveTouches, scale: scale)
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

/// Every touch at its real size, with that size next to it. Palms are orange.
private struct FingerDots: View {
    @ObservedObject var touches: LiveTouches
    let scale: Double

    var body: some View {
        Canvas { context, size in
            for touch in touches.all {
                let finger = touch.finger, radius = max(finger.size, 7) * scale / 2
                let center = CGPoint(x: finger.x * scale, y: size.height - finger.y * scale)
                let dot = CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius)
                context.fill(Path(ellipseIn: dot), with: .color((touch.isPalm ? Color.orange : .accentColor).opacity(0.6)))
                guard finger.size > 0 else { continue }
                let text = context.resolve(Text(touch.isPalm ? "Palm, \(Int(finger.size)) mm" : "\(Int(finger.size)) mm").font(.caption))
                let half: CGFloat = text.measure(in: size).width / 2 + 6
                let above = center.y - radius - 12
                let rightmost: CGFloat = size.width - half - 4
                let below: CGFloat = center.y + radius + 12
                let place = CGPoint(x: min(max(center.x, half + 4), rightmost), y: above > 12 ? above : below)
                let plate = CGRect(x: place.x - half, y: place.y - 9, width: 2 * half, height: 18)
                context.fill(Path(roundedRect: plate, cornerRadius: 5), with: .color(Color(nsColor: .windowBackgroundColor).opacity(0.85)))
                context.draw(text, at: place)
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct UpdateSettings: View {
    @ObservedObject var updates: Updates

    var body: some View {
        Section("Updates") {
            LabeledContent {
                if updates.available != nil {
                    Button("Update…", action: updates.check).buttonStyle(.borderedProminent)
                } else {
                    Button("Check Now", action: updates.check)
                }
            } label: {
                Text(updates.available.map { "EdgePad \($0) is available" } ?? "EdgePad \(Updates.version)")
                if updates.available != nil { Text("You have \(Updates.version)") }
            }
            Toggle("Check for updates every day", isOn: $updates.checksAutomatically)
        }
    }
}
