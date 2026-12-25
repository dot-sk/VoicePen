import CoreFoundation
import Darwin
import Foundation

nonisolated struct AgentMCP {
    private enum Phase { case new, initializing, ready }
    private var phase = Phase.new
    private var line = Data()
    private static let maximumLength = 64 * 1024
    private static let versions = ["2025-11-25", "2025-06-18", "2025-03-26", "2024-11-05"]

    static func serve() -> Int32 {
        var session = Self()
        var bytes = [UInt8](repeating: 0, count: 8192)
        while true {
            let count = bytes.withUnsafeMutableBytes { Darwin.read(STDIN_FILENO, $0.baseAddress, $0.count) }
            if count == 0 { return 0 }
            if count < 0 {
                if errno == EINTR { continue }
                return 1
            }
            autoreleasepool {
                session.consume(bytes.prefix(count), send: AgentTransport.send, write: AgentCLI.writeLine)
            }
        }
    }

    mutating func consume(_ bytes: some Sequence<UInt8>, send: (AgentRequest) -> AgentResponse, write: (String) -> Void) {
        for byte in bytes {
            if byte == 10 {
                if let reply = respond(send: send), let json = try? JSONSerialization.data(withJSONObject: reply) {
                    write(String(decoding: json, as: UTF8.self))
                }
                line.removeAll(keepingCapacity: true)
            } else if line.count <= Self.maximumLength {
                line.append(byte)
            }
        }
    }

    private mutating func respond(send: (AgentRequest) -> AgentResponse) -> [String: Any]? {
        var id: Any = NSNull()
        func failure(_ code: Int, _ message: String) -> [String: Any] {
            ["jsonrpc": "2.0", "id": id, "error": ["code": code, "message": message]]
        }
        func success(_ result: [String: Any]) -> [String: Any] {
            ["jsonrpc": "2.0", "id": id, "result": result]
        }
        guard line.count <= Self.maximumLength, let json = try? JSONSerialization.jsonObject(with: line, options: .fragmentsAllowed) else {
            return failure(-32700, "Parse error")
        }
        guard let message = json as? [String: Any], message["jsonrpc"] as? String == "2.0", let method = message["method"] as? String else {
            return failure(-32600, "Invalid Request")
        }
        guard let identifier = message["id"] else {
            if method == "notifications/initialized", phase == .initializing { phase = .ready }
            return nil
        }
        guard identifier is String || Self.integer(identifier) != nil else { return failure(-32600, "Invalid Request") }
        id = identifier
        guard let params = (message["params"] ?? [:]) as? [String: Any] else { return failure(-32602, "Invalid params") }
        if method == "ping" { return success([:]) }
        if method == "initialize", phase == .new {
            guard let requested = params["protocolVersion"] as? String, params["capabilities"] is [String: Any],
                let client = params["clientInfo"] as? [String: Any], client["name"] is String, client["version"] is String
            else { return failure(-32602, "Invalid params") }
            phase = .initializing
            return success([
                "protocolVersion": Self.versions.contains(requested) ? requested : Self.versions[0],
                "capabilities": ["tools": [String: Bool]()],
                "serverInfo": ["name": "voicepen", "version": "1.0"]
            ])
        }
        guard phase == .ready else { return failure(-32002, "Server not initialized") }
        switch method {
        case "tools/list":
            return success(["tools": AgentCommand.commands.map(\.tool)])
        case "tools/call":
            guard let name = params["name"] as? String, let command = AgentCommand.commands.first(where: { $0.toolName == name }),
                let arguments = (params["arguments"] ?? [:]) as? [String: Any], let request = Self.request(command, arguments)
            else { return failure(-32602, "Invalid params") }
            let response = send(request)
            return success(["content": [["type": "text", "text": response.envelope(for: request.operation)]], "isError": response.error != nil])
        default:
            return failure(-32601, "Method not found")
        }
    }

    private static func integer(_ value: Any) -> Int? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID() else { return nil }
        return number as? Int
    }

    private static func request(_ command: AgentCommand, _ values: [String: Any]) -> AgentRequest? {
        var arguments: [String: String] = [:]
        for (key, value) in values {
            switch key {
            case "limit":
                guard let limit = integer(value) else { return nil }
                arguments[key] = String(limit)
            case "timestamps":
                guard command.options.contains(key), let flag = value as? NSNumber, CFGetTypeID(flag) == CFBooleanGetTypeID() else { return nil }
                if flag.boolValue { arguments[key] = "true" }
            default:
                guard let string = value as? String else { return nil }
                arguments[key] = string
            }
        }
        return command.request(arguments)
    }
}

extension AgentCommand {
    nonisolated fileprivate var toolName: String { operation.replacingOccurrences(of: ".", with: "_") }

    nonisolated fileprivate var tool: [String: Any] {
        let required = required.map { [$0] } ?? []
        var properties: [String: [String: Any]] = [:]
        for key in required + options {
            switch key {
            case "limit": properties[key] = ["type": "integer", "minimum": 1, "maximum": 100]
            case "since": properties[key] = ["type": "string", "description": "today, Nd (e.g. 7d), or ISO8601"]
            case "timestamps": properties[key] = ["type": "boolean"]
            case "path": properties[key] = ["type": "string", "description": "Absolute local path"]
            default: properties[key] = ["type": "string", "minLength": 1]
            }
        }
        let schema: [String: Any] = ["type": "object", "properties": properties, "required": required, "additionalProperties": false]
        let guidance = Self.speechOperations.contains(operation) ? " " + Self.recognitionWarning : ""
        return ["name": toolName, "description": description + guidance, "inputSchema": schema]
    }
}
