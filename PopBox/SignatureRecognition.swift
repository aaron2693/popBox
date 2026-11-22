import CoreGraphics
import Foundation
import Vision

enum SignatureRecognition {
    static let tag = "Signed"

    static func hasTextEvidence(_ text: String) -> Bool {
        text.range(of: #"\b(?:hand[ -]?signed|signed\s+by|autographed|autograph\s+authentication|beckett\s+witnessed|psa\s*/\s*dna|firmad[oa]\s+por|autografiad[oa])\b"#,
                   options: [.regularExpression, .caseInsensitive]) != nil
    }

    // Look for long, irregular, relatively thin marker strokes on the front window.
    // A possible stroke is a reason to ask the collector, never to apply the tag.
    static func possibleStroke(in front: CGImage) -> StickerCandidate? {
        let window = CGRect(x: 0.12, y: 0.22, width: 0.76, height: 0.53)
        let pixels = CGRect(x: window.minX * CGFloat(front.width), y: window.minY * CGFloat(front.height),
                            width: window.width * CGFloat(front.width), height: window.height * CGFloat(front.height)).integral
        guard let cropped = front.cropping(to: pixels), let masks = markerMasks(in: cropped) else { return nil }
        var best: (CGRect, CGFloat)?
        for mask in masks {
            let request = VNDetectContoursRequest()
            request.detectsDarkOnLight = false
            request.maximumImageDimension = 320
            guard (try? VNImageRequestHandler(cgImage: mask).perform([request])) != nil else { continue }
            for contour in request.results?.first?.topLevelContours ?? [] {
                let box = contour.normalizedPath.boundingBox
                guard (0.18...0.86).contains(box.width), (0.06...0.50).contains(box.height),
                      contour.pointCount >= 24,
                      box.minX > 0.01, box.maxX < 0.99, box.minY > 0.01, box.maxY < 0.99 else { continue }
                let points = contour.normalizedPoints
                var area: CGFloat = 0
                for i in points.indices {
                    let p = points[i]
                    let next = points[(i + 1) % points.count]
                    area += CGFloat(p.x * next.y - next.x * p.y)
                }
                let density = abs(area) / (2 * box.width * box.height)
                guard (0.035...0.38).contains(density) else { continue }
                let score = box.width * box.height * (1 - density)
                if score > (best?.1 ?? 0) { best = (box, score) }
            }
        }
        guard let box = best?.0 else { return nil }
        let region = CGRect(x: window.minX + box.minX * window.width,
                            y: 1 - window.maxY + box.minY * window.height,
                            width: box.width * window.width, height: box.height * window.height)
        return VisualStickerRecognition.candidate(tag, in: front, region: region)
    }

    private static func markerMasks(in image: CGImage) -> [CGImage]? {
        let width = min(image.width, 320)
        let height = max(1, min(320, Int(Double(image.height) * Double(width) / Double(image.width))))
        let rgb = CGColorSpaceCreateDeviceRGB()
        guard let rgba = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                   bytesPerRow: width * 4, space: rgb,
                                   bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
              let data = rgba.data else { return nil }
        rgba.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var light = [UInt8](repeating: 0, count: width * height)
        var color = light
        for i in light.indices {
            let r = Int(bytes[i * 4]), g = Int(bytes[i * 4 + 1]), b = Int(bytes[i * 4 + 2])
            let minimum = min(r, g, b), maximum = max(r, g, b)
            if minimum >= 187 && maximum - minimum <= 39 { light[i] = 255 }
            if maximum >= 110 && maximum - minimum >= 77 && b >= r - 18 && b >= g - 22 { color[i] = 255 }
        }
        return [light, color].compactMap { mask in
            guard let provider = CGDataProvider(data: Data(mask) as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 8, bytesPerRow: width,
                           space: CGColorSpaceCreateDeviceGray(), bitmapInfo: [],
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }
    }
}
