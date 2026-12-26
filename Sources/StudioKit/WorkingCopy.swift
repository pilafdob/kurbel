import BridgeCore
import Foundation

enum WorkingCopy {
    // FileManager copies a link as a link. Opening it could modify the user's original.
    private static func check(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isAliasFileKey])
        guard values.isSymbolicLink != true, values.isAliasFile != true else {
            throw BridgeError("Choose the actual document or image instead of a link or alias.")
        }
    }

    /// The caller owns the temporary folder and removes it if copying or opening fails.
    static func create(from source: URL, to copy: URL) throws {
        try check(source)
        try FileManager.default.copyItem(at: source, to: copy)
        try check(copy)
    }
}
