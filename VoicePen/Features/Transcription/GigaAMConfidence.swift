import Foundation

nonisolated struct GigaAMAlignedToken: Sendable {
    let text: String
    let startMilliseconds: Int64
    let endMilliseconds: Int64
    let probability: Float?

    init(text: String, startMilliseconds: Int64, endMilliseconds: Int64, probability: Float? = nil) {
        self.text = text
        self.startMilliseconds = startMilliseconds
        self.endMilliseconds = endMilliseconds
        self.probability = probability
    }
}

nonisolated enum GigaAMConfidence {
    static let reviewThreshold: Float = 0.4

    static func extract(text: String, tokens: [GigaAMAlignedToken]) -> TranscriptConfidence? {
        guard let pieces = GigaAMTokenText.matchingPieces(text: text, tokens: tokens) else { return nil }
        let evidence = zip(tokens, pieces).map { token, piece in
            RecognitionTokenConfidence(bytes: piece, probability: token.probability ?? .nan)
        }
        return TranscriptConfidence.extract(text: text, tokens: evidence, reviewThreshold: reviewThreshold)
    }
}

nonisolated enum GigaAMTokenText {
    static func matchingPieces(text: String, tokens: [GigaAMAlignedToken]) -> [[UInt8]]? {
        guard !tokens.isEmpty else { return nil }
        var pieces = tokens.map { token -> [UInt8] in
            let bytes = token.text.utf8
            if bytes.count == 6, token.text.hasPrefix("<0x"), token.text.hasSuffix(">"),
                let byte = UInt8(String(token.text.dropFirst(3).dropLast()), radix: 16)
            {
                return [byte]
            }
            return Array(token.text.replacingOccurrences(of: "▁", with: " ").utf8)
        }
        // The native SentencePiece decoder strips one initial ASCII space.
        if let first = pieces.firstIndex(where: { !$0.isEmpty }), pieces[first].first == 0x20 {
            pieces[first].removeFirst()
        }
        guard pieces.joined().elementsEqual(text.utf8) else { return nil }
        return pieces
    }
}
