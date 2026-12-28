import Foundation

public enum SlideAction: String, Codable, CaseIterable, Sendable {
    case none, volume, brightness, micLevel, keyboardBrightness
}

public struct TapAction: Codable, Equatable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case none, muteSound, muteMic, muteAll, playPause, nextTrack, previousTrack
        case screenshotArea, screenshotScreen, screenshotTools, recentScreenshots
        case missionControl, showDesktop, lockScreen, displaySleep
        case openApp, runShortcut
    }

    public var kind: Kind
    /// The app path for `openApp`, the shortcut name for `runShortcut`.
    public var value: String

    public init(_ kind: Kind, value: String = "") { self.kind = kind; self.value = value }

    public var isReady: Bool {
        switch kind {
        case .none: false
        case .openApp, .runShortcut: !value.isEmpty
        default: true
        }
    }
}

public struct Config: Codable, Equatable, Sendable {
    public static let topRange = 1...6
    /// Touch widths in mm. A fingertip is about 7 to 10. The upper end turns palm detection off.
    public static let palmRange = 10.0...30.0

    public var enabled = true
    public var left = SlideAction.brightness
    public var right = SlideAction.volume
    public var top = [
        TapAction(.muteSound), TapAction(.muteMic), TapAction(.playPause),
        TapAction(.screenshotArea), TapAction(.missionControl), TapAction(.recentScreenshots),
    ]
    public var toolbarEdge = ToolbarEdge.top
    public var sideWidth = 13.0
    public var topHeight = 14.0
    public var palmSize = 14.0
    public var sensitivity = 1.25
    public var haptics = true
    public var display = Display.toolbar
    public var keyboardLight = false

    public init() {}

    private enum OldKeys: String, CodingKey { case showHUD }

    /// Settings saved by an older version lack the newer keys, so each one falls back to its default.
    public init(from decoder: Decoder) throws {
        let saved = try decoder.container(keyedBy: CodingKeys.self)
        func value<T: Decodable>(_ key: CodingKeys, _ fallback: T) -> T {
            (try? saved.decodeIfPresent(T.self, forKey: key)) ?? fallback
        }
        self.init()
        enabled = value(.enabled, enabled)
        left = value(.left, left)
        right = value(.right, right)
        top = value(.top, top)
        toolbarEdge = value(.toolbarEdge, toolbarEdge)
        sideWidth = value(.sideWidth, sideWidth)
        topHeight = value(.topHeight, topHeight)
        palmSize = value(.palmSize, palmSize)
        sensitivity = value(.sensitivity, sensitivity)
        haptics = value(.haptics, haptics)
        let hidden = try? decoder.container(keyedBy: OldKeys.self).decodeIfPresent(Bool.self, forKey: .showHUD) == false
        display = value(.display, hidden == true ? .none : display)
        keyboardLight = value(.keyboardLight, keyboardLight)
    }

    public mutating func setTopCount(_ count: Int) {
        let count = min(max(count, Self.topRange.lowerBound), Self.topRange.upperBound)
        while top.count > count { top.removeLast() }
        while top.count < count { top.append(TapAction(.none)) }
    }

    public func layout(width: Double, height: Double) -> PadLayout {
        PadLayout(
            width: width, height: height, sideWidth: sideWidth, topHeight: topHeight, topCount: top.count, toolbarEdge: toolbarEdge)
    }

    /// Touches at least this wide are palms. Nil when they are not looked for.
    public var palmLimit: Double? { palmSize < Self.palmRange.upperBound ? palmSize : nil }

    /// Keeps only the parts of a hit that have something to do.
    public func active(_ hit: Hit) -> Hit? {
        var hit = hit
        if let index = hit.top, !top.indices.contains(index) || !top[index].isReady { hit.top = nil }
        if let side = hit.side, slide(for: side) == .none { hit.side = nil }
        return hit == Hit() ? nil : hit
    }

    /// Clipboard screenshots are collected only while a section can show them.
    public var collectsScreenshots: Bool { enabled && top.contains { $0.kind == .recentScreenshots } }

    public func slide(for side: Side) -> SlideAction { side == .left ? left : right }
}
