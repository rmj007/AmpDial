// Draws AmpDial's app icon: an original, generic volume dial. No outside artwork is used.
//
//   swift scripts/make-icon.swift <output dir>
//
// Writes <output dir>/AppIcon.iconset, which build-app.sh turns into AppIcon.icns.

import AppKit

func fail(_ message: String) -> Never {
    FileHandle.standardError.write(Data("make-icon: \(message)\n".utf8))
    exit(1)
}

guard CommandLine.arguments.count == 2 else { fail("usage: make-icon.swift <output dir>") }
let iconset = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")

/// Everything is laid out on a 1024-point canvas and scaled, so all sizes match.
func drawIcon() {
    // Apple's macOS icon grid: an 824-point rounded square centred on the canvas.
    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    NSGradient(starting: NSColor(srgbRed: 0.11, green: 0.24, blue: 0.33, alpha: 1),
               ending: NSColor(srgbRed: 0.05, green: 0.10, blue: 0.16, alpha: 1))!.draw(in: tile, angle: -90)

    let centre = NSPoint(x: 512, y: 512)
    // Level ring: from 7 o'clock (225°) clockwise over 270°, filled to about 60 %.
    let level = 0.6
    func ring(from start: Double, to end: Double, _ color: NSColor) {
        let path = NSBezierPath()
        path.appendArc(withCenter: centre, radius: 300, startAngle: 225 - 270 * start, endAngle: 225 - 270 * end, clockwise: true)
        path.lineWidth = 46
        path.lineCapStyle = .round
        color.setStroke()
        path.stroke()
    }
    ring(from: 0, to: 1, NSColor(white: 1, alpha: 0.16))
    ring(from: 0, to: level, NSColor(srgbRed: 0.98, green: 0.69, blue: 0.25, alpha: 1))

    // The dial.
    let dial = NSBezierPath(ovalIn: NSRect(x: centre.x - 215, y: centre.y - 215, width: 430, height: 430))
    NSGradient(starting: NSColor(white: 0.97, alpha: 1), ending: NSColor(white: 0.74, alpha: 1))!.draw(in: dial, angle: -90)

    // Pointer, aimed at the end of the filled part of the ring.
    let angle = (225 - 270 * level) * Double.pi / 180
    func point(_ radius: Double) -> NSPoint {
        NSPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
    }
    let pointer = NSBezierPath()
    pointer.move(to: point(95))
    pointer.line(to: point(170))
    pointer.lineWidth = 40
    pointer.lineCapStyle = .round
    NSColor(srgbRed: 0.07, green: 0.15, blue: 0.22, alpha: 1).setStroke()
    pointer.stroke()
}

func png(pixels: Int) -> Data {
    guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                     bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                     colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: rep)
    else { fail("could not create a \(pixels)-pixel bitmap") }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.cgContext.scaleBy(x: CGFloat(pixels) / 1024, y: CGFloat(pixels) / 1024)
    drawIcon()
    NSGraphicsContext.restoreGraphicsState()
    guard let data = rep.representation(using: .png, properties: [:]) else { fail("PNG encoding failed") }
    return data
}

do {
    try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
    for points in [16, 32, 128, 256, 512] {
        try png(pixels: points).write(to: iconset.appendingPathComponent("icon_\(points)x\(points).png"))
        try png(pixels: points * 2).write(to: iconset.appendingPathComponent("icon_\(points)x\(points)@2x.png"))
    }
} catch {
    fail("could not write the icon files: \(error.localizedDescription)")
}
