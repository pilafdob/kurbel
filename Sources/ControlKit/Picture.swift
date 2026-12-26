import CoreGraphics
import Foundation

/// A tiny greyscale copy of a window, one byte per 4 x 4 points. Comparing two of them shows whether, and where,
/// a window changed, whoever changed it.
struct Picture {
    static let cell: CGFloat = 4
    /// Smaller differences are noise from scaling and dithering.
    private static let threshold = 14

    let width: Int, height: Int
    var pixels: [UInt8]

    init(width: Int, height: Int, pixels: [UInt8]) { self.width = width; self.height = height; self.pixels = pixels }

    init?(_ image: CGImage) {
        let (width, height) = (image.width, image.height)
        var bytes = [UInt8](repeating: 0, count: width * height)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                                          space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.init(width: width, height: height, pixels: bytes)
    }

    private func fits(_ other: Picture) -> Bool { width == other.width && height == other.height }
    private func differs(_ other: Picture, _ index: Int) -> Bool { abs(Int(pixels[index]) - Int(other.pixels[index])) > Self.threshold }

    /// The changed area in window points, or nil if nothing changed. A resized window counts as fully changed.
    func change(to other: Picture) -> CGRect? {
        guard fits(other) else { return CGRect(x: 0, y: 0, width: CGFloat(other.width) * Self.cell, height: CGFloat(other.height) * Self.cell) }
        var left = Int.max, right = -1, top = Int.max, bottom = -1
        for y in 0..<height {
            for x in 0..<width where differs(other, y * width + x) {
                left = min(left, x); right = max(right, x); top = min(top, y); bottom = max(bottom, y)
            }
        }
        guard right >= 0 else { return nil }
        return CGRect(x: CGFloat(left) * Self.cell, y: CGFloat(top) * Self.cell, width: CGFloat(right - left + 1) * Self.cell, height: CGFloat(bottom - top + 1) * Self.cell)
    }

    /// Whether what is around a point (in window points) is still the same. A few differing cells are allowed, because
    /// a blinking text cursor is not a change anyone means.
    func same(as other: Picture, around point: CGPoint, radius: Int = 5) -> Bool {
        guard fits(other) else { return false }
        let column = Int(point.x / Self.cell), row = Int(point.y / Self.cell)
        var total = 0, changed = 0
        for y in 0..<height where abs(y - row) <= radius {
            for x in 0..<width where abs(x - column) <= radius {
                total += 1
                if differs(other, y * width + x) { changed += 1 }
            }
        }
        return total > 0 && changed * 12 <= total
    }

    /// Takes over only what changed between two later pictures. An agent's look absorbs the agent's own actions this way,
    /// while changes others made in the meantime stay visible as differences.
    mutating func absorb(from before: Picture, to after: Picture) {
        guard fits(before), fits(after) else { return }
        for index in pixels.indices where before.pixels[index] != after.pixels[index] { pixels[index] = after.pixels[index] }
    }
}
