import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1]).appendingPathComponent("AppIcon.iconset")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
for pointSize in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = pointSize * scale
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels,
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let factor = CGFloat(pixels) / 1024
        NSGraphicsContext.current!.cgContext.scaleBy(x: factor, y: factor)
        func tile(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> NSBezierPath {
            NSBezierPath(roundedRect: NSRect(x: x, y: y, width: w, height: h), xRadius: r, yRadius: r)
        }
        let base = tile(92, 92, 840, 840, 196)
        NSGradient(starting: NSColor(srgbRed: 0.07, green: 0.11, blue: 0.33, alpha: 1),
                   ending: NSColor(srgbRed: 0.19, green: 0.41, blue: 0.94, alpha: 1))!.draw(in: base, angle: 65)
        NSColor.white.withAlphaComponent(0.4).setFill()
        tile(212, 248, 270, 180, 44).fill()
        tile(536, 248, 270, 180, 44).fill()
        NSColor.white.setFill()
        tile(212, 481, 594, 285, 54).fill()
        NSColor(srgbRed: 1, green: 0.28, blue: 0.32, alpha: 1).setFill()
        let dot = NSBezierPath(ovalIn: NSRect(x: 143, y: 576, width: 245, height: 245))
        dot.fill()
        let cross = NSBezierPath()
        for y in [CGFloat(651), 746] {
            cross.move(to: NSPoint(x: 218, y: y))
            cross.line(to: NSPoint(x: 313, y: 1397-y))
        }
        cross.lineWidth = 31
        cross.lineCapStyle = .round
        NSColor.white.setStroke()
        cross.stroke()
        NSGraphicsContext.restoreGraphicsState()
        let suffix = scale == 1 ? "" : "@2x"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appendingPathComponent("icon_\(pointSize)x\(pointSize)\(suffix).png"))
    }
}
