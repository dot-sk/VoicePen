import Foundation

nonisolated struct TranscriptionSegment: Equatable, Sendable {
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval
    let words: [TranscriptionWord]

    init(text: String, startTime: TimeInterval, endTime: TimeInterval, words: [TranscriptionWord] = []) {
        self.text = text
        self.startTime = max(0, startTime)
        self.endTime = max(self.startTime, endTime)
        self.words = words
    }
}

nonisolated struct TranscriptionWord: Equatable, Sendable {
    let text: String
    let startTime: TimeInterval
    let endTime: TimeInterval

    init(text: String, startTime: TimeInterval, endTime: TimeInterval) {
        self.text = text
        self.startTime = max(0, startTime)
        self.endTime = max(self.startTime, endTime)
    }
}

nonisolated struct TranscriptionClientResult: Equatable, Sendable {
    let text: String
    let segments: [TranscriptionSegment]
    let modelMetadata: VoiceTranscriptionModelMetadata?
    let executionDiagnostics: TranscriptionExecutionDiagnostics?
    let confidence: TranscriptConfidence?

    init(
        text: String,
        segments: [TranscriptionSegment] = [],
        modelMetadata: VoiceTranscriptionModelMetadata? = nil,
        executionDiagnostics: TranscriptionExecutionDiagnostics? = nil,
        confidence: TranscriptConfidence? = nil
    ) {
        self.text = text
        self.segments = segments
        self.modelMetadata = modelMetadata
        self.executionDiagnostics = executionDiagnostics
        self.confidence = confidence
    }
}

nonisolated struct TranscriptionOptions: OptionSet, Equatable, Sendable {
    let rawValue: UInt8

    static let timestamps = Self(rawValue: 1 << 0)
    static let voiceActivityDetection = Self(rawValue: 1 << 1)
}

nonisolated struct TranscriptionRequest: Equatable, Sendable {
    let audioURL: URL
    let glossaryPrompt: String
    let language: String
    let options: TranscriptionOptions

    init(
        audioURL: URL,
        glossaryPrompt: String,
        language: String,
        options: TranscriptionOptions = []
    ) {
        self.audioURL = audioURL
        self.glossaryPrompt = glossaryPrompt
        self.language = language
        self.options = options
    }
}

nonisolated struct PreparedTranscription: @unchecked Sendable {
    typealias Operation = (TranscriptionRequest) async throws -> TranscriptionClientResult

    private let operation: Operation
    let capabilities: RecognitionCapabilities

    let selectedModel: ModelManifestModel?
    let dictationLanguage: String?

    init(selectedModel: ModelManifestModel? = nil, capabilities: RecognitionCapabilities = .whisper, dictationLanguage: String? = nil, operation: @escaping Operation) {
        self.selectedModel = selectedModel
        self.capabilities = capabilities
        self.dictationLanguage = dictationLanguage
        self.operation = operation
    }

    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionClientResult {
        try Task.checkCancellation()
        let result = try await operation(capabilities.effectiveRequest(request))
        try Task.checkCancellation()
        return result
    }
}

nonisolated protocol TranscriptionClient: AnyObject, Sendable {
    @MainActor func makeDictationStream(preview: DictationPreview?) -> DictationStream?
    func prepareTranscription() async throws -> PreparedTranscription
    func prepareDictation(audioURL: URL) async throws -> PreparedTranscription
    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionClientResult
}

extension TranscriptionClient {
    @MainActor func makeDictationStream(preview: DictationPreview?) -> DictationStream? { nil }

    func prepareDictation(audioURL: URL) async throws -> PreparedTranscription {
        try await prepareTranscription()
    }

    func prepareTranscription() async throws -> PreparedTranscription {
        PreparedTranscription { [self] request in
            try await transcribe(request)
        }
    }
}
