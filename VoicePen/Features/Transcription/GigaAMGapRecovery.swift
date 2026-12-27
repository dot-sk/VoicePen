import Foundation

nonisolated enum GigaAMGapRecovery {
    static let sampleLimit = 180 * 16_000

    static func recover(
        _ original: TranscriptionClientResult, tokens: [GigaAMAlignedToken], samples: [Float],
        speech: ([Float], Range<Int>) -> Bool?, cancelled: () -> Bool, decode: ([Float]) throws -> String
    ) throws -> TranscriptionClientResult {
        guard samples.count <= sampleLimit, tokens.count > 1,
            let pieces = GigaAMTokenText.matchingPieces(text: original.text, tokens: tokens)
        else { return original }
        var offset = 0
        var gaps: [(range: Range<Int>, offset: Int)] = []
        for i in 1..<tokens.count {
            offset += pieces[i - 1].count
            let a = tokens[i - 1].startMilliseconds
            let b = tokens[i].startMilliseconds
            guard a >= 0, b >= a, b <= samples.count / 16 else { return original }
            if (1_280...8_000).contains(b - a) {
                gaps.append((Int(a) * 16..<Int(b) * 16, offset))
            }
        }
        guard !gaps.isEmpty else { return original }

        let text = original.text
        let words = text.split(whereSeparator: \.isWhitespace)
        let keys = words.map(key)
        // Keep the native gate bounded even on long, hesitant dictations.
        for gap in gaps.sorted(by: { $0.range.count > $1.range.count }).prefix(3) {
            if cancelled() { throw CancellationError() }
            let index = text.utf8.index(text.startIndex, offsetBy: gap.offset)
            guard let boundary = index.samePosition(in: text) else { continue }
            guard let right = words.firstIndex(where: { $0.startIndex >= boundary }), right > 0 else { continue }
            let left = words[right - 1]
            guard left.endIndex <= boundary || text[boundary..<left.endIndex].allSatisfy(\.isPunctuation) else { continue }
            let before = keys[right - 1]
            let after = keys[right]
            guard !before.isEmpty, !after.isEmpty, before != after,
                keys.indices.dropFirst().filter({ keys[$0 - 1] == before && keys[$0] == after }).count == 1
            else { continue }

            func window(_ context: Int) -> Range<Int> {
                max(0, gap.range.lowerBound - context)..<min(samples.count, gap.range.upperBound + context)
            }
            let short = window(32_000)
            let wide = window(64_000)
            // Exclude the edges where neighboring token emissions can lag speech.
            let interior = (gap.range.lowerBound + 3_200)..<(gap.range.upperBound - 1_920)
            guard short != wide, speech(samples, interior) == true else { continue }
            func candidate(_ range: Range<Int>) throws -> String? {
                if cancelled() { throw CancellationError() }
                let result = try decode(Array(samples[range]))
                if cancelled() { throw CancellationError() }
                return insertion(in: result, before: before, after: after)
            }
            do {
                guard let addition = try candidate(short), let confirmed = try candidate(wide),
                    addition.lowercased() == confirmed.lowercased()
                else { continue }
                var updated = text
                updated.insert(contentsOf: addition + " ", at: words[right].startIndex)
                return TranscriptionClientResult(
                    text: updated, modelMetadata: original.modelMetadata, executionDiagnostics: original.executionDiagnostics,
                    confidence: original.confidence?.remapped(from: text, to: updated))
            } catch {
                if cancelled() || error is CancellationError { throw CancellationError() }
                return original
            }
        }
        return original
    }

    private static func key(_ word: Substring) -> String {
        word.trimmingCharacters(in: .punctuationCharacters).lowercased()
    }

    private static func insertion(in text: String, before: String, after: String) -> String? {
        let words = text.split(whereSeparator: \.isWhitespace)
        let keys = words.map(key)
        guard let a = keys.firstIndex(of: before), a == keys.lastIndex(of: before),
            let b = keys.firstIndex(of: after), b == keys.lastIndex(of: after),
            (2...6).contains(b - a)
        else { return nil }
        let added = words[(a + 1)..<b]
        guard added.allSatisfy({ $0.allSatisfy { $0.isLetter || $0.isNumber || $0 == "-" } }) else { return nil }
        return added.joined(separator: " ")
    }
}
