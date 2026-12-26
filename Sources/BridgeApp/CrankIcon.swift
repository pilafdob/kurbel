import AppKit
import BridgeHost

/// The menu bar icon and the app icon, both drawn from `Crank`.
enum CrankIcon {
    enum State: CaseIterable { case idle, working, controlling, asking, stopped }
    static let steps = 12

    /// A template image. Every state has its own shape, so none depends on colour: the crank rests with its handle up, turns
    /// while an agent works, and carries a sign for the other states.
    static func menuBar(_ state: State, step: Int = 0, height: CGFloat = 18) -> NSImage {
        let sign: String? = switch state {
        case .idle, .working: nil
        case .controlling: "cursorarrow"
        case .asking: "questionmark"
        case .stopped: "pause.fill"
        }
        let width = sign == nil ? height : height + 10
        let image = NSImage(size: NSSize(width: width, height: height), flipped: false) { _ in
            guard let context = NSGraphicsContext.current?.cgContext else { return false }
            let parts = Crank.outlines(turn: step == 0 ? nil : Double(step) / Double(steps), middle: CGPoint(x: height / 2, y: height / 2), scale: height / 62, flip: true, snap: true)
            context.setFillColor(.black)
            for part in [parts.bar, parts.handle] { context.addPath(part); context.fillPath() }
            if let sign, let symbol = NSImage(systemSymbolName: sign, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: height * 0.55, weight: .bold)) {
                symbol.draw(in: NSRect(x: height + 5.5 - symbol.size.width / 2, y: (height - symbol.size.height) / 2, width: symbol.size.width, height: symbol.size.height))
            }
            return true
        }
        image.isTemplate = true
        return image
    }

    /// The app icon at one pixel size, on the macOS grid: an 824 square with round corners on a 1024 canvas.
    static func app(pixels: Int) -> NSBitmapImageRep {
        let blank = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
                                     hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let bitmap = blank.retagging(with: .sRGB) ?? blank
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!.cgContext, unit = CGFloat(pixels) / 1024
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 185, cornerHeight: 185, transform: nil)
        context.scaleBy(x: unit, y: unit)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -10 * unit), blur: 20 * unit, color: CGColor(gray: 0, alpha: 0.3))
        context.setFillColor(Style.workingNS.cgColor)
        context.addPath(tile); context.fillPath()
        context.restoreGState()
        // The logo draws the crank at .84 on its 64 grid. The smallest sizes get a little more.
        let parts = Crank.outlines(middle: CGPoint(x: 512, y: 512), scale: 824 / 64 * (pixels <= 32 ? 0.96 : 0.84), flip: true)
        context.setFillColor(Style.onWorkingNS.cgColor)
        context.addPath(parts.bar); context.fillPath()
        context.setFillColor(.white)
        context.addPath(parts.handle); context.fillPath()
        return bitmap
    }

    /// Writes an iconset for iconutil. scripts/app.sh calls it through --write-icon.
    static func writeIconset(to folder: URL) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for size in [16, 32, 128, 256, 512] {
            for (scale, suffix) in [(1, ""), (2, "@2x")] {
                try app(pixels: size * scale).representation(using: .png, properties: [:])?.write(to: folder.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
            }
        }
    }
}
