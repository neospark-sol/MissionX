import AppKit

@main struct OfficeVisionTests {
    static func main() throws {
        var checks = 0
        func check(_ value: Bool, _ reason: String) {
            precondition(value, reason)
            checks += 1
        }
        let frame = CGRect(x: -1700, y: 60, width: 1200, height: 960)
        check(OfficeVision.coordinate(CGPoint(x: 0.5, y: 0.25), frame: frame) == CGPoint(x: -1100, y: 300), "global point")
        for p in [CGPoint.zero, CGPoint(x: 1, y: 1), CGPoint(x: -0.1, y: 0.2), CGPoint(x: 0.3, y: 2), CGPoint(x: CGFloat.nan, y: 0.5)] {
            check(OfficeVision.coordinate(p, frame: frame) == nil, "bounds")
        }
        func image(_ word: String) -> CGImage {
            let ctx = CGContext(data: nil, width: 900, height: 420, bitsPerComponent: 8, bytesPerRow: 3600,
              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fill(CGRect(x: 0,y: 0,width: 900,height: 420))
            (word as NSString).draw(at: CGPoint(x: 100, y: 310), withAttributes: [.font:NSFont.systemFont(ofSize: 36),.foregroundColor:NSColor.black])
            NSGraphicsContext.restoreGraphicsState()
            return ctx.makeImage()!
        }
        let screen = image("Slide Sorter")
        let labels = try OfficeVision.read(screen)
        guard let result = OfficeVision.match("slide sorter…", in: labels) else { fatalError("Vision failed to find a drawn label") }
        check(result.center.y < 0.3 && result.center.x < 0.4, "Vision y origin")
        check(OfficeVision.match("Slide", in: labels) == nil, "partial")
        check(OfficeVision.match("Slide Sorter", in: labels + labels) == nil, "ambiguous")
        check(OfficeVision.match("", in: labels) == nil, "missing")
        check(OfficeVision.sameTarget(screen, screen, point: result.center), "identical target")
        check(!OfficeVision.sameTarget(screen, image("Different control"), point: result.center), "changed target")
        check(!OfficeVision.sameTarget(screen, screen, point: .zero), "invalid point")
        print("\(checks) visual checks passed, including real Vision OCR on an in-memory test window")
    }
}
