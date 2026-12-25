import AppKit

@MainActor
enum TranscriptReviewText {
    static let explanation = "Highlighted words may need review. Unhighlighted words can still contain mistakes."

    static func attributedText(_ text: String, hints: [WordConfidence], font: NSFont, foregroundColor: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: foregroundColor])
        let count = result.length
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 5
        paragraph.paragraphSpacing = 8
        result.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: count))
        for hint in hints {
            guard hint.location >= 0, hint.length > 0, hint.location <= count, hint.length <= count - hint.location,
                (text as NSString).substring(with: hint.range) == hint.text,
                hint.needsReview
            else { continue }
            result.addAttributes(
                [
                    .backgroundColor: NSColor.systemOrange.withAlphaComponent(0.22),
                    .underlineStyle: NSUnderlineStyle.single.rawValue,
                    .underlineColor: NSColor.systemOrange,
                    .toolTip: "Review this word"
                ], range: hint.range)
        }
        return result
    }

    private static let turnHeader = try? NSRegularExpression(
        pattern: #"(?m)^(?:(\[\d{2}:\d{2}:\d{2} - \d{2}:\d{2}:\d{2}\]) )?(?:(Speaker \d+:) )?(?=\S)"#
    )

    static func meetingText(_ text: String, font: NSFont, foregroundColor: NSColor) -> NSAttributedString {
        let result = NSMutableAttributedString(string: text, attributes: [.font: font, .foregroundColor: foregroundColor])
        let range = NSRange(location: 0, length: result.length)
        let body = NSMutableParagraphStyle()
        body.lineSpacing = 5
        body.paragraphSpacing = 15
        result.addAttribute(.paragraphStyle, value: body, range: range)

        let timeFont = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        let speakerFont = NSFont.systemFont(ofSize: 13, weight: .semibold)
        let timeWidth = ("[00:00:00 - 00:00:00]" as NSString).size(withAttributes: [.font: timeFont]).width
        let timed = NSMutableParagraphStyle()
        timed.setParagraphStyle(body)
        timed.headIndent = ceil(timeWidth) + 14
        timed.tabStops = [NSTextTab(textAlignment: .left, location: timed.headIndent)]
        let original = text as NSString
        turnHeader?.enumerateMatches(in: text, range: range) { match, _, _ in
            guard let match, match.range.length > 0 else { return }
            // Both display separators occupy the same UTF-16 range as the original space.
            let timestamp = match.range(at: 1)
            if timestamp.location != NSNotFound {
                let paragraph = original.paragraphRange(for: timestamp)
                result.addAttribute(.paragraphStyle, value: timed, range: paragraph)
                result.addAttributes([.font: timeFont, .foregroundColor: NSColor.secondaryLabelColor], range: timestamp)
                result.replaceCharacters(in: NSRange(location: NSMaxRange(timestamp), length: 1), with: "\t")
            }
            let speaker = match.range(at: 2)
            if speaker.location != NSNotFound {
                result.addAttributes([.font: speakerFont, .foregroundColor: NSColor.secondaryLabelColor], range: speaker)
                result.replaceCharacters(in: NSRange(location: NSMaxRange(speaker), length: 1), with: "\u{2028}")
            }
        }
        return result
    }

    static func selectedPlainText(_ text: String, range: NSRange) -> String? {
        let count = text.utf16.count
        guard range.location >= 0, range.length > 0, range.location <= count, range.length <= count - range.location,
            Range(range, in: text) != nil
        else { return nil }
        return (text as NSString).substring(with: range)
    }
}
