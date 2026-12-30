import Foundation

/// The program at the other end of a connection. The token names one exact run of a program, which a process id alone does not.
public struct Peer {
    public let pid: pid_t
    public let token: Data
    public init(pid: pid_t, token: Data) { self.pid = pid; self.token = token }
}

/// The private channel between the command line tool Claude starts and the menu bar app that holds the permissions.
public enum BridgeSocket {
    public static var path: String {
        ProcessInfo.processInfo.environment["KURBEL_SOCKET"] ?? FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/\(Product.name)/kurbel.sock").path
    }

    /// Whether the user quit the app. Then only they open it again, not an agent. The app notes it on the way out and forgets it at launch.
    public static var wasQuit: Bool {
        get { FileManager.default.fileExists(atPath: path + ".quit") }
        set {
            if newValue { FileManager.default.createFile(atPath: path + ".quit", contents: nil) } else { unlink(path + ".quit") }
        }
    }

    private static func address() throws -> sockaddr_un {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { throw BridgeError("Socket path is too long: \(path)") }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return address
    }

    private static func with<T>(_ address: sockaddr_un, _ body: (UnsafePointer<sockaddr>, socklen_t) -> T) -> T {
        var copy = address
        return withUnsafePointer(to: &copy) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }

    public static func connect() throws -> FileHandle {
        let descriptor = socket(AF_UNIX, SOCK_STREAM, 0)
        let target = try address()
        guard with(target, { Darwin.connect(descriptor, $0, $1) }) == 0 else {
            close(descriptor)
            throw BridgeError("\(Product.name) is not running.")
        }
        ignorePipeSignal(descriptor)
        return FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
    }

    /// Accepts connections from this user only, each on its own thread.
    public static func listen(_ accept: @escaping (FileHandle, Peer) -> Void) throws {
        let folder = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard (try? connect()) == nil else { throw BridgeError("Another copy of \(Product.name) is already running.") }
        unlink(path)
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        guard with(try address(), { bind(listener, $0, $1) }) == 0, chmod(path, 0o600) == 0, Darwin.listen(listener, 64) == 0 else {
            throw BridgeError("Could not open \(path): \(String(cString: strerror(errno)))")
        }
        Thread.detachNewThread {
            while true {
                let descriptor = Darwin.accept(listener, nil, nil)
                guard descriptor >= 0 else {
                    if errno == EBADF || errno == EINVAL { return }
                    // Out of file descriptors, or the client left already. Keep listening.
                    if errno != EINTR && errno != ECONNABORTED { usleep(200_000) }
                    continue
                }
                guard let peer = peer(of: descriptor) else { close(descriptor); continue }
                ignorePipeSignal(descriptor)
                let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
                Thread.detachNewThread { accept(handle, peer) }
            }
        }
    }

    /// Nil unless the other side runs as this user.
    private static func peer(of descriptor: Int32) -> Peer? {
        var user = uid_t(), group = gid_t(), pid = pid_t(), pidSize = socklen_t(MemoryLayout<pid_t>.size)
        var token = audit_token_t(), tokenSize = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getpeereid(descriptor, &user, &group) == 0, user == getuid(),
              getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERPID, &pid, &pidSize) == 0,
              getsockopt(descriptor, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &tokenSize) == 0 else { return nil }
        return Peer(pid: pid, token: withUnsafeBytes(of: token) { Data($0) })
    }

    private static func ignorePipeSignal(_ descriptor: Int32) {
        var on: Int32 = 1
        setsockopt(descriptor, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }
}

/// Calls `body` with each line until the other side closes.
public func forEachLine(in handle: FileHandle, _ body: (Data) -> Void) {
    var buffer = Data()
    while true {
        let chunk = handle.availableData
        if chunk.isEmpty { return }
        buffer.append(chunk)
        while let end = buffer.firstIndex(of: 0x0A) {
            let line = buffer[buffer.startIndex..<end]
            if !line.isEmpty { body(Data(line)) }
            buffer = Data(buffer[(end + 1)...])
        }
    }
}
