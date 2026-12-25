import Foundation

nonisolated struct RecordingResult: Equatable, Sendable {
    let url: URL
    let startedAt: Date
    let endedAt: Date
    var writtenFrameCount: Int?
    var sampleRate: Double = 16_000
    var processedSamples: [Float]?
    var inputDeviceName: String?

    var duration: TimeInterval {
        if let writtenFrameCount, sampleRate > 0 {
            return Double(writtenFrameCount) / sampleRate
        }
        return endedAt.timeIntervalSince(startedAt)
    }
}
