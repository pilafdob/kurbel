import BridgeCore
import Foundation
import Security

/// The private line between the development test host and the test app. Both ends check that the other is run by the same
/// user and signed by the same team with the expected identifier. Nothing here talks to any other app.
public enum FixtureLink {
    public static let fixtureID = "local.creator-bridge.fixture", hostID = "local.creator-bridge.test-host"

    /// The audit token names one exact run of a program, so the check cannot be fooled by a reused process id.
    public static func isOurs(_ token: Data, _ identifier: String) -> Bool {
        var own: SecCode?, ownStatic: SecStaticCode?, info: CFDictionary?
        guard SecCodeCopySelf([], &own) == errSecSuccess, let own, SecCodeCopyStaticCode(own, [], &ownStatic) == errSecSuccess, let ownStatic,
              SecCodeCopySigningInformation(ownStatic, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let team = (info as? [String: Any])?[kSecCodeInfoTeamIdentifier as String] as? String else { return false }
        var peer: SecCode?, rule: SecRequirement?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit as String: token] as CFDictionary, [], &peer) == errSecSuccess, let peer,
              SecRequirementCreateWithString("anchor apple generic and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\"" as CFString, [], &rule) == errSecSuccess else { return false }
        return SecCodeCheckValidity(peer, [], rule) == errSecSuccess
    }

    public static func peer(of handle: FileHandle) -> (pid: pid_t, token: Data)? {
        var user = uid_t(), group = gid_t(), pid = pid_t(), size = socklen_t(MemoryLayout<pid_t>.size)
        var token = audit_token_t(), tokenSize = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getpeereid(handle.fileDescriptor, &user, &group) == 0, user == getuid(),
              getsockopt(handle.fileDescriptor, SOL_LOCAL, LOCAL_PEERPID, &pid, &size) == 0,
              getsockopt(handle.fileDescriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &tokenSize) == 0 else { return nil }
        return (pid, withUnsafeBytes(of: token) { Data($0) })
    }

    public static func line(_ message: JSON) throws -> Data { try JSONSerialization.data(withJSONObject: message) + Data([0x0A]) }
}
