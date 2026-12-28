import Foundation
import Testing
@testable import EdgePadCore

@Suite struct ScreenshotTests {
    private func withStore(_ body: (ClipboardStore) throws -> Void) rethrows {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("edgepad-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        try body(ClipboardStore(folder: folder))
    }

    @Test func onlyPlainImagesCountAsScreenshots() {
        #expect(ClipboardRule.looksLikeScreenshot(["public.png", "Apple PNG pasteboard type", "public.tiff"]))
        #expect(ClipboardRule.looksLikeScreenshot(["public.png", "com.apple.is-remote-clipboard"]))
        #expect(!ClipboardRule.looksLikeScreenshot(["public.utf8-plain-text"]))
        #expect(!ClipboardRule.looksLikeScreenshot(["public.png", "public.html"]))
        #expect(!ClipboardRule.looksLikeScreenshot(["public.tiff", "public.file-url", "public.utf8-plain-text"]))
        #expect(!ClipboardRule.looksLikeScreenshot(["public.png", "org.nspasteboard.ConcealedType"]))
        #expect(!ClipboardRule.looksLikeScreenshot([]))
    }

    @Test func samePictureIsKeptOnceWithTheLatestDate() throws {
        try withStore { store in
            let start = Date(timeIntervalSince1970: 1_000_000)
            try store.add(png: Data([1]), at: start)
            try store.add(png: Data([2]), at: start + 10)
            try store.add(png: Data([1]), at: start + 20)
            #expect(store.all().map(\.date) == [start + 20, start + 10])
        }
    }

    @Test func oldAndSurplusPicturesAreRemoved() throws {
        try withStore { store in
            let start = Date(timeIntervalSince1970: 1_000_000)
            for index in 0..<(ClipboardStore.maxCount + 5) {
                try store.add(png: Data([UInt8(index)]), at: start + Double(index))
            }
            #expect(store.all().count == ClipboardStore.maxCount)
            try store.add(png: Data([255]), at: start + ClipboardStore.maxAge + 1000)
            #expect(store.all().count == 1)
        }
    }

    @Test func picturesArePrivateToTheUser() throws {
        try withStore { store in
            try store.add(png: Data([1]))
            for (path, mode) in [(store.folder.path, 0o700), (store.all()[0].url.path, 0o600)] {
                #expect(try FileManager.default.attributesOfItem(atPath: path)[.posixPermissions] as? Int == mode)
            }
        }
    }

    @Test func groupsByCalendarDay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 20 * 86400 + 3600) // 01:00
        let hoursAgo: [Double] = [0.5, 2, 24, 26, 24 * 7, 24 * 9]
        let shots = hoursAgo.map {
            Screenshot(url: URL(fileURLWithPath: "/\($0)"), date: now - $0 * 3600, source: .file)
        }
        let groups = Period.group(shots, now: now, calendar: calendar)
        #expect(groups.map(\.period) == [.today, .yesterday, .week, .earlier])
        #expect(groups.map(\.screenshots.count) == [1, 2, 2, 1])
    }

    @Test func recentMergesNewestFirst() {
        func shot(_ name: String, _ time: Double, _ source: Screenshot.Source) -> Screenshot {
            Screenshot(url: URL(fileURLWithPath: "/\(name)"), date: Date(timeIntervalSince1970: time), source: source)
        }
        let result = Screenshot.recent(
            [shot("a", 1, .clipboard), shot("b", 5, .clipboard)], [shot("c", 3, .file), shot("c", 3, .file)], limit: 2)
        #expect(result.map(\.url.lastPathComponent) == ["b", "c"])
    }
}

@Suite struct SelectionTests {
    private func picked(_ ids: String...) -> ScreenshotSelection {
        var selection = ScreenshotSelection()
        for id in ids { _ = selection.click(id, adding: true) }
        return selection
    }

    @Test func plainClickCopiesUntilSomethingIsPicked() {
        var selection = ScreenshotSelection()
        let copies = !selection.click("a", adding: false)
        #expect(copies && selection.isEmpty)
        selection = picked("a")
        let keepsPicking = selection.click("b", adding: false)
        #expect(keepsPicking && selection.ids == ["a", "b"])
        _ = selection.click("a", adding: true)
        _ = selection.click("b", adding: false)
        let copiesAgain = !selection.click("b", adding: false)
        #expect(copiesAgain && selection.isEmpty)
    }
    @Test func draggingAPickedOneTakesAllAndAnotherGoesAlone() {
        var selection = picked("a", "b")
        let all = selection.drag("a", adding: false), alone = selection.drag("c", adding: false)
        #expect(all == ["a", "b"] && alone == ["c"] && selection.ids == ["a", "b"])
        let joined = selection.drag("c", adding: true)
        #expect(joined == ["a", "b", "c"] && selection.ids == joined)
    }
    @Test func forgetsScreenshotsThatAreGone() {
        var selection = picked("a", "b")
        selection.keep(["b", "c"])
        #expect(selection.ids == ["b"])
    }
}
