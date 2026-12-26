import CoreGraphics

/// The logo, "Profile": a crank seen from above, one bent bar with a handle. The numbers are those of
/// front/logo/07-profile.svg, on its 64 by 64 grid with y pointing down; a test compares the two.
/// The menu bar icon, the app icon and the Activity window are all drawn from here.
public enum Crank {
    public static let bar = [CGPoint(x: 6, y: 46), CGPoint(x: 27, y: 46), CGPoint(x: 27, y: 20), CGPoint(x: 36, y: 20)]
    public static let handle = [CGPoint(x: 41, y: 20), CGPoint(x: 56, y: 20)]
    public static let barWidth: CGFloat = 8, handleWidth: CGFloat = 14
    /// The bar turns around its left end, so the arm swings above and below this line.
    private static let axis: CGFloat = 46
    /// The middle of what is drawn.
    private static let center = CGPoint(x: 32.5, y: 31.5)

    /// Outlines around `middle`, with `scale` points for each unit of the grid.
    /// - turn: 0 is handle up, 0.5 handle down, 1 up again. Leave it out for the logo itself. A turning crank is centred
    ///   on its axis and swings a little less, to fit the same square.
    /// - flip: for contexts whose y points up.
    /// - snap: puts lines on whole points, which keeps small icons sharp.
    public static func outlines(turn: Double? = nil, middle: CGPoint, scale: CGFloat, flip: Bool, snap: Bool = false) -> (bar: CGPath, handle: CGPath) {
        func place(_ point: CGPoint) -> CGPoint {
            let y = turn.map { (point.y - axis) * 0.85 * cos($0 * 2 * .pi) } ?? point.y - center.y
            let placed = CGPoint(x: middle.x + (point.x - center.x) * scale, y: middle.y + (flip ? -y : y) * scale)
            return snap ? CGPoint(x: placed.x.rounded(), y: placed.y.rounded()) : placed
        }
        func outline(_ points: [CGPoint], _ width: CGFloat) -> CGPath {
            let line = CGMutablePath(), scaled = width * scale
            line.addLines(between: points.map(place))
            // Even widths, so both edges of a line on a whole point are on whole points too.
            return line.copy(strokingWithWidth: snap ? max(2, (scaled / 2).rounded() * 2) : scaled, lineCap: .round, lineJoin: .round, miterLimit: 10)
        }
        return (outline(bar, barWidth), outline(handle, handleWidth))
    }
}
