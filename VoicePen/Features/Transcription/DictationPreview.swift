import Foundation

// This channel has one native producer. Cancellation can also arrive from capture or the UI.
nonisolated final class DictationPreview: @unchecked Sendable {
    static let characterLimit = 512
    private let lock = NSLock()
    private var active = true
    private var previous = ""
    private let output: AsyncStream<String>.Continuation
    let updates: AsyncStream<String>

    init() {
        (updates, output) = AsyncStream.makeStream(bufferingPolicy: .bufferingNewest(1))
    }

    var isActive: Bool { lock.withLock { active } }

    func publishUTF8(_ bytes: UnsafeBufferPointer<UInt8>) {
        // A token boundary need not be a scalar boundary. Never decode a split scalar as a replacement character.
        var tail = bytes.suffix(4096)
        if bytes.count > tail.count {
            tail = tail.drop(while: { $0 & 0xC0 == 0x80 })
        }
        if let index = tail.lastIndex(where: { $0 & 0xC0 != 0x80 }) {
            let width = (~tail[index]).leadingZeroBitCount
            if (2...4).contains(width), tail.distance(from: index, to: tail.endIndex) < width {
                tail = tail[..<index]
            }
        }
        guard let text = String(validating: tail, as: UTF8.self) else {
            invalidate()
            return
        }
        publish(text)
    }

    func publish(_ text: String) {
        let ending = String(text.suffix(Self.characterLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
        lock.withLock {
            guard active, previous != ending else { return }
            previous = ending
            output.yield(ending)
        }
    }

    func invalidate() {
        lock.withLock {
            guard active else { return }
            active = false
            previous = ""
            output.yield("")
            output.finish()
        }
    }
}
