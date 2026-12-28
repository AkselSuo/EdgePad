import AppKit
import CoreServices
import EdgePadCore
import UniformTypeIdentifiers

/// Collects recent screenshots: the ones saved as files, and the ones that only went to the
/// clipboard, which it has to notice at the moment they are taken.
final class ScreenshotLibrary: ObservableObject {
    static let limit = 30

    @Published private(set) var screenshots: [Screenshot] = []

    private let pasteboard: NSPasteboard
    private let store: ClipboardStore
    private let queue = DispatchQueue(label: "EdgePad screenshots", qos: .userInitiated)
    private let savedFolder: URL
    private var timer: Timer?
    private var folderWatch: DispatchSourceFileSystemObject?
    private var isCollecting = false
    private var isShowing = false
    private var lastChange = -1
    /// What Spotlight found last. Main thread only.
    private var elsewhere: [Screenshot] = []

    init(
        pasteboard: NSPasteboard = .general,
        folder: URL = URL.applicationSupportDirectory.appendingPathComponent("EdgePad/Screenshots"),
        savedFolder: URL = ScreenshotLibrary.systemFolder
    ) {
        self.savedFolder = savedFolder
        self.pasteboard = pasteboard
        store = ClipboardStore(folder: folder)
    }

    func setCollecting(_ on: Bool) {
        guard on != isCollecting else { return }
        isCollecting = on
        if on { queue.async { [store] in store.prune() } }
        updateTimer()
    }

    /// While the list is on screen it follows new screenshots as they are taken.
    func setShowing(_ on: Bool) {
        guard on != isShowing else { return }
        isShowing = on
        updateTimer()
        if on {
            refresh()
            searchSpotlight()
            watchSavedFolder()
        } else {
            folderWatch?.cancel()
            folderWatch = nil
        }
    }

    private func updateTimer() {
        timer?.invalidate()
        timer = nil
        guard isCollecting || isShowing else { return }
        checkClipboard()
        let interval = isShowing ? 0.2 : 0.75
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            self?.checkClipboard()
        }
        timer.tolerance = interval / 4
        self.timer = timer
    }

    private func watchSavedFolder() {
        // Off the main thread, because macOS may stop here to ask for access to the folder.
        queue.async { [weak self, savedFolder] in
            let descriptor = open(savedFolder.path, O_EVTONLY)
            guard descriptor >= 0 else { return }
            let watch = DispatchSource.makeFileSystemObjectSource(
                fileDescriptor: descriptor, eventMask: .write, queue: .main)
            watch.setEventHandler { self?.refresh() }
            watch.setCancelHandler { Darwin.close(descriptor) }
            watch.resume()
            DispatchQueue.main.async {
                guard let self, self.isShowing, self.folderWatch == nil else { return watch.cancel() }
                self.folderWatch = watch
            }
        }
    }

    /// Reading the change count is free. The content is read only when it looks like a screenshot.
    func checkClipboard() {
        guard pasteboard.changeCount != lastChange else { return }
        lastChange = pasteboard.changeCount
        guard ClipboardRule.looksLikeScreenshot((pasteboard.types ?? []).map(\.rawValue)) else { return }
        let png = pasteboard.data(forType: .png)
        guard let data = png ?? pasteboard.data(forType: .tiff) else { return }
        queue.async { [store] in
            guard let data = png ?? NSBitmapImageRep(data: data)?.representation(using: .png, properties: [:])
            else { return }
            try? store.add(png: data)
            let collected = store.all()
            DispatchQueue.main.async {
                self.screenshots = Screenshot.recent(collected, self.screenshots, limit: Self.limit)
            }
        }
    }

    /// The first call makes macOS ask for access to the screenshot folder, usually the Desktop.
    func refresh() {
        checkClipboard()
        queue.async { [store, savedFolder, elsewhere] in
            let found = Screenshot.recent(
                store.all(), Self.saved(in: savedFolder),
                elsewhere.filter { FileManager.default.fileExists(atPath: $0.url.path) }, limit: Self.limit)
            DispatchQueue.main.async { if self.screenshots != found { self.screenshots = found } }
        }
    }

    /// Can take seconds, so it stays off the queue that new screenshots wait on.
    private func searchSpotlight() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let found = Self.inSpotlight()
            DispatchQueue.main.async {
                self?.elsewhere = found
                self?.refresh()
            }
        }
    }

    /// For drawing the panel without the user's own files.
    func showOnlyClipboard() { screenshots = store.all() }

    func copy(_ screenshot: Screenshot) -> Bool {
        guard let data = try? Data(contentsOf: screenshot.url) else { return false }
        pasteboard.clearContents()
        let copied: Bool
        if screenshot.url.pathExtension.lowercased() == "png" {
            copied = pasteboard.setData(data, forType: .png)
        } else if let image = NSImage(data: data) {
            copied = pasteboard.writeObjects([image])
        } else {
            copied = false
        }
        lastChange = pasteboard.changeCount // not a new screenshot
        return copied
    }

    /// Several go on the clipboard as files, because most apps paste only one picture.
    func copy(_ screenshots: [Screenshot]) -> Bool {
        if screenshots.count == 1 { return copy(screenshots[0]) }
        pasteboard.clearContents()
        let copied = pasteboard.writeObjects(screenshots.map { $0.url as NSURL })
        lastChange = pasteboard.changeCount
        return copied
    }

    func trash(_ screenshot: Screenshot) {
        guard (try? FileManager.default.trashItem(at: screenshot.url, resultingItemURL: nil)) != nil
        else { return NSSound.beep() }
        screenshots.removeAll { $0.id == screenshot.id }
    }

    // MARK: Saved files

    /// Where macOS saves screenshots.
    static var systemFolder: URL {
        let setting = UserDefaults(suiteName: "com.apple.screencapture")?.string(forKey: "location")
        return setting.map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath) } ?? .desktopDirectory
    }

    private static func saved(in folder: URL) -> [Screenshot] {
        let keys: Set<URLResourceKey> = [.creationDateKey, .contentTypeKey]
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? []
        return urls.compactMap { url in
            guard getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", nil, 0, 0, 0) > 0,
                  let values = try? url.resourceValues(forKeys: keys),
                  values.contentType?.conforms(to: .image) == true, let date = values.creationDate
            else { return nil }
            return Screenshot(url: url, date: date, source: .file)
        }
    }

    /// Finds screenshots that were moved elsewhere, in the folders EdgePad may read.
    private static func inSpotlight() -> [Screenshot] {
        let text = "kMDItemIsScreenCapture == 1 && kMDItemContentTypeTree == 'public.image'"
        guard let query = MDQueryCreate(nil, text as CFString, nil, nil),
              MDQueryExecute(query, CFOptionFlags(kMDQuerySynchronous.rawValue))
        else { return [] }
        return (0..<MDQueryGetResultCount(query)).compactMap { index in
            guard let raw = MDQueryGetResultAtIndex(query, index) else { return nil }
            let item = Unmanaged<MDItem>.fromOpaque(raw).takeUnretainedValue()
            guard let path = MDItemCopyAttribute(item, kMDItemPath) as? String,
                  let date = MDItemCopyAttribute(item, kMDItemContentCreationDate) as? Date
            else { return nil }
            return Screenshot(url: URL(fileURLWithPath: path), date: date, source: .file)
        }
    }
}
