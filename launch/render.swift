import AVFoundation
import WebKit

// Renders the launch film. First run `python3 -m http.server 8766` in this folder.
//   render stills <folder> <width> <passes> <seconds>...
//   render part <file.mp4> <width> <passes> <from> <to>      one part of the film, 60 fps, no sound
//   render join <film.mp4> <sound.wav> <part.mp4>...         the parts and the sound in one file (- for no sound)
let arguments = CommandLine.arguments, fps = 60
func fail(_ text: String) -> Error { NSError(domain: "render", code: 1, userInfo: [NSLocalizedDescriptionKey: text]) }

@MainActor final class Renderer {
    let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 960, height: 540)), window: NSWindow
    let width: Int, passes: Int
    init(width: Int, passes: Int) {
        self.width = width; self.passes = passes
        window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
    }
    func load() async throws {
        view.load(URLRequest(url: URL(string: "http://localhost:8766/index.html?w=\(width)&n=\(passes)")!, cachePolicy: .reloadIgnoringLocalCacheData))
        for _ in 0..<150 {
            try await Task.sleep(for: .milliseconds(200))
            if try await view.evaluateJavaScript("window.ready === true") as? Bool == true { return }
        }
        throw fail("The page did not load. Is the server running in this folder?")
    }
    func frame(_ time: Double) async throws -> Data { Data(base64Encoded: try await view.evaluateJavaScript("frame(\(time), \(fps))") as! String)! }
}

@MainActor func part(_ r: Renderer, to file: URL, from: Double, until: Double) async throws {
    let width = r.width, height = r.width * 9 / 16
    try? FileManager.default.removeItem(at: file)
    let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoColorPropertiesKey: [AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2, AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2, AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2],
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: width * height * 14, AVVideoExpectedSourceFrameRateKey: fps, AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height])
    writer.add(input); writer.startWriting(); writer.startSession(atSourceTime: .zero)
    let first = Int((from * Double(fps)).rounded()), last = Int((until * Double(fps)).rounded())
    for index in first..<last {
        let image = NSBitmapImageRep(data: try await r.frame(Double(index) / Double(fps)))!.cgImage!
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer); CVPixelBufferLockBaseAddress(buffer!, [])
        CGContext(data: CVPixelBufferGetBaseAddress(buffer!), width: width, height: height, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: image.colorSpace!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(3)) }
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(index - first), timescale: CMTimeScale(fps)))
        if (index - first) % 60 == 0 { print("\(index - first)/\(last - first)"); fflush(stdout) }
    }
    input.markAsFinished(); writer.endSession(atSourceTime: CMTime(value: CMTimeValue(last - first), timescale: CMTimeScale(fps))); await writer.finishWriting()
    guard writer.status == .completed else { throw writer.error ?? fail("Could not write \(file.path)") }
    print("Wrote \(file.path)")
}

func join(_ film: URL, sound: URL, parts: [URL]) async throws {
    let all = AVMutableComposition(), video = all.addMutableTrack(withMediaType: .video, preferredTrackID: 1)!, quiet = sound.lastPathComponent == "-"
    var end = CMTime.zero
    for part in parts { let a = AVURLAsset(url: part), length = try await a.load(.duration); try video.insertTimeRange(CMTimeRange(start: .zero, duration: length), of: try await a.loadTracks(withMediaType: .video)[0], at: end); end = end + length }
    if !quiet { let audio = all.addMutableTrack(withMediaType: .audio, preferredTrackID: 2)!, s = AVURLAsset(url: sound); try audio.insertTimeRange(CMTimeRange(start: .zero, duration: end), of: try await s.loadTracks(withMediaType: .audio)[0], at: .zero) }
    try? FileManager.default.removeItem(at: film)
    let export = AVAssetExportSession(asset: all, presetName: AVAssetExportPresetPassthrough)!; export.shouldOptimizeForNetworkUse = true
    try await export.export(to: film, as: .mp4); print("Wrote \(film.path), \(end.seconds) s")
}

NSApplication.shared.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        let file = URL(fileURLWithPath: arguments[2])
        if arguments[1] == "join" { try await join(file, sound: URL(fileURLWithPath: arguments[3]), parts: arguments.dropFirst(4).map { URL(fileURLWithPath: $0) }); exit(0) }
        let r = Renderer(width: Int(arguments[3])!, passes: Int(arguments[4])!); try await r.load()
        if arguments[1] == "part" { try await part(r, to: file, from: Double(arguments[5])!, until: Double(arguments[6])!) }
        else { for t in arguments.dropFirst(5) { try await r.frame(Double(t)!).write(to: file.appendingPathComponent("still-\(t).jpg")) } }
        exit(0)
    } catch { print("error: \(error)"); exit(1) }
}
NSApplication.shared.run()
