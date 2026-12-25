import Foundation

nonisolated struct AgentRequest: Codable, Sendable {
    let operation: String
    let arguments: [String: String]

    init(_ operation: String, _ arguments: [String: String] = [:]) {
        self.operation = operation
        self.arguments = arguments
    }
}

nonisolated struct AgentResponse: Codable, Sendable {
    let version: Int
    let result: Data?
    let error: String?

    static func success<T: Encodable>(_ value: T) -> Self {
        guard let data = try? JSONEncoder().encode(value) else { return .failure("internal_error") }
        return Self(version: 1, result: data, error: nil)
    }

    static func failure(_ code: String) -> Self {
        Self(version: 1, result: nil, error: code)
    }
}
