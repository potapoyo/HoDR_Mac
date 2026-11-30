import AppKit
import Foundation

// Render at each resolution to retain sharp edges and system emoji detail.
let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16), ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32), ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128), ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256), ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512), ("icon_512x512@2x.png", 1024)
]
for (name, size) in sizes {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fatalError("Cannot create icon bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    let shape = NSBezierPath(roundedRect: NSRect(x: 52, y: 52, width: 920, height: 920), xRadius: 220, yRadius: 220)
    let gradient = NSGradient(starting: NSColor(red: 0.11, green: 0.36, blue: 0.67, alpha: 1), ending: NSColor(red: 0.05, green: 0.14, blue: 0.31, alpha: 1))!
    gradient.draw(in: shape, angle: 90)
    func drawEmoji(_ emoji: String, size: CGFloat, center: NSPoint) {
        let font = NSFont(name: "AppleColorEmoji", size: size) ?? NSFont.systemFont(ofSize: size)
        let text = NSAttributedString(string: emoji, attributes: [.font: font])
        let dimensions = text.size()
        text.draw(at: NSPoint(x: center.x - dimensions.width / 2, y: center.y - dimensions.height / 2))
    }
    drawEmoji("🚙", size: 590, center: NSPoint(x: 440, y: 440))
    // A light badge separates the camera from the car at small sizes.
    NSColor.white.withAlphaComponent(0.96).setFill()
    NSBezierPath(ovalIn: NSRect(x: 594, y: 574, width: 304, height: 304)).fill()
    drawEmoji("📷", size: 220, center: NSPoint(x: 746, y: 727))
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else { fatalError("Cannot encode icon") }
    try data.write(to: destination.appendingPathComponent(name))
}
