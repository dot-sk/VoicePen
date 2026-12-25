import Foundation

nonisolated protocol WhisperCppTranscribing: Sendable {
    func releaseResources(except modelID: String?) async
    func releaseResourcesForDeletion(modelID: String) async -> Bool
    func prepareTranscription(
        model: ModelManifestModel,
        decodingProfile: LocalDecodingProfile
    ) async throws -> PreparedTranscription

    func transcribe(
        _ request: TranscriptionRequest,
        model: ModelManifestModel,
        decodingProfile: LocalDecodingProfile
    ) async throws -> TranscriptionClientResult

    func warmUp(
        model: ModelManifestModel,
        language: String,
        decodingProfile: LocalDecodingProfile
    ) async throws
}

extension WhisperCppTranscribing {
    func releaseResources(except modelID: String?) async {}
    func releaseResourcesForDeletion(modelID: String) async -> Bool { true }
    func prepareTranscription(
        model: ModelManifestModel,
        decodingProfile: LocalDecodingProfile
    ) async throws -> PreparedTranscription {
        PreparedTranscription { request in
            try await self.transcribe(
                request,
                model: model,
                decodingProfile: decodingProfile
            )
        }
    }

    func prepareTranscription(model: ModelManifestModel) async throws -> PreparedTranscription {
        try await prepareTranscription(model: model, decodingProfile: .standard)
    }

    func transcribe(
        _ request: TranscriptionRequest,
        model: ModelManifestModel
    ) async throws -> TranscriptionClientResult {
        try await transcribe(request, model: model, decodingProfile: .standard)
    }

    func warmUp(model: ModelManifestModel, language: String) async throws {
        try await warmUp(model: model, language: language, decodingProfile: .standard)
    }

}

extension WhisperCppTranscriptionClient: WhisperCppTranscribing {}

@MainActor
final class RoutingTranscriptionClient: TranscriptionClient, ModelWarmupClient {
    private let automaticRouting: AutomaticDictationRouting?
    private let modelProvider: () -> ModelManifestModel
    private let decodingProfileProvider: () -> LocalDecodingProfile
    private let whisperCppClient: WhisperCppTranscribing
    private let nativeClient: WhisperCppTranscribing?

    init(
        modelProvider: @escaping () -> ModelManifestModel,
        decodingProfileProvider: @escaping () -> LocalDecodingProfile = { .standard },
        whisperCppClient: WhisperCppTranscribing,
        nativeClient: WhisperCppTranscribing? = nil,
        automaticRouting: AutomaticDictationRouting? = nil
    ) {
        self.automaticRouting = automaticRouting
        self.modelProvider = modelProvider
        self.decodingProfileProvider = decodingProfileProvider
        self.whisperCppClient = whisperCppClient
        self.nativeClient = nativeClient
    }

    @MainActor private func selection() -> (ModelManifestModel, LocalDecodingProfile) {
        (modelProvider(), decodingProfileProvider())
    }

    func prepareTranscription() async throws -> PreparedTranscription {
        let (model, profile) = await MainActor.run { selection() }
        return try await prepare(model: model, savedProfile: profile, route: nil)
    }

    func makeDictationStream(preview: DictationPreview?) -> DictationStream? {
        guard let native = nativeClient as? TranscribeTranscriptionClient else { return nil }
        let model = modelProvider()
        guard model.backendKind == .gigaAM || model.backendKind == .nemotron else { return nil }
        return DictationStream(model: model, preview: preview) { packets in
            try await native.stream(model: model, packets: packets, preview: preview)
        }
    }

    func prepareDictation(audioURL: URL) async throws -> PreparedTranscription {
        let (fallback, profile) = await MainActor.run { selection() }
        let route = try await automaticRouting?.route(audioURL: audioURL, fallback: fallback)
        let model = route?.model ?? fallback
        if route != nil {
            await releaseInactiveResources(selectedModelID: model.id)
            try Task.checkCancellation()
        }
        return try await prepare(model: model, savedProfile: profile, route: route)
    }

    private func prepare(
        model: ModelManifestModel, savedProfile: LocalDecodingProfile, route: AutomaticDictationRouting.Route?
    ) async throws -> PreparedTranscription {
        let capabilities = RecognitionCapabilities(model: model)
        let decodingProfile = capabilities.effectiveProfile(savedProfile)
        let language = route.map { $0.detectedLanguage ?? "auto" }
        var modelMetadata = VoiceTranscriptionModelMetadata(model: model)
        modelMetadata.detectedLanguage = route?.detectedLanguage
        modelMetadata.recognitionLanguage = language.map(capabilities.effectiveLanguage)

        let backend: WhisperCppTranscribing
        switch model.backendKind {
        case .whisperCpp: backend = whisperCppClient
        case .gigaAM, .nemotron:
            guard let nativeClient else { throw TranscriptionError.unsupportedModel(model.id) }
            backend = nativeClient
        case .unsupported: throw TranscriptionError.unsupportedModel(model.id)
        }
        let prepared = try await backend.prepareTranscription(
            model: model,
            decodingProfile: decodingProfile
        )
        return PreparedTranscription(selectedModel: route == nil ? model : nil, capabilities: capabilities, dictationLanguage: language) { request in
            let result = try await prepared.transcribe(request)
            return TranscriptionClientResult(
                text: result.text,
                segments: result.segments,
                modelMetadata: modelMetadata,
                executionDiagnostics: result.executionDiagnostics,
                confidence: result.confidence
            )
        }
    }

    func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionClientResult {
        let prepared = try await prepareTranscription()
        return try await prepared.transcribe(request)
    }

    func releaseInactiveResources(selectedModelID: String?) async {
        await whisperCppClient.releaseResources(except: selectedModelID)
        await nativeClient?.releaseResources(except: selectedModelID)
    }

    func releaseResourcesForDeletion(modelID: String) async -> Bool {
        guard await whisperCppClient.releaseResourcesForDeletion(modelID: modelID) else { return false }
        return await nativeClient?.releaseResourcesForDeletion(modelID: modelID) ?? true
    }

    func warmUp(model: ModelManifestModel, language: String) async throws {
        switch model.backendKind {
        case .whisperCpp:
            try await whisperCppClient.warmUp(
                model: model,
                language: language,
                decodingProfile: .standard
            )
        case .gigaAM, .nemotron:
            guard let nativeClient else { throw TranscriptionError.unsupportedModel(model.id) }
            let effectiveLanguage = RecognitionCapabilities(model: model).effectiveLanguage(language)
            try await nativeClient.warmUp(model: model, language: effectiveLanguage, decodingProfile: .standard)
        case .unsupported:
            throw TranscriptionError.unsupportedModel(model.id)
        }
    }
}
