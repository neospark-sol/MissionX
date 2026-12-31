import AppKit
import Vision

/// Points and rectangles are fractions of the unshadowed window, measured from top left.
struct OfficeLabel {
    let text: String
    let rect: CGRect
    var center: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }
}

enum OfficeVision {
    static func read(_ image: CGImage) throws -> [OfficeLabel] {
        // A second, ribbon-sized pass keeps small toolbar labels legible on
        // wide displays. Recombine coordinates and discard duplicate matches.
        var result = try labels(image)
        if image.width > 1300 {
            let height = min(220, image.height)
            for x in stride(from: 0, to: image.width, by: 1000) {
                let width = min(1150, image.width - x)
                guard width >= 80, let strip = image.cropping(to: CGRect(x:x, y:0, width:width, height:height)) else { continue }
                for item in (try? labels(strip)) ?? [] {
                    let r = item.rect
                    let box = CGRect(x: (CGFloat(x) + r.minX * CGFloat(width)) / CGFloat(image.width),
                                     y: r.minY * CGFloat(height) / CGFloat(image.height),
                                     width: r.width * CGFloat(width) / CGFloat(image.width),
                                     height: r.height * CGFloat(height) / CGFloat(image.height))
                    guard !result.contains(where: { normalized($0.text) == normalized(item.text) && $0.rect.intersects(box) }) else { continue }
                    result.append(OfficeLabel(text:item.text, rect:box))
                }
            }
        }
        return result
    }

    private static func labels(_ image: CGImage) throws -> [OfficeLabel] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = false
        request.minimumTextHeight = 0.004
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { observation in
            guard let top = observation.topCandidates(1).first, top.confidence >= 0.45 else { return nil }
            let box = observation.boundingBox
            return OfficeLabel(text: top.string,
                rect: CGRect(x: box.minX, y: 1 - box.maxY, width: box.width, height: box.height))
        }
    }

    static func match(_ text: String, in labels: [OfficeLabel]) -> OfficeLabel? {
        let term = normalized(text)
        guard !term.isEmpty else { return nil }
        let matches = labels.filter { normalized($0.text) == term }
        return matches.count == 1 ? matches[0] : nil
    }

    static func normalized(_ text: String) -> String {
        text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ".…")))
    }

    static func coordinate(_ point: CGPoint, frame: CGRect) -> CGPoint? {
        guard frame.width > 0, frame.height > 0, point.x > 0, point.x < 1, point.y > 0, point.y < 1 else { return nil }
        return CGPoint(x: frame.minX + frame.width * point.x, y: frame.minY + frame.height * point.y)
    }

    /// Compare the area to be pressed again after raising the window. Slight
    /// changes in focus tint are fine, moved labels or changed icons are not.
    static func sameTarget(_ before: CGImage, _ after: CGImage, point: CGPoint) -> Bool {
        guard before.width == after.width, before.height == after.height,
              let center = coordinate(point, frame: CGRect(x: 0, y: 0, width: before.width, height: before.height))
        else { return false }
        let area = CGRect(x: floor(center.x)-24, y: floor(center.y)-14, width: 48, height: 28)
            .intersection(CGRect(x: 0, y: 0, width: before.width, height: before.height))
        let width = Int(area.width), height = Int(area.height)
        func pixels(_ source: CGImage) -> [UInt8]? {
            guard width > 0, height > 0, let crop = source.cropping(to: area) else { return nil }
            var bytes = [UInt8](repeating: 0, count: width * height * 4)
            let success = bytes.withUnsafeMutableBytes { buffer -> Bool in
                guard let ctx = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                  bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                ctx.draw(crop, in: CGRect(origin: .zero, size: area.size))
                return true
            }
            return success ? bytes : nil
        }
        guard let a = pixels(before), let b = pixels(after) else { return false }
        var changed = 0
        for i in stride(from: 0, to: a.count, by: 4) {
            if (0..<3).contains(where: { abs(Int(a[i+$0]) - Int(b[i+$0])) > 20 }) { changed += 1 }
        }
        return changed * 100 < width * height * 2
    }
}
