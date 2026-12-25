import Foundation

nonisolated struct DictionaryPhraseResult: Equatable, Sendable {
    let text: String
    let replacementCount: Int
}

nonisolated struct TermNormalizer: Sendable {
    typealias UsageRecorder = @Sendable ([String: Int]) -> Void
    private let recordUsage: UsageRecorder?
    private let replacementRules: [ReplacementRule]

    init(entries: [TermEntry], recordUsage: UsageRecorder? = nil) {
        self.recordUsage = recordUsage
        self.replacementRules =
            entries
            .sorted { lhs, rhs in
                if lhs.canonical.count == rhs.canonical.count {
                    return lhs.canonical.localizedCaseInsensitiveCompare(rhs.canonical) == .orderedAscending
                }
                return lhs.canonical.count > rhs.canonical.count
            }
            .flatMap { entry in
                entry.variants
                    .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
                    .sorted {
                        if $0.count == $1.count {
                            return $0.localizedCaseInsensitiveCompare($1) == .orderedAscending
                        }
                        return $0.count > $1.count
                    }
                    .map { variant in
                        ReplacementRule(id: entry.id, canonical: entry.canonical, variant: variant)
                    }
            }
    }

    func normalize(_ rawText: String) throws -> String {
        try apply(to: rawText).text
    }

    func apply(to rawText: String) throws -> DictionaryPhraseResult {
        var normalized = rawText
        var hits: [String: Int] = [:]
        for rule in replacementRules {
            let regex = try rule.regex.get()
            let range = NSRange(normalized.startIndex..<normalized.endIndex, in: normalized)
            let matches = regex.matches(in: normalized, range: range)
            guard !matches.isEmpty else { continue }
            let updated = NSMutableString(string: normalized)
            for match in matches.reversed() {
                let replacement = regex.replacementString(for: match, in: normalized, offset: 0, template: rule.canonical)
                guard updated.substring(with: match.range) != replacement else { continue }
                updated.replaceCharacters(in: match.range, with: replacement)
                hits[rule.id, default: 0] += 1
            }
            normalized = updated as String
        }
        if !hits.isEmpty { recordUsage?(hits) }
        return DictionaryPhraseResult(text: normalized, replacementCount: hits.values.reduce(0, +))
    }

    private struct ReplacementRule: Sendable {
        let id: String
        let canonical: String
        let regex: Result<NSRegularExpression, Error>

        init(id: String, canonical: String, variant: String) {
            self.id = id
            self.canonical = canonical
            let escaped = NSRegularExpression.escapedPattern(for: variant)
            let pattern = #"(?<![\p{L}\p{N}_])"# + escaped + #"(?![\p{L}\p{N}_])"#
            self.regex = Result {
                try NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
            }
        }
    }
}
