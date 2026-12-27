import AppKit

// Draws the app icon: a trackpad with its edges lit. Usage: swift icon.swift <out.iconset>
let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for (points, scale) in [16, 32, 128, 256, 512].flatMap({ p in [1, 2].map { (p, $0) } }) {
    let pixels = points * scale, s = Double(pixels) / 1024
    let bitmap = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    func fill(_ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ color: NSColor) {
        color.setFill()
        NSBezierPath(roundedRect: NSRect(x: x * s, y: y * s, width: w * s, height: h * s), xRadius: r * s, yRadius: r * s).fill()
    }
    fill(100, 100, 824, 824, 185, NSColor(red: 0.11, green: 0.13, blue: 0.17, alpha: 1))
    fill(212, 312, 600, 400, 56, NSColor(white: 1, alpha: 0.14))
    let accent = NSColor(red: 0.36, green: 0.78, blue: 0.98, alpha: 1)
    fill(244, 352, 28, 230, 14, accent)
    fill(752, 352, 28, 230, 14, accent)
    for i in 0..<5 { fill(244 + Double(i) * 109, 640, 100, 28, 14, accent) }
    try bitmap.representation(using: .png, properties: [:])!
        .write(to: folder.appendingPathComponent("icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"))
}
