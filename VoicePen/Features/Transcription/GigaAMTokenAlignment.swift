import Foundation

nonisolated enum GigaAMTokenAlignment {
    static func segments(text: String, tokens: [GigaAMAlignedToken], duration: TimeInterval) -> [TranscriptionSegment]? {
        guard let aligned = alignedWords(text: text, tokens: tokens, duration: duration) else { return nil }
        var result: [TranscriptionSegment] = []
        var startIndex = aligned.startIndex
        for index in aligned.indices.dropFirst() {
            let first = aligned[startIndex]
            let previous = aligned[index - 1]
            let next = aligned[index]
            if next.word.endTime - first.word.startTime > 20 || next.word.startTime - previous.word.endTime > 3
                || text[first.range.lowerBound..<next.range.upperBound].count > 240
            {
                result.append(makeSegment(text: text, words: aligned[startIndex..<index]))
                startIndex = index
            }
        }
        result.append(makeSegment(text: text, words: aligned[startIndex...]))
        return result
    }

    static func segment(text: String, tokens: [GigaAMAlignedToken], duration: TimeInterval) -> TranscriptionSegment? {
        guard let aligned = alignedWords(text: text, tokens: tokens, duration: duration) else { return nil }
        return makeSegment(text: text, words: aligned[...])
    }

    private typealias AlignedWord = (word: TranscriptionWord, range: Range<String.Index>)

    private static func makeSegment(text: String, words: ArraySlice<AlignedWord>) -> TranscriptionSegment {
        let first = words[words.startIndex]
        let last = words[words.index(before: words.endIndex)]
        return TranscriptionSegment(
            text: String(text[first.range.lowerBound..<last.range.upperBound]),
            startTime: first.word.startTime,
            endTime: last.word.endTime,
            words: words.map(\.word)
        )
    }

    private static func alignedWords(text: String, tokens: [GigaAMAlignedToken], duration: TimeInterval) -> [AlignedWord]? {
        guard duration.isFinite, duration > 0,
            let pieces = GigaAMTokenText.matchingPieces(text: text, tokens: tokens)
        else { return nil }

        var spans: [(bytes: Range<Int>, start: TimeInterval, end: TimeInterval)] = []
        spans.reserveCapacity(tokens.count)
        var byteOffset = 0
        var previousStart: Int64 = 0
        var previousEnd: Int64 = 0
        let durationMilliseconds = duration * 1_000
        // A final 40 ms encoder frame can end after the last source sample.
        let maxFrameEnd = durationMilliseconds.rounded(.up) + 39
        for (token, piece) in zip(tokens, pieces) where !piece.isEmpty {
            guard token.startMilliseconds >= previousStart, token.endMilliseconds >= previousEnd,
                token.endMilliseconds >= token.startMilliseconds, Double(token.startMilliseconds) < durationMilliseconds,
                Double(token.endMilliseconds) <= maxFrameEnd
            else { return nil }
            previousStart = token.startMilliseconds
            previousEnd = token.endMilliseconds
            let endByte = byteOffset + piece.count
            spans.append(
                (
                    byteOffset..<endByte,
                    min(Double(token.startMilliseconds) / 1_000, duration),
                    min(Double(token.endMilliseconds) / 1_000, duration)
                ))
            byteOffset = endByte
        }

        var words: [AlignedWord] = []
        var spanIndex = 0
        var previousWordEnd = text.startIndex
        var previousEndByte = 0
        for word in text.split(whereSeparator: \.isWhitespace) {
            let startByte = previousEndByte + text.utf8.distance(from: previousWordEnd, to: word.startIndex)
            let endByte = startByte + word.utf8.count
            while spans[spanIndex].bytes.upperBound <= startByte { spanIndex += 1 }
            let start = spans[spanIndex].start
            while spans[spanIndex].bytes.upperBound < endByte { spanIndex += 1 }
            words.append(
                (
                    TranscriptionWord(text: String(word), startTime: start, endTime: spans[spanIndex].end),
                    word.startIndex..<word.endIndex
                ))
            previousWordEnd = word.endIndex
            previousEndByte = endByte
        }
        return words.isEmpty ? nil : words
    }
}
