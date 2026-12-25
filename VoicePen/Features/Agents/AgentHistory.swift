import Combine
import Foundation

@MainActor
final class AgentHistory {
    private let dictations: VoiceHistoryStore
    private let meetings: MeetingHistoryStore?
    private var subscription: AnyCancellable?
    private var cursor = UUID()
    private var feed: [(after: UUID, item: Item)] = []

    convenience init(controller: AppController) {
        self.init(dictations: controller.historyStore, meetings: controller.meetingHistoryStore)
    }

    init(dictations: VoiceHistoryStore, meetings: MeetingHistoryStore?) {
        self.dictations = dictations
        self.meetings = meetings
    }

    func handle(_ request: AgentRequest) async -> AgentResponse {
        let arguments = request.arguments
        switch request.operation {
        case "events":
            guard arguments.keys.allSatisfy({ $0 == "cursor" }) else { return .failure("invalid_request") }
            return events(after: arguments["cursor"])
        case "meetings.get", "dictations.get":
            guard arguments.count == 1, let id = arguments["id"].flatMap(UUID.init(uuidString:)) else { return .failure("invalid_request") }
            if request.operation == "dictations.get" {
                guard let entry = dictations.entries.first(where: { $0.id == id }) else { return .failure("not_found") }
                return Item(entry).detail(entry.finalText)
            }
            guard let meetings else { return .failure("unavailable") }
            guard let entry = meetings.entries.first(where: { $0.id == id }) else { return .failure("not_found") }
            let source = meetings.transcriptSource
            return await Task.detached(priority: .utility) {
                do {
                    guard let text = try source.open()(id) else { return AgentResponse.failure("not_found") }
                    return Item(entry).detail(text)
                } catch {
                    return .failure("unavailable")
                }
            }.value
        case "meetings.list", "dictations.list", "search":
            guard let filter = Filter(arguments) else { return .failure("invalid_request") }
            if request.operation == "search" {
                guard let query = arguments["query"]?.trimmed, !query.isEmpty, query.utf8.count <= 512 else { return .failure("invalid_request") }
                guard let meetings else { return .failure("unavailable") }
                let source = meetings.transcriptSource
                return await Task.detached(priority: .utility) { [voice = dictations.entries, recorded = meetings.entries] in
                    filter.search(query, dictations: voice, meetings: recorded, source: source)
                }.value
            }
            guard arguments["query"] == nil else { return .failure("invalid_request") }
            if request.operation == "dictations.list" {
                return .success(["items": dictations.entries.prefix(filter.limit).prefix { $0.createdAt >= filter.since }.map(Item.init)])
            }
            guard let meetings else { return .failure("unavailable") }
            return .success(["items": meetings.entries.prefix(filter.limit).prefix { $0.createdAt >= filter.since }.map(Item.init)])
        default:
            return .failure("invalid_request")
        }
    }

    func resetEvents() {
        subscription = nil
        cursor = UUID()
        feed.removeAll()
    }

    private func events(after token: String?) -> AgentResponse {
        guard let meetings else { return .failure("unavailable") }
        if subscription == nil {
            subscription = meetings.$entries.dropFirst().sink { [weak self, weak meetings] entries in
                guard let self, let meetings else { return }
                // Published sends in willSet, so the store still contains the previous statuses.
                let previous = Set(meetings.entries.lazy.filter { $0.status == .completed }.map(\.id))
                for entry in entries.reversed() where entry.status == .completed && !previous.contains(entry.id) {
                    var item = Item(entry)
                    item.event = "meeting.completed"
                    feed.append((cursor, item))
                    cursor = UUID()
                    if feed.count > 100 { feed.removeFirst() }
                }
            }
        }
        guard let token, token != cursor.uuidString else { return .success(Page(cursor: cursor, events: [])) }
        guard let start = feed.firstIndex(where: { $0.after.uuidString == token }) else { return .failure("cursor_expired") }
        let visible = Set(meetings.entries.map(\.id))
        return .success(Page(cursor: cursor, events: feed[start...].map(\.item).filter { visible.contains($0.id) }))
    }

    nonisolated private struct Page: Encodable {
        let cursor: UUID
        let events: [Item]
    }

    nonisolated private struct Item: Encodable {
        let id: UUID
        let createdAt: String
        let durationSeconds: TimeInterval?
        let status: String
        let wordCount: Int?
        let link: String
        let evicted: Bool
        var event: String?
        var text: String?
        var excerpt: String?

        init(_ entry: MeetingHistoryEntry) {
            id = entry.id
            createdAt = entry.createdAt.ISO8601Format()
            durationSeconds = entry.duration
            status = entry.status.rawValue
            wordCount = entry.recognizedWordCount
            link = "voicepen://meetings/\(entry.id)"
            evicted = entry.isTextPayloadEvicted
        }

        init(_ entry: VoiceHistoryEntry) {
            id = entry.id
            createdAt = entry.createdAt.ISO8601Format()
            durationSeconds = entry.duration
            status = entry.status.rawValue
            wordCount = entry.usageWordCount
            link = "voicepen://dictations/\(entry.id)"
            evicted = entry.isTextPayloadEvicted
        }

        func detail(_ body: String) -> AgentResponse {
            if evicted { return .failure("text_unavailable") }
            guard !body.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return .failure(status == "failed" || status == "partial" ? "incomplete" : "text_unavailable")
            }
            var item = self
            item.text = body
            return .success(item)
        }
    }

    nonisolated private struct Filter: Sendable {
        let limit: Int
        let since: Date

        init?(_ arguments: [String: String]) {
            guard arguments.keys.allSatisfy({ ["since", "limit", "query"].contains($0) }),
                let limit = Int(arguments["limit"] ?? "20"), (1...100).contains(limit)
            else { return nil }
            self.limit = limit
            let calendar = Calendar.current
            guard let value = arguments["since"] else {
                since = .distantPast
                return
            }
            if value == "today" {
                since = calendar.startOfDay(for: Date())
            } else if value.hasSuffix("d"), let days = Int(value.dropLast()), (1...36500).contains(days),
                let date = calendar.date(byAdding: .day, value: -days, to: Date())
            {
                since = date
            } else if let date = try? Date(value, strategy: Date.ISO8601FormatStyle(includingFractionalSeconds: value.contains("."))) {
                since = date
            } else {
                return nil
            }
        }

        func search(
            _ query: String,
            dictations: [VoiceHistoryEntry],
            meetings: [MeetingHistoryEntry],
            source: MeetingHistoryStore.TranscriptSource
        ) -> AgentResponse {
            var results: [Item] = []
            var voice = dictations[...]
            var recorded = meetings[...]
            var load: ((UUID) throws -> String?)?
            do {
                while results.count < limit {
                    var item: Item
                    let text: String
                    if let entry = recorded.first, entry.createdAt >= (voice.first?.createdAt ?? .distantPast) {
                        guard entry.createdAt >= since else { break }
                        recorded.removeFirst()
                        guard !entry.isTextPayloadEvicted else { continue }
                        if load == nil { load = try source.open() }
                        guard let body = try load?(entry.id) else { continue }
                        item = Item(entry)
                        text = body
                    } else if let entry = voice.first, entry.createdAt >= since {
                        voice.removeFirst()
                        guard !entry.isTextPayloadEvicted else { continue }
                        item = Item(entry)
                        text = entry.finalText
                    } else {
                        break
                    }
                    guard let match = text.range(of: query, options: .caseInsensitive) else { continue }
                    let start = text.index(match.lowerBound, offsetBy: -60, limitedBy: text.startIndex) ?? text.startIndex
                    item.excerpt = String(text[start...].prefix(240))
                    results.append(item)
                }
                return .success(["items": results])
            } catch {
                return .failure("unavailable")
            }
        }
    }
}
