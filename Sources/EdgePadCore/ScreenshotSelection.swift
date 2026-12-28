/// Which screenshots are picked in the panel, and what a click or a drag on one of them means.
public struct ScreenshotSelection: Equatable, Sendable {
    public private(set) var ids: Set<String> = []

    public init() {}

    public var isEmpty: Bool { ids.isEmpty }
    public func contains(_ id: String) -> Bool { ids.contains(id) }

    /// Handles a click. Returns false when it is an ordinary click, which copies the screenshot.
    /// Once something is picked, plain clicks keep picking, so a missed Shift doesn't lose it all.
    public mutating func click(_ id: String, adding: Bool) -> Bool {
        guard adding || !ids.isEmpty else { return false }
        if ids.remove(id) == nil { ids.insert(id) }
        return true
    }

    /// A drag that starts on a picked screenshot takes all of them along. With `adding`, the one
    /// under the pointer joins first. Any other screenshot is dragged alone.
    public mutating func drag(_ id: String, adding: Bool) -> Set<String> {
        if adding { ids.insert(id) }
        return ids.contains(id) ? ids : [id]
    }

    public mutating func clear() { ids = [] }

    /// Forgets screenshots that are gone.
    public mutating func keep(_ existing: [String]) {
        let kept = ids.intersection(existing)
        if kept != ids { ids = kept }
    }
}
