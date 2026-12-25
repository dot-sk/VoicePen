import Foundation

struct TranscriptPanels {
    private(set) var library = true
    private(set) var inspector = false

    mutating func toggleLibrary() {
        library.toggle()
        if library { inspector = false }
    }

    mutating func toggleInspector() {
        inspector.toggle()
        if inspector { library = false }
    }

    mutating func openSearch() {
        library = true
        inspector = false
    }
}

struct TranscriptMatches: Equatable {
    private(set) var ranges: [NSRange] = []
    private(set) var index = 0

    init(text: String = "", query: String = "") {
        guard !query.isEmpty else { return }
        let source = text as NSString
        var start = 0
        while start < source.length {
            let rest = NSRange(location: start, length: source.length - start)
            let found = source.range(of: query, options: .caseInsensitive, range: rest)
            guard found.location != NSNotFound, found.length > 0 else { break }
            ranges.append(found)
            start = NSMaxRange(found)
        }
    }

    var selected: NSRange? { ranges.isEmpty ? nil : ranges[index] }

    mutating func advance(_ direction: Int) {
        guard !ranges.isEmpty else { return }
        index = (index + direction + ranges.count) % ranges.count
    }
}

enum TranscriptCorrection: LocalizedError {
    case empty, conflict

    var errorDescription: String? {
        switch self {
        case .empty: "Enter two different spellings."
        case .conflict: "A dictionary term already uses this spelling."
        }
    }

    static func make(from: String, to: String, existing: [TermEntry]) throws -> TermEntry {
        let variant = from.trimmed
        let canonical = to.trimmed
        guard !variant.isEmpty, !canonical.isEmpty, variant != canonical else { throw Self.empty }
        let key = variant.lowercased()
        let target = canonical.lowercased()
        for item in existing {
            guard item.canonical.lowercased() != key || key == target,
                !item.variants.contains(where: { [key, target].contains($0.lowercased()) })
            else { throw Self.conflict }
        }
        if var item = existing.first(where: { $0.canonical.lowercased() == target }) {
            guard item.canonical == canonical else { throw Self.conflict }
            item.variants.append(variant)
            return item
        }
        return TermEntry(id: UUID().uuidString, canonical: canonical, variants: [variant])
    }
}

enum QuickHistory {
    enum Action { case insert, copy, cancel }
    enum Outcome { case dismiss, unavailable, offerCopy }

    static func results(_ entries: [VoiceHistoryEntry], query: String) -> [VoiceHistoryEntry] {
        let needle = query.trimmed
        return entries.filter {
            !$0.isTextPayloadEvicted && !$0.finalText.trimmed.isEmpty && (needle.isEmpty || $0.finalText.localizedStandardContains(needle))
        }.sorted { $0.createdAt > $1.createdAt }
    }

    static func resolve(_ row: VoiceHistoryEntry, in entries: [VoiceHistoryEntry]) -> String? {
        guard let current = entries.first(where: { $0.id == row.id }),
            !current.isTextPayloadEvicted, !current.finalText.trimmed.isEmpty, current.finalText == row.finalText
        else { return nil }
        return current.finalText
    }

    static func perform(
        _ action: Action, selected: VoiceHistoryEntry?, entries: [VoiceHistoryEntry],
        insert: (String) -> Bool, copy: (String) -> Void
    ) -> Outcome {
        if action == .cancel { return .dismiss }
        guard let selected, let text = resolve(selected, in: entries) else { return .unavailable }
        if action == .copy {
            copy(text)
            return .dismiss
        }
        return insert(text) ? .dismiss : .offerCopy
    }
}
