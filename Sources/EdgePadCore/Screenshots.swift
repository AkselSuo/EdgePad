import CryptoKit
import Foundation
import UniformTypeIdentifiers

public struct Screenshot: Identifiable, Equatable, Sendable {
    public enum Source: Sendable { case clipboard, file }
    public var url: URL
    public var date: Date
    public var source: Source
    public var id: String { url.path }

    public init(url: URL, date: Date, source: Source) { self.url = url; self.date = date; self.source = source }

    /// Newest first, without duplicates.
    public static func recent(_ lists: [Screenshot]..., limit: Int) -> [Screenshot] {
        var seen = Set<String>()
        return Array(lists.joined().sorted { $0.date > $1.date }.filter { seen.insert($0.id).inserted }.prefix(limit))
    }
}

public enum Period: Int, CaseIterable, Sendable {
    case today, yesterday, week, earlier

    public init(_ date: Date, now: Date, calendar: Calendar) {
        let days = calendar.dateComponents(
            [.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
        self = days <= 0 ? .today : days == 1 ? .yesterday : days <= 7 ? .week : .earlier
    }

    /// Splits screenshots into the periods that have any, keeping their order.
    public static func group(
        _ screenshots: [Screenshot], now: Date = Date(), calendar: Calendar = .current
    ) -> [(period: Period, screenshots: [Screenshot])] {
        let groups = Dictionary(grouping: screenshots) { Period($0.date, now: now, calendar: calendar) }
        return allCases.compactMap { period in groups[period].map { (period, $0) } }
    }
}

/// Decides whether something copied is a screenshot. A screenshot is an image and nothing
/// else, while an image copied in a browser or Finder also carries text, a link or a file.
public enum ClipboardRule {
    public static func looksLikeScreenshot(_ types: [String]) -> Bool {
        guard types.contains(UTType.png.identifier) || types.contains(UTType.tiff.identifier) else { return false }
        return !types.contains { type in
            // Markers that password managers and similar apps put on private content.
            if type.hasPrefix("org.nspasteboard.") || type.hasPrefix("org.chromium.") { return true }
            guard let type = UTType(type) else { return false }
            return type.conforms(to: .text) || type.conforms(to: .url) || type.conforms(to: .pdf)
        }
    }
}

/// Clipboard screenshots, kept in a private folder because macOS forgets them at the next copy.
public struct ClipboardStore: Sendable {
    public static let maxCount = 50
    public static let maxAge: TimeInterval = 7 * 24 * 3600

    public let folder: URL
    public init(folder: URL) { self.folder = folder }

    /// Saves a PNG. The same picture copied twice is kept once and moves to the front.
    public func add(png: Data, at date: Date = Date()) throws {
        let files = FileManager.default
        try files.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let hash = SHA256.hash(data: png).prefix(12).map { String(format: "%02x", $0) }.joined()
        let url = folder.appendingPathComponent("\(hash).png")
        if !files.fileExists(atPath: url.path) {
            try png.write(to: url, options: .atomic)
        }
        try files.setAttributes([.modificationDate: date, .posixPermissions: 0o600], ofItemAtPath: url.path)
        prune(now: date)
    }

    public func all() -> [Screenshot] {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        return urls.filter { $0.pathExtension == "png" }.compactMap { url in
            guard let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            else { return nil }
            return Screenshot(url: url, date: date, source: .clipboard)
        }.sorted { $0.date > $1.date }
    }

    public func prune(now: Date = Date()) {
        for (index, shot) in all().enumerated()
        where index >= Self.maxCount || now.timeIntervalSince(shot.date) > Self.maxAge {
            try? FileManager.default.removeItem(at: shot.url)
        }
    }
}
