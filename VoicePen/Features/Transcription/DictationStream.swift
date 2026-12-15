import Foundation

nonisolated protocol NativeDictationSession: Sendable {
    func feed(_ samples: [Float], preview: DictationPreview?) throws
    func finish() throws -> TranscriptionClientResult
}

// One producer (raw capture or suppression worker) and one ordered native consumer.
nonisolated final class DictationStream: Sendable {
    typealias Packets = AsyncStream<[Float]>
    private let preview: DictationPreview?
    private let input: Packets.Continuation
    private let consumer: Task<TranscriptionClientResult?, Never>
    private let model: ModelManifestModel

    init(
        model: ModelManifestModel, preview: DictationPreview? = nil, capacity: Int = 128,
        recognize: @escaping @Sendable (Packets) async throws -> TranscriptionClientResult
    ) {
        self.model = model
        self.preview = preview
        let (packets, input) = Packets.makeStream(bufferingPolicy: .bufferingOldest(capacity))
        self.input = input
        consumer = Task(priority: .utility) {
            do {
                let result = try await recognize(packets)
                try Task.checkCancellation()
                return result
            } catch {
                preview?.invalidate()
                return nil
            }
        }
    }

    func append(_ samples: [Float]) {
        guard !samples.isEmpty, !consumer.isCancelled else { return }
        guard samples.count <= 16_000, case .enqueued = input.yield(samples) else {
            cancel()
            return
        }
    }

    func cancel() {
        preview?.invalidate()
        consumer.cancel()
        input.finish()
    }

    func finish(for selected: ModelManifestModel?, expectedSamples: Int?, language: String) async throws -> TranscriptionClientResult? {
        guard model == selected, let expectedSamples, expectedSamples > 0 else {
            cancel()
            return nil
        }
        input.finish()
        let result = await withTaskCancellationHandler {
            await consumer.value
        } onCancel: {
            cancel()
        }
        try Task.checkCancellation()
        guard !consumer.isCancelled, let result, result.executionDiagnostics?.inputSampleCount == expectedSamples,
            !TranscriptionPostFilter.sanitize(result.text).trimmed.isEmpty
        else { return nil }
        var metadata = VoiceTranscriptionModelMetadata(model: model)
        metadata.recognitionLanguage = language
        return TranscriptionClientResult(
            text: result.text, modelMetadata: metadata, executionDiagnostics: result.executionDiagnostics, confidence: result.confidence)
    }

    deinit { cancel() }
}
