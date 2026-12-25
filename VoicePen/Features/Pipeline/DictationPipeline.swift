import Foundation

struct DictationPipelineResult: Equatable, Sendable {
    let rawText: String
    let finalText: String
    let recording: RecordingResult?
    let didAttemptInsertion: Bool
    let timings: VoicePipelineTimings?
    let modelMetadata: VoiceTranscriptionModelMetadata?
    let diagnosticNotes: [String]
    let insertionAction: TextInsertionAction
    let reviewHints: [WordConfidence]

    init(
        rawText: String,
        finalText: String,
        recording: RecordingResult? = nil,
        didAttemptInsertion: Bool = false,
        timings: VoicePipelineTimings? = nil,
        modelMetadata: VoiceTranscriptionModelMetadata? = nil,
        diagnosticNotes: [String] = [],
        insertionAction: TextInsertionAction = .paste,
        reviewHints: [WordConfidence] = []
    ) {
        self.rawText = rawText
        self.finalText = finalText
        self.recording = recording
        self.didAttemptInsertion = didAttemptInsertion
        self.timings = timings
        self.modelMetadata = modelMetadata
        self.diagnosticNotes = diagnosticNotes
        self.insertionAction = insertionAction
        self.reviewHints = reviewHints
    }
}

final class DictationPipeline {
    typealias LLMIntentParserFactory = @Sendable (UserConfig) -> Result<any LLMIntentParsing, LLMClientError>

    private let microphoneDenoiserProvider: () -> (any MicrophoneDenoising)?
    private let recorder: AudioRecordingClient
    private let audioPreprocessor: AudioPreprocessingClient
    private let transcriber: TranscriptionClient
    private let dictionaryStore: DictionaryStore
    private let inserter: TextInsertionClient
    private let overlay: OverlayPresenter
    private let userConfigStore: UserConfigStore
    private let inputGainController: DefaultInputGainControlling
    private let savedAudioScheduler: SavedAudioArchiveScheduling
    private let languageProvider: () -> String
    private let boostDictationInputGainProvider: () -> Bool
    private var shouldEnableDictationInputGainProvider: () -> Bool
    private let saveDictationAudioEnabledProvider: () -> Bool
    private let savedAudioStorageLimitGBProvider: () -> Int
    private let developerModesEnabledProvider: () -> Bool
    private let llmIntentParserEnabledProvider: () -> Bool
    private let developerModeOverrideProvider: () -> DeveloperMode?
    private let activeApplicationProvider: () -> ActiveApplicationInfo?
    private let llmIntentParserFactory: LLMIntentParserFactory
    private let minimumRecordingDuration: TimeInterval
    private let processingTimeout: Duration
    private let now: () -> ContinuousClock.Instant
    private var captureFailureHandler: @MainActor @Sendable () -> Void = {}
    private var activeInputGainRestoreToken: DefaultInputGainRestoreToken?

    init(
        recorder: AudioRecordingClient,
        microphoneDenoiserProvider: @escaping () -> (any MicrophoneDenoising)? = { nil },
        audioPreprocessor: AudioPreprocessingClient = PassthroughAudioPreprocessingClient(),
        transcriber: TranscriptionClient,
        dictionaryStore: DictionaryStore,
        inserter: TextInsertionClient,
        overlay: OverlayPresenter,
        userConfigStore: UserConfigStore = UserConfigStore(),
        inputGainController: DefaultInputGainControlling = NoOpDefaultInputGainController(),
        savedAudioScheduler: SavedAudioArchiveScheduling = NoOpSavedAudioArchiveScheduler(),
        languageProvider: @escaping () -> String = { VoicePenConfig.defaultLanguage },
        boostDictationInputGainProvider: @escaping () -> Bool = { false },
        saveDictationAudioEnabledProvider: @escaping () -> Bool = { false },
        savedAudioStorageLimitGBProvider: @escaping () -> Int = { VoicePenConfig.defaultSavedAudioStorageLimitGB },
        developerModesEnabledProvider: @escaping () -> Bool = { true },
        llmIntentParserEnabledProvider: @escaping () -> Bool = { true },
        developerModeOverrideProvider: @escaping () -> DeveloperMode? = { nil },
        activeApplicationProvider: @escaping () -> ActiveApplicationInfo? = { nil },
        llmIntentParserFactory: @escaping LLMIntentParserFactory = DictationPipeline.defaultLLMIntentParserFactory,
        minimumRecordingDuration: TimeInterval = VoicePenConfig.minimumRecordingDuration,
        processingTimeout: Duration = VoicePenConfig.dictationProcessingTimeout,
        now: @escaping () -> ContinuousClock.Instant = { .now }
    ) {
        self.microphoneDenoiserProvider = microphoneDenoiserProvider
        self.recorder = recorder
        self.audioPreprocessor = audioPreprocessor
        self.transcriber = transcriber
        self.dictionaryStore = dictionaryStore
        self.inserter = inserter
        self.overlay = overlay
        self.userConfigStore = userConfigStore
        self.inputGainController = inputGainController
        self.savedAudioScheduler = savedAudioScheduler
        self.languageProvider = languageProvider
        self.boostDictationInputGainProvider = boostDictationInputGainProvider
        self.shouldEnableDictationInputGainProvider = { true }
        self.saveDictationAudioEnabledProvider = saveDictationAudioEnabledProvider
        self.savedAudioStorageLimitGBProvider = savedAudioStorageLimitGBProvider
        self.developerModesEnabledProvider = developerModesEnabledProvider
        self.llmIntentParserEnabledProvider = llmIntentParserEnabledProvider
        self.developerModeOverrideProvider = developerModeOverrideProvider
        self.activeApplicationProvider = activeApplicationProvider
        self.llmIntentParserFactory = llmIntentParserFactory
        self.minimumRecordingDuration = minimumRecordingDuration
        self.processingTimeout = processingTimeout
        self.now = now
    }

    func setCaptureFailureHandler(_ callback: @escaping @MainActor @Sendable () -> Void) {
        captureFailureHandler = callback
    }

    private var activeStream: DictationStream?
    private var activePreview: DictationPreview?
    private var previewTask: Task<Void, Never>?

    func recordingLevel() -> Double { recorder.currentLevel() ?? 0 }

    func endPreview() {
        guard let preview = activePreview else { return }
        activePreview = nil
        previewTask?.cancel()
        previewTask = nil
        preview.invalidate()
        overlay.updatePreview("")
    }

    private func displayPreview(_ preview: DictationPreview) {
        previewTask = Task { @MainActor [weak self] in
            for await text in preview.updates {
                guard let self, activePreview === preview, !Task.isCancelled else { return }
                guard preview.isActive else {
                    endPreview()
                    return
                }
                overlay.updatePreview(text)
            }
        }
    }

    func start() async throws {
        endPreview()
        let preview = DictationPreview()
        activePreview = preview
        let acceptedAt = now()
        let denoiser = microphoneDenoiserProvider()
        let failureHandler = captureFailureHandler
        overlay.show(.recordingStarting)
        await recorder.setCaptureFailureHandler { Task { @MainActor in failureHandler() } }
        await recorder.configureDenoising(denoiser)
        let gainStartedAt = now()
        activeInputGainRestoreToken =
            boostDictationInputGainProvider() && shouldEnableDictationInputGainProvider()
            ? await inputGainController.boostDefaultInputGain()
            : nil

        let gainFinishedAt = now()
        AppLogger.info(
            String(
                format: "Dictation startup preparation: dispatch=%.3fs, gain=%.3fs", elapsedSeconds(from: acceptedAt, to: gainStartedAt),
                elapsedSeconds(from: gainStartedAt, to: gainFinishedAt)))
        do {
            try Task.checkCancellation()
            let stream = transcriber.makeDictationStream(preview: preview)
            if stream == nil { endPreview() }
            activeStream = stream
            try await recorder.startRecording(stream: stream)
        } catch {
            endPreview()
            activeStream?.cancel()
            activeStream = nil
            await restoreInputGainIfNeeded()
            throw error
        }

        guard !Task.isCancelled else { return }
        overlay.show(.recording)
        if activePreview === preview { displayPreview(preview) }
    }

    private func elapsedSeconds(from start: ContinuousClock.Instant, to end: ContinuousClock.Instant) -> Double {
        let components = start.duration(to: end).components
        return Double(components.seconds) + Double(components.attoseconds) / 1e18
    }

    func setDictationInputGainEligibility(_ provider: @escaping () -> Bool) {
        shouldEnableDictationInputGainProvider = provider
    }

    func discardRecording() async {
        endPreview()
        activeStream?.cancel()
        activeStream = nil
        await recorder.discardRecording()
        await restoreInputGainIfNeeded()
    }

    func stopAndProcess(
        archiveOwner: SavedAudioArchiveOwner? = nil,
        releasedAt: ContinuousClock.Instant? = nil
    ) async throws -> DictationPipelineResult {
        endPreview()
        overlay.endCaptureClock()
        let releasedAt = releasedAt ?? now()
        do {
            let result = try await stopAndProcessRecording(archiveOwner: archiveOwner, releasedAt: releasedAt)
            await restoreInputGainIfNeeded()
            return result
        } catch {
            await restoreInputGainIfNeeded()
            throw error
        }
    }

    func prepareForRecording() async {
        await recorder.prepareForRecording()
    }

    func invalidatePreparedRecording() async {
        await recorder.invalidatePreparedRecording()
    }

    private func stopAndProcessRecording(
        archiveOwner: SavedAudioArchiveOwner?, releasedAt: ContinuousClock.Instant
    ) async throws -> DictationPipelineResult {
        let stream = activeStream
        activeStream = nil
        defer { stream?.cancel() }
        let stopped = try await measure { try await recorder.stopRecording() }
        guard let recording = stopped.value, recording.duration >= minimumRecordingDuration else {
            try Task.checkCancellation()
            overlay.hide(after: 0.1)
            return DictationPipelineResult(rawText: "", finalText: "")
        }

        archiveSavedDictationAudio(
            sourceURL: recording.url,
            capturedAt: recording.startedAt,
            owner: archiveOwner
        )

        try Task.checkCancellation()
        await overlay.update(.transcribing(stage: .loadingModel, progress: nil))
        let prepared = try await measure { try await transcriber.prepareDictation(audioURL: recording.url) }
        try Task.checkCancellation()

        return try await AsyncOperationTimeout.run(
            timeout: processingTimeout,
            timeoutError: {
                AppLogger.error("Dictation processing timed out after model readiness")
                return TranscriptionError.transcriptionTimedOut
            },
            operation: {
                try await self.processReadyDictation(
                    prepared.value, stream: stream,
                    recording: recording,
                    timings: VoicePipelineTimings(
                        recording: recording.duration,
                        recordingFinalization: stopped.elapsed,
                        modelReadiness: prepared.elapsed
                    ),
                    releasedAt: releasedAt
                )
            }
        )
    }

    private func processReadyDictation(
        _ preparedTranscription: PreparedTranscription,
        stream: DictationStream?,
        recording: RecordingResult,
        timings initialTimings: VoicePipelineTimings,
        releasedAt: ContinuousClock.Instant
    ) async throws -> DictationPipelineResult {
        var timings = initialTimings
        await overlay.update(.transcribing(stage: .preparingAudio, progress: nil))
        let transcriptionAudioURL: URL
        do {
            let measured = try await measure {
                try await audioPreprocessor.preprocess(audioURL: recording.url, processedSamples: recording.processedSamples)
            }
            transcriptionAudioURL = measured.value
            timings.preprocessing = measured.elapsed
        } catch AudioPreprocessingError.noSpeechDetected {
            try Task.checkCancellation()
            overlay.update(.noSpeech(microphone: recording.inputDeviceName))
            overlay.hide(after: 3)
            return DictationPipelineResult(rawText: "", finalText: "", recording: nil)
        } catch {
            throw error
        }

        try Task.checkCancellation()
        let capabilities = preparedTranscription.capabilities
        let language = capabilities.effectiveLanguage(TranscriptionLanguageResolver.resolve(preparedTranscription.dictationLanguage ?? languageProvider()))
        let glossary = capabilities.decoderPrompt ? try glossaryPrompt(language: language) : ""
        let termNormalizer = dictionaryStore.makeNormalizer()
        return try await processPreparedTranscription(
            preparedTranscription, stream: stream,
            recording: recording,
            transcriptionAudioURL: transcriptionAudioURL,
            language: language,
            glossary: glossary,
            termNormalizer: termNormalizer,
            timings: timings,
            releasedAt: releasedAt
        )
    }

    private func processPreparedTranscription(
        _ preparedTranscription: PreparedTranscription,
        stream: DictationStream?,
        recording: RecordingResult,
        transcriptionAudioURL: URL,
        language: String,
        glossary: String,
        termNormalizer: TermNormalizer,
        timings initialTimings: VoicePipelineTimings,
        releasedAt: ContinuousClock.Instant
    ) async throws -> DictationPipelineResult {
        var timings = initialTimings
        await overlay.update(.transcribing(stage: .transcribing, progress: nil))
        let transcriptionResult: TranscriptionClientResult
        do {
            let measured = try await measure {
                try Task.checkCancellation()
                if let stream {
                    if let result = try await stream.finish(
                        for: preparedTranscription.selectedModel, expectedSamples: recording.writtenFrameCount, language: language
                    ) {
                        AppLogger.info("Native streaming dictation completed")
                        return (result, true)
                    }
                    AppLogger.info("Native streaming dictation using batch fallback")
                    try Task.checkCancellation()
                }
                let batch = try await preparedTranscription.transcribe(
                    TranscriptionRequest(
                        audioURL: transcriptionAudioURL,
                        glossaryPrompt: glossary,
                        language: language
                    )
                )
                return (batch, false)
            }
            transcriptionResult = measured.value.0
            timings.usedStreaming = measured.value.1
            timings.transcription = measured.elapsed
        } catch TranscriptionError.emptyResult {
            try Task.checkCancellation()
            overlay.hide(after: 0.1)
            return DictationPipelineResult(rawText: "", finalText: "", recording: nil)
        }
        let rawText = TranscriptionPostFilter.sanitize(transcriptionResult.text).trimmed
        try Task.checkCancellation()

        guard !rawText.isEmpty else {
            overlay.hide(after: 0.1)
            return DictationPipelineResult(rawText: "", finalText: "", recording: nil)
        }

        await overlay.update(.transcribing(stage: .normalizing, progress: nil))
        let normalized = try await measure { () async throws -> DeveloperModeProcessingResult in
            guard developerModesEnabledProvider() else {
                return try plainProcessingResult(rawText, termNormalizer: termNormalizer)
            }

            let configResult = userConfigStore.loadConfig()
            let commandResult = DeveloperModeProcessor.process(
                text: rawText,
                config: configResult.config,
                uiOverride: developerModeOverrideProvider(),
                activeApplication: activeApplicationProvider(),
                configDiagnosticNotes: configResult.diagnosticNotes
            )

            guard commandResult.matchedCommandID == nil else {
                return commandResult
            }

            var diagnosticNotes = commandResult.diagnosticNotes
            if let llmCommandResult = await llmIntentCommandResult(
                rawText: rawText,
                config: configResult.config,
                context: commandResult.activeContext,
                diagnosticNotes: &diagnosticNotes
            ) {
                return llmCommandResult
            }

            let dictionaryText =
                try termNormalizer
                .normalize(rawText)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let aliases = configResult.config.aliases.aliases(for: commandResult.activeContext)
            let finalText = AliasNormalizer.normalize(dictionaryText, aliases: aliases)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return DeveloperModeProcessingResult(
                text: finalText,
                diagnosticNotes: diagnosticNotes,
                activeContext: commandResult.activeContext
            )
        }
        timings.normalization = normalized.elapsed
        try Task.checkCancellation()
        let developerModeResult = normalized.value
        let processedFinalText = TextOutputNormalizer.normalize(developerModeResult.text)
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !processedFinalText.isEmpty else {
            overlay.hide(after: 0.1)
            return DictationPipelineResult(
                rawText: rawText,
                finalText: processedFinalText,
                recording: nil,
                didAttemptInsertion: false,
                modelMetadata: transcriptionResult.modelMetadata,
                diagnosticNotes: developerModeResult.diagnosticNotes,
                insertionAction: developerModeResult.insertionAction
            )
        }

        await overlay.update(.transcribing(stage: .pasting, progress: nil))
        try Task.checkCancellation()
        let insertion = measure {
            inserter.insert(processedFinalText, action: developerModeResult.insertionAction)
        }
        timings.releaseToInsertion = elapsed(since: releasedAt)
        timings.insertion = insertion.elapsed

        overlay.hide(after: 0.1)

        let confidence =
            developerModeResult.matchedCommandID == nil
            ? transcriptionResult.confidence?.remapped(from: transcriptionResult.text, to: rawText)?
                .remapped(from: rawText, to: processedFinalText)
            : nil
        return DictationPipelineResult(
            rawText: rawText,
            finalText: processedFinalText,
            recording: recording,
            didAttemptInsertion: true,
            timings: timings,
            modelMetadata: transcriptionResult.modelMetadata,
            diagnosticNotes: developerModeResult.diagnosticNotes,
            insertionAction: developerModeResult.insertionAction,
            reviewHints: confidence?.reviewHints(in: processedFinalText) ?? []
        )
    }

    private func measure<T>(_ operation: () throws -> T) rethrows -> (value: T, elapsed: TimeInterval) {
        let start = now()
        let value = try operation()
        return (value, elapsed(since: start))
    }

    private func archiveSavedDictationAudio(
        sourceURL: URL,
        capturedAt: Date,
        owner: SavedAudioArchiveOwner? = nil
    ) {
        guard saveDictationAudioEnabledProvider() else { return }
        let request = SavedAudioArchiveRequest(
            sourceURL: sourceURL,
            kind: .dictation,
            capturedAt: capturedAt,
            owner: owner
        )
        savedAudioScheduler.archiveBestEffort(request, storageLimitGB: savedAudioStorageLimitGBProvider())
    }

    private func measure<T>(_ operation: () async throws -> T) async rethrows -> (value: T, elapsed: TimeInterval) {
        let start = now()
        let value = try await operation()
        return (value, elapsed(since: start))
    }

    private func elapsed(since start: ContinuousClock.Instant) -> TimeInterval {
        let duration = start.duration(to: now()).components
        return max(0, Double(duration.seconds) + Double(duration.attoseconds) / 1e18)
    }

    private func llmIntentCommandResult(
        rawText: String,
        config: UserConfig,
        context: ActiveAppContext,
        diagnosticNotes: inout [String]
    ) async -> DeveloperModeProcessingResult? {
        guard llmIntentParserEnabledProvider() else { return nil }
        guard config.developer.intentParser.enabled, context != .plain else { return nil }

        let intents = LLMIntentRegistry.intents(for: context)
        guard
            LLMIntentCandidateDetector.isCandidate(
                transcript: rawText,
                context: context,
                intents: intents
            )
        else {
            return nil
        }

        let parser: any LLMIntentParsing
        switch llmIntentParserFactory(config) {
        case let .success(resolvedParser):
            parser = resolvedParser
        case let .failure(error):
            diagnosticNotes.append("AI command parser could not start: \(error.localizedDescription)")
            return nil
        }

        switch await parser.parse(transcript: rawText, context: context, config: config) {
        case .disabled,
            .rejected:
            return nil
        case let .invalidModelOutput(reason):
            diagnosticNotes.append("AI command parser returned invalid output: \(reason).")
            return nil
        case let .providerFailed(error):
            diagnosticNotes.append("AI command parser failed: \(error.localizedDescription)")
            return nil
        case let .parsed(intent):
            guard
                let rendered = LLMIntentCommandRenderer.render(
                    intent: intent,
                    config: config,
                    context: context,
                    diagnosticNotes: diagnosticNotes
                )
            else {
                diagnosticNotes.append("AI command parser returned unsupported intent: \(intent.id).")
                return nil
            }
            return rendered
        }
    }

    private func plainProcessingResult(_ rawText: String, termNormalizer: TermNormalizer) throws -> DeveloperModeProcessingResult {
        let finalText =
            try termNormalizer
            .normalize(rawText)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return DeveloperModeProcessingResult(text: finalText, activeContext: .plain)
    }

    nonisolated private static let defaultLLMIntentParserFactory: LLMIntentParserFactory = { config in
        switch LLMRouter.makeClient(config: config.llm) {
        case let .success(client):
            return .success(LLMIntentParser(client: client))
        case let .failure(error):
            return .failure(error)
        }
    }

    private func restoreInputGainIfNeeded() async {
        guard let token = activeInputGainRestoreToken else {
            return
        }

        activeInputGainRestoreToken = nil
        await inputGainController.restoreDefaultInputGain(token)
    }

    private func glossaryPrompt(language: String) throws -> String {
        return try dictionaryStore.promptGlossary(
            limit: VoicePenConfig.glossaryLimit,
            language: language
        )
    }
}
