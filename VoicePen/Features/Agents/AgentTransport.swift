import Darwin
import Dispatch
import Foundation

nonisolated enum AgentTransport {
    typealias Handler = @MainActor @Sendable (AgentRequest) async -> AgentResponse

    private static let directory = "/private/tmp/voicepen-\(geteuid())-\(Bundle.main.bundleIdentifier ?? "cli")"
    private static let requestLimit = 64 * 1024
    private static let responseLimit = 16 * 1024 * 1024
    @MainActor private static var listener: DispatchSourceRead?

    @MainActor static func start(handler: @escaping Handler) throws {
        guard listener == nil else { return }
        listener = try listen(in: directory, handler: handler)
    }

    static func send(_ request: AgentRequest) -> AgentResponse {
        send(request, in: directory)
    }

    static func send(_ request: AgentRequest, in directory: String) -> AgentResponse {
        guard let data = try? JSONEncoder().encode(request), data.count <= requestLimit else {
            return .failure("invalid_request")
        }
        do {
            try checkDirectory(directory)
            let socket = try makeSocket()
            defer { close(socket) }
            try configure(socket, seconds: 5)
            try withAddress(directory) { Darwin.connect(socket, $0, $1) }
            guard sameUser(socket) else { return .failure("access_denied") }
            try writeFrame(socket, data)
            // Model inference and interactive confirmations can outlast the socket I/O budget.
            var ready = pollfd(fd: socket, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 1_800_000) > 0 else { throw Failure.unavailable }
            let reply = try readFrame(socket, limit: responseLimit)
            return try JSONDecoder().decode(AgentResponse.self, from: reply)
        } catch {
            return .failure("unavailable")
        }
    }

    static func listen(in directory: String, handler: @escaping Handler) throws -> DispatchSourceRead {
        guard mkdir(directory, 0o700) == 0 || errno == EEXIST else { throw Failure.unavailable }
        try checkDirectory(directory)
        let lock = open(directory, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard lock >= 0 else { throw Failure.unavailable }
        var listening = false
        defer { if !listening { close(lock) } }
        // Only the lock holder may remove the socket left by a previous process.
        guard flock(lock, LOCK_EX | LOCK_NB) == 0 else { throw Failure.unavailable }
        let socket = try makeSocket()
        defer { if !listening { close(socket) } }
        let path = directory + "/agent.sock"
        var info = stat()
        if lstat(path, &info) == 0 {
            guard info.st_mode & S_IFMT == S_IFSOCK, info.st_uid == geteuid(), unlink(path) == 0 else {
                throw Failure.unavailable
            }
        }
        try withAddress(directory) { Darwin.bind(socket, $0, $1) }
        guard chmod(path, 0o600) == 0, fcntl(socket, F_SETFL, O_NONBLOCK) == 0,
            Darwin.listen(socket, 8) == 0
        else { throw Failure.unavailable }

        let slots = DispatchSemaphore(value: 8)
        let queue = DispatchQueue(label: "VoicePen.AgentTransport")
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: queue)
        source.setEventHandler {
            let client = accept(socket, nil, nil)
            guard client >= 0 else { return }
            guard sameUser(client), slots.wait(timeout: .now()) == .success else {
                close(client)
                return
            }
            DispatchQueue.global(qos: .userInitiated).async {
                serve(client, handler: handler, slots: slots)
            }
        }
        source.setCancelHandler {
            close(socket)
            unlink(path)
            close(lock)
        }
        listening = true
        source.resume()
        return source
    }

    private static func serve(_ socket: Int32, handler: @escaping Handler, slots: DispatchSemaphore) {
        do {
            guard fcntl(socket, F_SETFL, 0) == 0 else { throw Failure.unavailable }
            try configure(socket, seconds: 5)
        } catch {
            close(socket)
            slots.signal()
            return
        }
        guard let body = try? readFrame(socket, limit: requestLimit),
            let request = try? JSONDecoder().decode(AgentRequest.self, from: body)
        else {
            respond(socket, .failure("invalid_request"), slots)
            return
        }
        Task { @MainActor in
            let response = await handler(request)
            DispatchQueue.global(qos: .userInitiated).async {
                respond(socket, response, slots)
            }
        }
    }

    private static func respond(_ socket: Int32, _ response: AgentResponse, _ slots: DispatchSemaphore) {
        defer {
            close(socket)
            slots.signal()
        }
        let encoder = JSONEncoder()
        if let data = try? encoder.encode(response), data.count <= responseLimit {
            try? writeFrame(socket, data)
        } else if let error = try? encoder.encode(AgentResponse.failure("response_too_large")) {
            try? writeFrame(socket, error)
        }
    }

    private enum Failure: Error { case unavailable }

    private static func checkDirectory(_ directory: String) throws {
        var info = stat()
        guard lstat(directory, &info) == 0, info.st_mode & S_IFMT == S_IFDIR,
            info.st_uid == geteuid(), info.st_mode & 0o777 == 0o700
        else { throw Failure.unavailable }
    }

    private static func sameUser(_ socket: Int32) -> Bool {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(socket, &uid, &gid) == 0 && uid == geteuid()
    }

    private static func makeSocket() throws -> Int32 {
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { throw Failure.unavailable }
        guard fcntl(socket, F_SETFD, FD_CLOEXEC) == 0 else {
            close(socket)
            throw Failure.unavailable
        }
        return socket
    }

    private static func configure(_ socket: Int32, seconds: Int) throws {
        var one: Int32 = 1
        var timeout = timeval(tv_sec: seconds, tv_usec: 0)
        let size = socklen_t(MemoryLayout<timeval>.size)
        guard fcntl(socket, F_SETFD, FD_CLOEXEC) == 0,
            setsockopt(socket, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size)) == 0,
            setsockopt(socket, SOL_SOCKET, SO_RCVTIMEO, &timeout, size) == 0,
            setsockopt(socket, SOL_SOCKET, SO_SNDTIMEO, &timeout, size) == 0
        else { throw Failure.unavailable }
    }

    private static func withAddress(
        _ directory: String, perform: (UnsafePointer<sockaddr>, socklen_t) -> Int32
    ) throws {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        let path = Array((directory + "/agent.sock").utf8) + [0]
        guard path.count <= MemoryLayout.size(ofValue: address.sun_path) else { throw Failure.unavailable }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path) }
        let result = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                perform($0, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard result == 0 else { throw Failure.unavailable }
    }

    private static func readFrame(_ socket: Int32, limit: Int) throws -> Data {
        var size: UInt32 = 0
        try withUnsafeMutableBytes(of: &size) { try transfer(socket, $0, reading: true) }
        let count = Int(UInt32(bigEndian: size))
        guard count > 0, count <= limit else { throw Failure.unavailable }
        var body = Data(count: count)
        try body.withUnsafeMutableBytes { try transfer(socket, $0, reading: true) }
        return body
    }

    private static func writeFrame(_ socket: Int32, _ data: Data) throws {
        var size = UInt32(data.count).bigEndian
        var frame = Data(bytes: &size, count: MemoryLayout<UInt32>.size)
        frame.append(data)
        try frame.withUnsafeMutableBytes { try transfer(socket, $0, reading: false) }
    }

    private static func transfer(_ socket: Int32, _ buffer: UnsafeMutableRawBufferPointer, reading: Bool) throws {
        guard let base = buffer.baseAddress else { throw Failure.unavailable }
        let deadline = DispatchTime.now() + .seconds(10)
        var offset = 0
        while offset < buffer.count {
            guard DispatchTime.now() < deadline else { throw Failure.unavailable }
            let pointer = base.advanced(by: offset)
            let count = buffer.count - offset
            let transferred = reading ? recv(socket, pointer, count, 0) : Darwin.send(socket, pointer, count, 0)
            if transferred < 0 && errno == EINTR { continue }
            guard transferred > 0 else { throw Failure.unavailable }
            offset += transferred
        }
    }
}
