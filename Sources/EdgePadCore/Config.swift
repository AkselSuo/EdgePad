import Foundation

public enum SlideAction: String, Codable, CaseIterable, Sendable {
    case none, volume, brightness, micLevel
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

    public var enabled = true
    public var left = SlideAction.brightness
    public var right = SlideAction.volume
    public var top = [
        TapAction(.muteSound), TapAction(.muteMic), TapAction(.playPause),
        TapAction(.screenshotArea), TapAction(.missionControl), TapAction(.recentScreenshots),
    ]
    public var sideWidth = 13.0
    public var topHeight = 14.0
    public var sensitivity = 1.25
    public var haptics = true
    public var showHUD = true

    public init() {}

    public mutating func setTopCount(_ count: Int) {
        let count = min(max(count, Self.topRange.lowerBound), Self.topRange.upperBound)
        while top.count > count { top.removeLast() }
        while top.count < count { top.append(TapAction(.none)) }
    }

    public func layout(width: Double, height: Double) -> PadLayout {
        PadLayout(width: width, height: height, sideWidth: sideWidth, topHeight: topHeight, topCount: top.count)
    }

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
