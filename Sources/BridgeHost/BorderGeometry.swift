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
}
