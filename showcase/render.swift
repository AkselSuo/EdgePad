import AVFoundation
import WebKit

// Renders the showcase to files. First run `python3 -m http.server 8765` in this folder.
//   swift render.swift stills <folder> <seconds>...     JPEG stills, 1920 x 1080
//   swift render.swift film <file.mp4> [fps]            the whole film, 1920 x 1080
@MainActor final class Renderer: NSObject, WKNavigationDelegate {
    let view: WKWebView
    private let window: NSWindow

    override init() {
        view = WKWebView(frame: CGRect(x: 0, y: 0, width: 960, height: 540))
        window = NSWindow(contentRect: view.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = view
        super.init()
    }

    /// Browsers don't run script modules from disk, so the folder is served on this Mac.
    func load() async throws {
        view.load(URLRequest(url: URL(string: "http://localhost:8765/index.html?film")!))
        for _ in 0..<150 {
            try await Task.sleep(for: .milliseconds(200))
            if try await view.evaluateJavaScript("window.ready === true") as? Bool == true { return }
        }
        throw NSError(domain: "render", code: 1, userInfo: [NSLocalizedDescriptionKey: "The page did not load. Is `python3 -m http.server 8765` running in this folder?"])
    }

    func frame(_ time: Double, width: Int, height: Int) async throws -> Data {
        let text = try await view.evaluateJavaScript("frame(\(time), \(width), \(height))") as! String
        return Data(base64Encoded: text)!
    }
}

@MainActor func film(_ renderer: Renderer, to file: URL, fps: Int) async throws {
    let width = 1920, height = 1080
    let length = try await renderer.view.evaluateJavaScript("filmLength") as! Double
    try? FileManager.default.removeItem(at: file)
    let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
        AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
        AVVideoCompressionPropertiesKey: [AVVideoAverageBitRateKey: 12_000_000, AVVideoExpectedSourceFrameRateKey: fps],
    ])
    let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
        kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
        kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
    ])
    writer.add(input)
    writer.startWriting()
    writer.startSession(atSourceTime: .zero)
    let count = Int(length * Double(fps)), space = CGColorSpace(name: CGColorSpace.sRGB)!
    for index in 0..<count {
        let data = try await renderer.frame(Double(index) / Double(fps), width: width, height: height)
        let image = NSBitmapImageRep(data: data)!.cgImage!
        var buffer: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, adaptor.pixelBufferPool!, &buffer)
        CVPixelBufferLockBaseAddress(buffer!, [])
        CGContext(
            data: CVPixelBufferGetBaseAddress(buffer!), width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: CVPixelBufferGetBytesPerRow(buffer!), space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        )!.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        CVPixelBufferUnlockBaseAddress(buffer!, [])
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        adaptor.append(buffer!, withPresentationTime: CMTime(value: CMTimeValue(index), timescale: CMTimeScale(fps)))
        if index % (fps * 5) == 0 { print("\(index)/\(count)"); fflush(stdout) }
    }
    input.markAsFinished()
    await writer.finishWriting()
    print("\(writer.status == .completed ? "Wrote" : "Failed") \(file.path)")
}

let arguments = CommandLine.arguments
NSApplication.shared.setActivationPolicy(.accessory)
Task { @MainActor in
    do {
        let renderer = Renderer()
        try await renderer.load()
        if arguments[1] == "film" {
            try await film(renderer, to: URL(fileURLWithPath: arguments[2]), fps: arguments.count > 3 ? Int(arguments[3])! : 60)
        } else {
            for time in arguments.dropFirst(3) {
                let data = try await renderer.frame(Double(time)!, width: 1920, height: 1080)
                try data.write(to: URL(fileURLWithPath: arguments[2]).appendingPathComponent("still-\(time).jpg"))
            }
        }
        exit(0)
    } catch { print("error: \(error)"); exit(1) }
}
NSApplication.shared.run()
