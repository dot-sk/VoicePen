import Foundation

nonisolated enum TranscribeError: LocalizedError, Equatable, Sendable {
    case unsupportedOptions
    case incompatibleModel
    case nativeStatus(Int32)
    case metalUnavailable
    case packageUnavailable
    case invalidAudio
    case resourceExhausted
    case inputTooLong
    case incompleteOutput

    var errorDescription: String? {
        switch self {
        case .unsupportedOptions: "This native recognizer supports only its accepted language, greedy RNN-T decoding and declared timing capabilities."
        case .incompatibleModel: "Native ASR model metadata does not match the packaged runtime."
        case let .nativeStatus(status): "Native ASR failed with native status \(status)."
        case .metalUnavailable: "Native ASR requires its packaged Metal encoder."
        case .packageUnavailable: "The pinned Native ASR runtime package is unavailable."
        case .invalidAudio: "Native ASR requires finite 16 kHz mono audio."
        case .resourceExhausted: "Native ASR could not allocate enough memory for this recording."
        case .inputTooLong: "Native ASR cannot process the complete recording with this runtime."
        case .incompleteOutput: "Native ASR could not produce a complete transcript."
        }
    }
}

nonisolated final class NativeAbortToken: @unchecked Sendable {
    private let lock = NSLock()
    private var canceled = false

    var isCanceled: Bool {
        lock.lock()
        defer { lock.unlock() }
        return canceled
    }

    func cancel() {
        lock.lock()
        canceled = true
        lock.unlock()
    }
}

nonisolated struct TranscribeLoadedContext: @unchecked Sendable {
    var beginStream: (@Sendable (NativeAbortToken) throws -> any NativeDictationSession)?
    var beginMeetingStream: (@Sendable (NativeAbortToken) throws -> any NativeDictationSession)?
    let id = UUID()
    let transcribe: @Sendable ([Float], NativeAbortToken, Bool) throws -> TranscriptionClientResult
}

nonisolated private final class TranscribeContextLease: @unchecked Sendable {
    let context: TranscribeLoadedContext
    private let release: @Sendable (TranscribeLoadedContext) -> Void
    init(context: TranscribeLoadedContext, release: @escaping @Sendable (TranscribeLoadedContext) -> Void) {
        self.context = context
        self.release = release
    }
    deinit { release(context) }
}

actor TranscribeTranscriptionClient: WhisperCppTranscribing {
    // A blocking native call must leave Swift workers available for cancellation and load waiters.
    private static func runNative<Value: Sendable>(_ operation: @escaping @Sendable () throws -> Value) async -> Result<Value, Error> {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .utility).async {
                continuation.resume(returning: Result(catching: operation))
            }
        }
    }

    enum LoadEvent: Sendable { case started, joined, completed, failed, waiterCanceled }
    typealias ContextLoader = @Sendable (String, ModelManifestModel) throws -> TranscribeLoadedContext
    private struct Load {
        let generation: UUID
        var waiters: [UUID: CheckedContinuation<TranscribeLoadedContext, Error>]
    }

    private let paths: AppPaths
    private let contextLoader: ContextLoader
    private let readSamples: @Sendable (URL) throws -> [Float]
    private let gate: NativeExecutionGate
    private let detectConfidentSpeech: @Sendable ([Float]) -> Bool?
    nonisolated let diagnosticsStore: NativeTranscriptionDiagnosticsStore
    private let loadEvent: @Sendable (LoadEvent) -> Void
    private var contexts: [String: TranscribeLoadedContext] = [:]
    private var loads: [String: Load] = [:]
    private var owners: [String: Int] = [:]
    private var inactive = Set<String>()

    init(
        paths: AppPaths, gate: NativeExecutionGate = .shared,
        diagnosticsStore: NativeTranscriptionDiagnosticsStore = NativeTranscriptionDiagnosticsStore(),
        contextLoader: @escaping ContextLoader = { try TranscribeNativeContext.load(path: $0, model: $1) },
        loadEvent: @escaping @Sendable (LoadEvent) -> Void = { _ in },
        detectConfidentSpeech: (@Sendable ([Float]) -> Bool?)? = nil,
        readSamples: @escaping @Sendable (URL) throws -> [Float] = {
            try AVFoundationMeetingAudioFileIO().readMonoSamples(from: $0, targetSampleRate: 16_000)
        }
    ) {
        self.paths = paths
        self.diagnosticsStore = diagnosticsStore
        self.gate = gate
        self.contextLoader = contextLoader
        self.readSamples = readSamples
        self.loadEvent = loadEvent
        let speechDetector = SileroSpeechDetector()
        self.detectConfidentSpeech = detectConfidentSpeech ?? { speechDetector.containsConfidentSpeech($0) }
    }

    func stream(
        model: ModelManifestModel, packets: DictationStream.Packets, preview: DictationPreview?, meeting: Bool = false
    ) async throws -> TranscriptionClientResult {
        let key = identity(model)
        guard model.backendKind == .gigaAM || (!meeting && model.backendKind == .nemotron),
            !inactive.contains(key), let context = contexts[key],
            let begin = meeting ? context.beginMeetingStream : context.beginStream
        else { throw TranscribeError.incompatibleModel }
        owners[key, default: 0] += 1
        defer { releaseOwner(key, context: context) }
        let token = NativeAbortToken()
        let gate = gate
        let result = try await withTaskCancellationHandler {
            let session = try await gate.run { try await Self.runNative { try begin(token) }.get() }
            for await packet in packets {
                try Task.checkCancellation()
                if meeting {
                    guard packet.count <= 5_120, preview == nil else { throw TranscribeError.invalidAudio }
                }
                try await gate.run { try await Self.runNative { try session.feed(packet, preview: preview) }.get() }
            }
            try Task.checkCancellation()
            return try await gate.run { try await Self.runNative { try session.finish() }.get() }
        } onCancel: {
            token.cancel()
        }
        if let diagnostics = result.executionDiagnostics { diagnosticsStore.update(modelID: model.id, diagnostics: diagnostics) }
        return result
    }

    func prepareTranscription(model: ModelManifestModel, decodingProfile: LocalDecodingProfile) async throws -> PreparedTranscription {
        let profile = try TranscribeModelProfile(model: model)
        guard decodingProfile == .standard else { throw TranscribeError.unsupportedOptions }
        let key = identity(model)
        inactive.remove(key)
        let context = try await loadContext(model: model, key: key)
        try Task.checkCancellation()
        owners[key, default: 0] += 1
        let lease = TranscribeContextLease(context: context) { [weak self] releasedContext in
            Task { await self?.releaseOwner(key, context: releasedContext) }
        }
        let gate = gate
        let readSamples = readSamples
        let diagnosticsStore = diagnosticsStore
        let detectConfidentSpeech = detectConfidentSpeech
        // The lease keeps model memory alive until native execution has really returned.
        return PreparedTranscription(capabilities: profile.capabilities) { [weak self] request in
            try profile.validate(request)
            let token = NativeAbortToken()
            return try await withTaskCancellationHandler {
                let ticket = try await gate.acquire()
                do {
                    try Task.checkCancellation()
                    let result = try await Self.runNative {
                        if token.isCanceled { throw CancellationError() }
                        let samples = try readSamples(request.audioURL)
                        guard !samples.isEmpty, samples.count <= Int(Int32.max), samples.allSatisfy(\.isFinite) else { throw TranscribeError.invalidAudio }
                        let first = try lease.context.transcribe(samples, token, request.options.contains(.timestamps))
                        if token.isCanceled { throw CancellationError() }
                        guard profile == .nemotron, NemotronRecoveryPolicy.allowsRecovery(text: first.text, sampleCount: samples.count) else { return first }
                        let hasSpeech = detectConfidentSpeech(samples)
                        if token.isCanceled { throw CancellationError() }
                        guard hasSpeech == true else { return first }
                        let recovery = try lease.context.transcribe(NemotronRecoveryPolicy.inputWithContext(samples), token, false)
                        if token.isCanceled { throw CancellationError() }
                        return NemotronRecoveryPolicy.result(first: first, recovery: recovery, originalSampleCount: samples.count)
                    }.get()
                    await gate.release(ticket)
                    try Task.checkCancellation()
                    if let diagnostics = result.executionDiagnostics { diagnosticsStore.update(modelID: model.id, diagnostics: diagnostics) }
                    return result
                } catch {
                    await gate.release(ticket)
                    if let nativeError = error as? TranscribeError {
                        switch nativeError {
                        case .metalUnavailable, .resourceExhausted, .nativeStatus:
                            await self?.discardContext(key, contextID: lease.context.id)
                        default: break
                        }
                    }
                    throw error
                }
            } onCancel: {
                token.cancel()
            }
        }
    }

    func transcribe(_ request: TranscriptionRequest, model: ModelManifestModel, decodingProfile: LocalDecodingProfile) async throws -> TranscriptionClientResult {
        try TranscribeModelProfile(model: model).validate(request)
        let prepared = try await prepareTranscription(model: model, decodingProfile: decodingProfile)
        return try await prepared.transcribe(request)
    }

    func warmUp(model: ModelManifestModel, language: String, decodingProfile: LocalDecodingProfile) async throws {
        let profile = try TranscribeModelProfile(model: model)
        guard language == profile.language || (model.backendKind == .nemotron && language == "auto"), decodingProfile == .standard else { throw TranscribeError.unsupportedOptions }
        _ = try await prepareTranscription(model: model, decodingProfile: decodingProfile)
    }

    func releaseResources(except modelID: String?) async {
        for key in Set(contexts.keys).union(loads.keys) where !key.hasPrefix("\(modelID ?? "")|") || modelID == nil {
            inactive.insert(key)
            contexts[key] = nil
        }
    }

    func releaseResourcesForDeletion(modelID: String) async -> Bool {
        let keys = Set(contexts.keys).union(loads.keys).union(owners.keys).filter { $0.hasPrefix("\(modelID)|") }
        guard keys.allSatisfy({ loads[$0] == nil && owners[$0, default: 0] == 0 }) else { return false }
        keys.forEach {
            contexts[$0] = nil
            inactive.insert($0)
        }
        return true
    }

    private func identity(_ model: ModelManifestModel) -> String {
        "\(model.id)|\(model.version)|\(model.sha256 ?? "")|\(model.runtimePackageID ?? "")"
    }

    private func loadContext(model: ModelManifestModel, key: String) async throws -> TranscribeLoadedContext {
        try Task.checkCancellation()
        if let context = contexts[key] { return context }
        if loads[key] == nil {
            guard let modelURL = paths.existingModelFile(for: model.id, fileName: model.localArtifactFileName) else {
                throw TranscriptionError.modelMissing(expectedPaths: model.expectedArtifactURLs(paths: paths).map(\.path))
            }
            guard model.isInstalled(paths: paths) else { throw TranscribeError.incompatibleModel }
            let generation = UUID()
            loads[key] = Load(generation: generation, waiters: [:])
            loadEvent(.started)
            let loader = contextLoader
            let gate = gate
            AppLogger.info("Native ASR load started: model=\(model.id), package=\(model.runtimePackageID ?? "unknown")")
            Task { [self] in
                let result: Result<TranscribeLoadedContext, Error>
                do {
                    let ticket = try await gate.acquire()
                    let nativeResult = await Self.runNative { try loader(modelURL.path, model) }
                    await gate.release(ticket)
                    result = nativeResult
                } catch { result = .failure(error) }
                finishLoad(key, generation: generation, result: result)
            }
        } else {
            AppLogger.info("Native ASR load joined: model=\(model.id)")
            loadEvent(.joined)
        }
        let waiter = UUID()
        return try await withTaskCancellationHandler {
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation { loads[key]?.waiters[waiter] = $0 }
        } onCancel: {
            Task { await self.cancelWaiter(key, waiter: waiter) }
        }
    }

    private func finishLoad(_ key: String, generation: UUID, result: Result<TranscribeLoadedContext, Error>) {
        guard let load = loads[key], load.generation == generation else { return }
        loads[key] = nil
        if case let .success(context) = result, !inactive.contains(key) { contexts[key] = context }
        load.waiters.values.forEach { $0.resume(with: result) }
        switch result {
        case .success: loadEvent(.completed)
        case .failure: loadEvent(.failed)
        }
        AppLogger.info("Native ASR load finished: identity=\(key), succeeded=\((try? result.get()) != nil)")
    }

    private func cancelWaiter(_ key: String, waiter: UUID) {
        loads[key]?.waiters.removeValue(forKey: waiter)?.resume(throwing: CancellationError())
        loadEvent(.waiterCanceled)
    }

    private func releaseOwner(_ key: String, context: TranscribeLoadedContext) {
        owners[key, default: 0] -= 1
        if owners[key] == 0 { owners[key] = nil }
        if inactive.contains(key) { contexts[key] = nil }
        withExtendedLifetime(context) {}
    }

    private func discardContext(_ key: String, contextID: UUID) {
        guard contexts[key]?.id == contextID else { return }
        contexts[key] = nil
    }
}
