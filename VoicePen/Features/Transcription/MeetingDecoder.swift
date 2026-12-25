import Foundation

// Used only by the ordered native stream consumer. A long pause lets the
// predictor release its language bias before the next utterance.
nonisolated final class MeetingDecoder: NativeDictationSession, @unchecked Sendable {
    private let begin: @Sendable () throws -> any NativeDictationSession
    private var current: (any NativeDictationSession)?
    private var frameEnergy = 0.0
    private var frameSamples = 0
    private var quietFrames = 0
    private var heardActivity = false
    private var submitted = 0
    private var diagnostics: TranscriptionExecutionDiagnostics?
    private var texts: [String] = []
    private var segments: [TranscriptionSegment] = []

    init(begin: @escaping @Sendable () throws -> any NativeDictationSession) throws {
        self.begin = begin
        current = try begin()
    }

    func feed(_ samples: [Float], preview: DictationPreview?) throws {
        guard preview == nil else { throw TranscribeError.unsupportedOptions }
        var start = 0
        for (index, sample) in samples.enumerated() {
            frameEnergy += Double(sample) * Double(sample)
            frameSamples += 1
            guard frameSamples == 160 else { continue }
            if frameEnergy < 160 * 0.002 * 0.002 {
                quietFrames += 1
            } else {
                heardActivity = true
                quietFrames = 0
            }
            frameEnergy = 0
            frameSamples = 0
            guard heardActivity, quietFrames >= 80 else { continue }
            try submit(Array(samples[start...index]))
            try commit()
            heardActivity = false
            start = index + 1
        }
        if start < samples.count {
            try submit(start == 0 ? samples : Array(samples[start...]))
        }
    }

    private func submit(_ samples: [Float]) throws {
        if current == nil { current = try begin() }
        try current?.feed(samples, preview: nil)
        submitted += samples.count
    }

    private func commit() throws {
        guard let current else { return }
        let result = try current.finish()
        let previous = diagnostics
        let offset = Double(previous?.inputSampleCount ?? 0) / 16_000
        guard let info = result.executionDiagnostics, info.inputSampleCount == submitted,
            result.text.isEmpty || !result.segments.isEmpty
        else { throw TranscribeError.incompleteOutput }
        diagnostics = TranscriptionExecutionDiagnostics(
            packageID: info.packageID, inputSampleCount: (previous?.inputSampleCount ?? 0) + submitted,
            nativeBackend: info.nativeBackend, loadMilliseconds: info.loadMilliseconds,
            frontendMilliseconds: (previous?.frontendMilliseconds ?? 0) + info.frontendMilliseconds,
            encoderMilliseconds: (previous?.encoderMilliseconds ?? 0) + info.encoderMilliseconds,
            decodingMilliseconds: (previous?.decodingMilliseconds ?? 0) + info.decodingMilliseconds)
        if !result.text.isEmpty { texts.append(result.text) }
        for segment in result.segments {
            let words = segment.words.map {
                TranscriptionWord(text: $0.text, startTime: offset + $0.startTime, endTime: offset + $0.endTime)
            }
            segments.append(
                TranscriptionSegment(
                    text: segment.text, startTime: offset + segment.startTime,
                    endTime: offset + segment.endTime, words: words))
        }
        submitted = 0
        self.current = nil
    }

    func finish() throws -> TranscriptionClientResult {
        if diagnostics == nil, let current { return try current.finish() }
        try commit()
        return TranscriptionClientResult(text: texts.joined(separator: " "), segments: segments, executionDiagnostics: diagnostics)
    }
}
