import BridgeCore
import Foundation
import Security

/// What the user has allowed. Everything here widens or narrows what agents can do.
public struct Policy: Codable, Equatable {
    public struct Approval: Codable, Equatable, Identifiable {
        public var id = UUID()
        public let client: ClientIdentity
        /// For showing in Settings only.
        public let clientTitle: String
        public let apps: Set<String>
        public let date: Date

        public init(client: ClientIdentity, clientTitle: String, apps: Set<String>, date: Date) {
            self.client = client; self.clientTitle = clientTitle; self.apps = apps; self.date = date
        }
    }

    public var backgroundOff: Set<String> = []
    /// Apps the user chose for screen control. None by default.
    public var controlOn: Set<String> = []
    public var approvals: [Approval] = []

    public init() {}

    public func allowsBackground(_ app: CreatorApp) -> Bool { !backgroundOff.contains(app.rawValue) }
    public func allowsControl(_ app: CreatorApp) -> Bool { controlOn.contains(app.rawValue) }

    public func allows(tool: String) -> Bool {
        switch ToolOwner(tool) {
        case .anyApp: true
        case .app(let app): allowsBackground(app)
        // A tool we can't place is offered only while no app is off.
        case .unknown: backgroundOff.isEmpty
        }
    }

    func remembers(_ client: Client, _ apps: Set<CreatorApp>) -> Bool {
        guard let identity = client.identity else { return false }
        let known = approvals.filter { $0.client == identity }.reduce(into: Set<String>()) { $0.formUnion($1.apps) }
        return apps.allSatisfy { known.contains($0.rawValue) }
    }
}

public protocol PolicyStore: AnyObject {
    /// Nil when nothing was saved yet. Throws when something is there but can't be trusted.
    func load() throws -> Policy?
    func save(_ policy: Policy) throws
}

public final class MemoryStore: PolicyStore {
    public private(set) var policy: Policy?
    public init(_ policy: Policy? = nil) { self.policy = policy }
    public func load() -> Policy? { policy }
    public func save(_ policy: Policy) { self.policy = policy }
}

/// Keeps the policy in the login keychain rather than a settings file, which any program could edit, including the agents
/// it is about. macOS lets only programs signed by this team read an item this app made. An item made by someone else
/// would need the user's permission to read, and this never asks for that, so it is ignored.
/// A copy from the DMG is a stranger to macOS after each update and may not even replace its old item. So each version
/// gets an item of its own and starts with the defaults.
public final class KeychainStore: PolicyStore {
    private let query: [String: Any]

    public init(service: String, account: String = OwnCopy.isFromDownload ? "policy \(OwnCopy.hash ?? "")" : "policy") {
        query = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: account]
        SecKeychainSetUserInteractionAllowed(false)
    }

    public func load() throws -> Policy? {
        var data: CFTypeRef?
        let status = SecItemCopyMatching(query.merging([kSecReturnData as String: true]) { $1 } as CFDictionary, &data)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = data as? Data else { throw BridgeError("The saved settings could not be read (\(status)).") }
        return try JSONDecoder().decode(Policy.self, from: data)
    }

    public func save(_ policy: Policy) throws {
        let data = try JSONEncoder().encode(policy)
        // Replace rather than update, so an item left by another program is never adopted with its access list.
        SecItemDelete(query as CFDictionary)
        let item = query.merging([kSecValueData as String: data, kSecAttrLabel as String: "What agents may do in creative apps"]) { $1 }
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else { throw BridgeError("The settings could not be saved in the keychain (\(status)).") }
    }
}
