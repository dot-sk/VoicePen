import Foundation

nonisolated enum NemotronRecoveryPolicy {
    static let maximumInputSamples = 5 * 16_000
    static let leadingContextSamples = 4_800

    static func allowsRecovery(text: String, sampleCount: Int) -> Bool {
        sampleCount > 0 && sampleCount <= maximumInputSamples && text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func inputWithContext(_ samples: [Float]) -> [Float] {
        Array(repeating: 0, count: leadingContextSamples) + samples
    }

    static func result(first: TranscriptionClientResult, recovery: TranscriptionClientResult, originalSampleCount: Int) -> TranscriptionClientResult {
        let diagnostics: TranscriptionExecutionDiagnostics?
        if let original = first.executionDiagnostics, let retry = recovery.executionDiagnostics {
            var combined = TranscriptionExecutionDiagnostics(
                packageID: original.packageID, inputSampleCount: originalSampleCount, nativeBackend: original.nativeBackend,
                loadMilliseconds: original.loadMilliseconds,
                frontendMilliseconds: original.frontendMilliseconds + retry.frontendMilliseconds,
                encoderMilliseconds: original.encoderMilliseconds + retry.encoderMilliseconds,
                decodingMilliseconds: original.decodingMilliseconds + retry.decodingMilliseconds)
            if let firstInference = original.inferenceMilliseconds, let retryInference = retry.inferenceMilliseconds {
                combined.inferenceMilliseconds = firstInference + retryInference
            }
            diagnostics = combined
        } else {
            diagnostics = first.executionDiagnostics
        }
        return TranscriptionClientResult(
            text: recovery.text, segments: recovery.segments, modelMetadata: first.modelMetadata,
            executionDiagnostics: diagnostics, confidence: recovery.confidence)
    }
}
