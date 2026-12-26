import BridgeCore
import Foundation
import Security

/// How the running copy of the app was signed. A copy built with `scripts/app.sh` has the user's own certificate.
/// The one from the DMG has none ("ad hoc"), so macOS knows it only by its exact contents, which change with every version.
public enum OwnCopy {
    public static let team = information(Bundle.main.bundleURL)?[kSecCodeInfoTeamIdentifier as String] as? String
    public static var isFromDownload: Bool { team == nil }

    /// Names this exact build.
    public static let hash = hash(of: Bundle.main.bundleURL)
    /// The command line tool inside this app, noted before anyone connects, so that a file exchanged later doesn't count.
    static let toolHash = hash(of: Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/\(Product.command)"))
    public static func remember() { _ = (team, hash, toolHash) }

    /// False while it still runs from the disk image, or from the hidden place where macOS puts new downloads.
    public static var isInstalled: Bool { isInstalled(Bundle.main.bundleURL.path) }
    static func isInstalled(_ path: String) -> Bool { !path.hasPrefix("/Volumes/") && !path.contains("/AppTranslocation/") }

    static func hash(of file: URL) -> String? { (information(file)?[kSecCodeInfoUnique as String] as? Data)?.map { String(format: "%02x", $0) }.joined() }

    static func information(_ file: URL) -> JSON? {
        var code: SecStaticCode?, raw: CFDictionary?
        guard SecStaticCodeCreateWithPath(file as CFURL, [], &code) == errSecSuccess, let code,
              SecCodeCopySigningInformation(code, SecCSFlags(rawValue: kSecCSSigningInformation), &raw) == errSecSuccess else { return nil }
        return raw as? JSON
    }
}
