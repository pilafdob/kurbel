import Foundation

/// Where the border around a controlled window belongs.
public enum BorderGeometry {
    /// The frame to move to, or nil when it already fits. `current` counts from the bottom left, the others from the top left.
    public static func corrected(_ current: NSRect, reported: CGRect?, wanted: CGRect, screenHeight: CGFloat) -> NSRect? {
        guard let reported else { return NSRect(x: wanted.minX, y: screenHeight - wanted.maxY, width: wanted.width, height: wanted.height) }
        guard abs(reported.minX - wanted.minX) > 0.5 || abs(reported.minY - wanted.minY) > 0.5 || reported.size != wanted.size else { return nil }
        return NSRect(x: current.minX + wanted.minX - reported.minX, y: current.maxY - (wanted.minY - reported.minY) - wanted.height,
                      width: wanted.width, height: wanted.height)
    }

    /// `order` runs from front to back. A border belongs in front of its window.
    public static func isCovered(border: Int, window: Int, order: [Int]) -> Bool {
        guard let mine = order.firstIndex(of: border), let its = order.firstIndex(of: window) else { return false }
        return mine > its
    }

    public struct Shape: Equatable {
        /// Where the line runs: around the window, or along the edge of the screen where the window reaches it.
        public let line: CGRect
        /// The sides without room for light outside.
        public let tight: Set<Side>
    }
    public enum Side: CaseIterable, Sendable { case left, right, top, bottom }

    /// All rectangles count from the same corner, with y pointing up. `screen` is what can be seen of the screen there.
    /// A maximised window leaves no room around it, so a border outside would be cut off or hidden by the menu bar.
    public static func shape(around window: CGRect, screen: CGRect, line width: CGFloat, light: CGFloat) -> Shape {
        let seen = screen.insetBy(dx: width / 2 + 0.5, dy: width / 2 + 0.5)
        let clipped = window.intersection(seen)
        guard !clipped.isNull, clipped.width > 1, clipped.height > 1 else { return Shape(line: window, tight: []) }
        var tight: Set<Side> = []
        if window.minX - screen.minX < light { tight.insert(.left) }
        if screen.maxX - window.maxX < light { tight.insert(.right) }
        if window.minY - screen.minY < light { tight.insert(.bottom) }
        if screen.maxY - window.maxY < light { tight.insert(.top) }
        return Shape(line: clipped, tight: tight)
    }

    /// Strips just inside the line on the tight sides. The light may shine there, and nowhere else on the window.
    public static func strips(_ shape: Shape, depth: CGFloat) -> [(side: Side, rect: CGRect)] {
        let box = shape.line
        return Side.allCases.filter(shape.tight.contains).map { side in
            switch side {
            case .left: (side, CGRect(x: box.minX, y: box.minY, width: depth, height: box.height))
            case .right: (side, CGRect(x: box.maxX - depth, y: box.minY, width: depth, height: box.height))
            case .bottom: (side, CGRect(x: box.minX, y: box.minY, width: box.width, height: depth))
            case .top: (side, CGRect(x: box.minX, y: box.maxY - depth, width: box.width, height: depth))
            }
        }
    }
}
