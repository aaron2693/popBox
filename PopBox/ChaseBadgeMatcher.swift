import Foundation
import CoreGraphics

/// Compares the ring and lettering of the round Chase badge, even when OCR cannot read it.
struct ChaseBadgeMatcher {
    private static let side = 64
    private static let points: [CGPoint] = {
        (-14...14).flatMap { y in
            (-14...14).compactMap { x in
                guard x * x + y * y <= 196 else { return nil }
                return CGPoint(x: Double(x) / 30, y: Double(y) / 30)
            }
        }
    }()

    private static let layouts: [[Int]] = {
        var layouts: [[Int]] = []
        for quarter in 0..<4 {
            for tilt: Double in [-12, 0, 12] {
                let angle = (Double(quarter) * 90 + tilt) * Double.pi / 180
                for scale: Double in [0.70, 0.80, 0.90, 1.0, 1.10] {
                    layouts.append(sampleIndices(angle: angle, scale: scale))
                }
            }
        }
        return layouts
    }()

    private let reference: [Double]

    init?(reference image: CGImage) {
        guard let pixels = Self.grayPixels(image) else { return nil }
        // The bundled reference has a narrow white margin below the badge.
        guard let signature = Self.signature(pixels, indices: Self.sampleIndices(angle: 0, scale: 0.96, centerY: 0.48)) else { return nil }
        reference = signature
    }

    func similarity(to image: CGImage) -> Double {
        guard let pixels = Self.grayPixels(image) else { return 0 }
        var best = 0.0
        for indices in Self.layouts {
            var sum = 0.0
            var squared = 0.0
            var dot = 0.0
            for offset in indices.indices {
                let value = Double(pixels[indices[offset]])
                sum += value
                squared += value * value
                dot += value * reference[offset]
            }
            let count = Double(indices.count)
            let energy = squared - sum * sum / count
            if energy > count * 100 { best = max(best, dot / sqrt(energy)) }
        }
        return best
    }

    /// The bundled visual template is the gold Chase seal. Require gold inside
    /// the candidate too, so monochrome lettering and signatures cannot match it.
    static func hasGoldInk(_ image: CGImage) -> Bool {
        let side = 32
        var pixels = [UInt8](repeating: 0, count: side * side * 4)
        let rendered = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side * 4,
                                          space: CGColorSpaceCreateDeviceRGB(),
                                          bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
            return true
        }
        guard rendered else { return false }
        var gold = 0
        var count = 0
        for y in 4..<28 {
            for x in 4..<28 where (x - 16) * (x - 16) + (y - 16) * (y - 16) < 144 {
                let offset = (y * side + x) * 4
                let red = Int(pixels[offset])
                let green = Int(pixels[offset + 1])
                let blue = Int(pixels[offset + 2])
                if red >= 100, red >= green, green * 2 >= red, green - blue >= 24, red - blue >= 45 {
                    gold += 1
                }
                count += 1
            }
        }
        return gold * 4 >= count
    }

    /// Find dark circular rims along the side of the nameplate. Check the same
    /// area in four orientations so a sideways photo can also be searched.
    static func nameplateCandidates(in image: CGImage, region: CGRect? = nil) -> [CGRect] {
        let scale = 400.0 / Double(max(image.width, image.height))
        let width = Int(Double(image.width) * scale)
        let height = Int(Double(image.height) * scale)
        guard let pixels = grayPixels(image, width: width, height: height) else { return [] }
        let angles = (0..<16).map { Double($0) * .pi / 8 }
        let directions = angles.map { (cos($0), sin($0)) }
        let minSide = Double(min(width, height))
        func luminance(_ x: Double, _ y: Double) -> Double {
            let column = min(width - 1, max(0, Int(x.rounded())))
            let row = min(height - 1, max(0, Int(y.rounded())))
            return Double(pixels[row * width + column])
        }

        var candidates: [(score: Double, rect: CGRect)] = []
        for radiusFraction in [0.026, 0.033, 0.041, 0.045, 0.048, 0.052, 0.065, 0.082] {
            let radius = minSide * radiusFraction
            let step = max(2, Int(radius * 0.14))
            for row in stride(from: Int(radius), to: height - Int(radius), by: step) {
                for column in stride(from: Int(radius), to: width - Int(radius), by: step) {
                    let u = Double(column) / Double(width)
                    let v = Double(row) / Double(height)
                    if let region {
                        guard region.contains(CGPoint(x: u, y: v)) else { continue }
                    } else {
                        guard (u > 0.54 && v > 0.59) || (u > 0.59 && v < 0.46)
                            || (u < 0.46 && v < 0.41) || (u < 0.41 && v > 0.54) else { continue }
                    }
                    let x = Double(column)
                    let y = Double(row)
                    var strong = 0
                    var contrast = 0.0
                    for (dx, dy) in directions {
                        let ring = min(luminance(x + dx * radius * 0.88, y + dy * radius * 0.88),
                                       luminance(x + dx * radius * 0.98, y + dy * radius * 0.98))
                        let inside = luminance(x + dx * radius * 0.70, y + dy * radius * 0.70)
                        if inside - ring > 12 {
                            strong += 1
                            contrast += inside - ring
                        }
                    }
                    if strong >= 6 {
                        let inset = radius * 1.05
                        let rect = CGRect(x: (x - inset) / scale, y: (y - inset) / scale,
                                          width: inset * 2 / scale, height: inset * 2 / scale)
                        candidates.append((Double(strong) * 16 + contrast / Double(strong), rect))
                    }
                }
            }
        }
        var selected: [CGRect] = []
        for candidate in candidates.sorted(by: { $0.score > $1.score }) {
            let rect = candidate.rect
            guard !selected.contains(where: {
                abs($0.midX - rect.midX) < rect.width * 0.06
                    && abs($0.midY - rect.midY) < rect.height * 0.06
                    && abs($0.width - rect.width) < rect.width * 0.09
            }) else { continue }
            selected.append(rect)
            if selected.count == 96 { break }
        }
        var refined: [CGRect] = []
        for rect in selected.prefix(72) {
            for x: CGFloat in [-0.04, 0, 0.04] {
                for y: CGFloat in [-0.04, 0, 0.04] where x != 0 || y != 0 {
                    refined.append(rect.offsetBy(dx: x * rect.width, dy: y * rect.height))
                }
            }
        }
        return selected + refined
    }

    private static func grayPixels(_ image: CGImage, width: Int = side, height: Int = side) -> [UInt8]? {
        guard width > 0, height > 0 else { return nil }
        var pixels = [UInt8](repeating: 0, count: width * height)
        let rendered = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: 0) else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return rendered ? pixels : nil
    }

    private static func sampleIndices(angle: Double, scale: Double, centerY: Double = 0.5) -> [Int] {
        let cosine = cos(angle)
        let sine = sin(angle)
        let last = Double(side - 1)
        return points.map { point in
            let x = (0.5 + scale * (point.x * cosine - point.y * sine)) * last
            let y = (centerY + scale * (point.x * sine + point.y * cosine)) * last
            let column = Int(min(last, max(0, x)).rounded())
            let row = Int(min(last, max(0, y)).rounded())
            return row * side + column
        }
    }

    private static func signature(_ pixels: [UInt8], indices: [Int]) -> [Double]? {
        let samples = indices.map { Double(pixels[$0]) }
        let mean = samples.reduce(0, +) / Double(samples.count)
        let centered = samples.map { $0 - mean }
        let energy = centered.reduce(0) { $0 + $1 * $1 }
        guard energy > Double(samples.count) * 100 else { return nil }
        let norm = sqrt(energy)
        return centered.map { $0 / norm }
    }
}
