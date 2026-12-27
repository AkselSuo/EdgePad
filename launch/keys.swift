// Draws the symbols on a Mac's keys, and the Apple logo, from the system's own SF Symbols.
// swift keys.swift assets/keys
import AppKit
let folder = CommandLine.arguments[1]
let symbols = ["sun.min.fill": "dim", "sun.max.fill": "bright", "rectangle.3.group.fill": "mission", "magnifyingglass": "search", "mic.fill": "mic", "moon.fill": "moon", "backward.fill": "back", "playpause.fill": "play", "forward.fill": "next",
               "speaker.slash.fill": "mute", "speaker.wave.1.fill": "quiet", "speaker.wave.3.fill": "loud", "globe": "globe", "command": "command", "option": "option", "control": "control",
               "arrowtriangle.left.fill": "left", "arrowtriangle.right.fill": "right", "arrowtriangle.up.fill": "up", "arrowtriangle.down.fill": "down", "apple.logo": "apple"]
for (symbol, name) in symbols {
    let big = name == "apple", points: CGFloat = big ? 900 : 180
    guard let image = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: points, weight: .medium).applying(.init(paletteColors: [.white]))) else { print("missing", symbol); exit(1) }
    let size = NSSize(width: ceil(image.size.width), height: ceil(image.size.height))
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
    image.draw(in: NSRect(origin: .zero, size: size)); NSGraphicsContext.restoreGraphicsState()
    try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    print(name, Int(size.width), Int(size.height))
}
