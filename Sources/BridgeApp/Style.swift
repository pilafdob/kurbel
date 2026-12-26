import SwiftUI

/// The one colour of our own. In the app it means that an agent is working, and nothing else. The rest is the system's.
enum Style {
    static let workingNS = NSColor(srgbRed: 0xF5 / 255, green: 0x50 / 255, blue: 0x8F / 255, alpha: 1)
    static let working = Color(nsColor: workingNS)
    /// For text and shapes on `working`: 5.6 to 1.
    static let onWorkingNS = NSColor(srgbRed: 0x2A / 255, green: 0x07 / 255, blue: 0x16 / 255, alpha: 1)
    static let onWorking = Color(nsColor: onWorkingNS)

    /// Less important text. The system's secondary label reaches only 3.9 to 1 on a light window; this stays above 4.5.
    static let secondaryText = dynamic(light: NSColor(white: 0, alpha: 0.65), dark: NSColor(white: 1, alpha: 0.65))
    /// Finished work, behind primary text. The system's fills turn as dark as the text when contrast is increased.
    static let done = dynamic(light: NSColor(white: 0.78, alpha: 1), dark: NSColor(white: 0.36, alpha: 1))

    private static func dynamic(light: NSColor, dark: NSColor) -> Color {
        Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light })
    }
}

extension View {
    /// Explanations below a group of settings.
    func footnote() -> some View {
        foregroundStyle(Style.secondaryText).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}
