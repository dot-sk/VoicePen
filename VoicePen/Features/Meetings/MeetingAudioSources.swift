@preconcurrency import AVFoundation
@preconcurrency import CoreAudio
import Foundation

protocol MeetingAudioSourceClient: AnyObject {
    var source: MeetingSourceKind { get }
    var status: MeetingSourceHealth { get }
    var level: Double? { get }
    var reading: (level: Double?, time: TimeInterval?) { get }

    var transcriptionChunks: [MeetingAudioChunk] { get }
    func waitUntilReady() async throws
    func start(at offset: TimeInterval) async throws
    func stop(at offset: TimeInterval) async throws -> [MeetingAudioChunk]
    func cancel() async throws
}

extension MeetingAudioSourceClient {
    var reading: (level: Double?, time: TimeInterval?) { (level, nil) }
    var transcriptionChunks: [MeetingAudioChunk] { [] }
    func waitUntilReady() async throws {}
}

final class CompositeMeetingRecordingClient: MeetingRecordingClient {
    private let microphoneSource: MeetingAudioSourceClient
    private let systemAudioSource: MeetingAudioSourceClient

    private var startedAt: Date?
    private var partial = false
    private var errorMessages: [String] = []

    init(
        microphoneSource: MeetingAudioSourceClient,
        systemAudioSource: MeetingAudioSourceClient
    ) {
        self.microphoneSource = microphoneSource
        self.systemAudioSource = systemAudioSource
    }

    var sourceStatus: MeetingSourceStatus {
        let microphone = microphoneSource.reading
        let system = systemAudioSource.reading
        return MeetingSourceStatus(
            microphone: microphoneSource.status,
            systemAudio: systemAudioSource.status,
            microphoneLevel: microphone.level,
            systemAudioLevel: system.level,
            microphoneSampleTime: microphone.time,
            systemAudioSampleTime: system.time
        )
    }

    func start() async throws {
        guard startedAt == nil else { throw MeetingRecordingError.alreadyRecording }

        let origin = Date()
        startedAt = origin
        partial = false
        errorMessages = []

        let microphoneStart = Task {
            try await microphoneSource.start(at: max(0, Date().timeIntervalSince(origin)))
        }
        do {
            try await withTaskCancellationHandler {
                try await systemAudioSource.start(at: max(0, Date().timeIntervalSince(origin)))
                try await microphoneStart.value
                try Task.checkCancellation()
                try await microphoneSource.waitUntilReady()
                try Task.checkCancellation()
            } onCancel: {
                microphoneStart.cancel()
                Task { @MainActor [weak self] in
                    await self?.cancelSourcesAfterStartFailure()
                }
            }
        } catch {
            microphoneStart.cancel()
            _ = await microphoneStart.result
            await cancelSourcesAfterStartFailure()
            throw error
        }
    }

    func stop() async throws -> MeetingRecordingResult {
        guard let startedAt else { throw MeetingRecordingError.notRecording }
        let endedAt = Date()
        let duration = max(0, endedAt.timeIntervalSince(startedAt))

        let microphoneChunks = await stopSource(microphoneSource, at: duration)
        let systemAudioChunks = await stopSource(systemAudioSource, at: duration)
        let chunks = microphoneChunks + systemAudioChunks
        let sourceFlags = MeetingSourceFlags(
            microphoneCaptured: !microphoneChunks.isEmpty,
            systemAudioCaptured: !systemAudioChunks.isEmpty,
            partial: partial || microphoneSource.status == .failed || systemAudioSource.status == .failed
        )
        let errorMessage = errorMessages.isEmpty ? nil : errorMessages.joined(separator: " ")
        cleanupState()

        guard !chunks.isEmpty else {
            throw MeetingRecordingError.noCapturedAudio
        }

        return MeetingRecordingResult(
            startedAt: startedAt,
            endedAt: endedAt,
            chunks: chunks,
            sourceFlags: sourceFlags,
            errorMessage: errorMessage,
            duration: duration,
            transcriptionChunks: (microphoneSource.transcriptionChunks.isEmpty ? microphoneChunks : microphoneSource.transcriptionChunks) + systemAudioChunks
        )
    }

    func cancel() async throws {
        var firstError: Error?
        do {
            try await microphoneSource.cancel()
        } catch {
            firstError = error
        }
        do {
            try await systemAudioSource.cancel()
        } catch {
            firstError = firstError ?? error
        }
        cleanupState()
        if let firstError {
            throw firstError
        }
    }

    private func cancelSourcesAfterStartFailure() async {
        try? await microphoneSource.cancel()
        try? await systemAudioSource.cancel()
        cleanupState()
    }

    private func stopSource(_ source: MeetingAudioSourceClient, at offset: TimeInterval) async -> [MeetingAudioChunk] {
        do {
            return try await source.stop(at: offset)
        } catch {
            partial = true
            errorMessages.append(error.localizedDescription)
            return []
        }
    }

    private func cleanupState() {
        startedAt = nil
    }
}

nonisolated final class CoreAudioMicrophoneMeetingAudioSource: MeetingAudioSourceClient, @unchecked Sendable {
    let source = MeetingSourceKind.microphone
    private let tempDirectory: URL
    private let fileManager: FileManager
    private let audioFileIO: MeetingAudioFileIO
    private let streamProvider: @MainActor () -> MeetingCaptureStream?
    private let microphoneCapture: CoreAudioMicrophoneCapturing
    private let now: @Sendable () -> TimeInterval
    private let denoiserProvider: @MainActor () -> (any MicrophoneDenoising)?
    private let lock = NSLock()
    private let worker = DispatchQueue(label: "voicepen.meeting-microphone", qos: .userInitiated)
    private let meter = LiveRecordingMeter()
    private var session: MicrophoneSourceSession?
    private var rawSink: MeetingAudioBufferFileSink?
    private var processedSink: MeetingAudioBufferFileSink?
    private var sourceStatus = MeetingSourceHealth.unavailable
    private var captureOrigin: TimeInterval = 0
    private var segmentOffset: TimeInterval = 0
    private var finalizedTranscriptionChunks: [MeetingAudioChunk] = []

    init(
        tempDirectory: URL,
        fileManager: FileManager = .default,
        audioFileIO: MeetingAudioFileIO = AVFoundationMeetingAudioFileIO(),
        microphoneCapture: CoreAudioMicrophoneCapturing = CoreAudioMicrophoneCapture(),
        streamProvider: @escaping @MainActor () -> MeetingCaptureStream? = { nil },
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        denoiserProvider: @escaping @MainActor () -> (any MicrophoneDenoising)? = { nil }
    ) {
        self.tempDirectory = tempDirectory
        self.fileManager = fileManager
        self.audioFileIO = audioFileIO
        self.streamProvider = streamProvider
        self.microphoneCapture = microphoneCapture
        self.now = now
        self.denoiserProvider = denoiserProvider
    }

    var status: MeetingSourceHealth {
        lock.lock()
        defer { lock.unlock() }
        return sourceStatus
    }

    var level: Double? { meter.currentLevel() }
    var reading: (level: Double?, time: TimeInterval?) { meter.reading }

    var transcriptionChunks: [MeetingAudioChunk] {
        lock.lock()
        defer { lock.unlock() }
        return finalizedTranscriptionChunks
    }

    func start(at offset: TimeInterval) async throws {
        let denoiser = denoiserProvider()
        let stream = streamProvider()
        try Task.checkCancellation()
        try await performOnWorker { try self.startCapture(at: offset, denoiser: denoiser, stream: stream) }
        if Task.isCancelled {
            try? await cancel()
            throw CancellationError()
        }
    }

    private func startCapture(at offset: TimeInterval, denoiser: (any MicrophoneDenoising)?, stream: MeetingCaptureStream?) throws {
        lock.lock()
        let alreadyRecording = session != nil
        lock.unlock()
        guard !alreadyRecording else { throw MeetingRecordingError.alreadyRecording }
        meter.reset()
        let origin = now()
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        do {
            try microphoneCapture.prepare()
            let format = try audioFileIO.processingFormat()
            let raw = try MeetingAudioBufferFileSink(
                source: source,
                outputURL: tempDirectory.appendingPathComponent("voicepen-meeting-mic-\(UUID().uuidString).wav"),
                format: format, audioFileIO: audioFileIO, meterEnabled: false)
            let processed = denoiser == nil ? nil : try? makeProcessedSink(format: format)
            lock.lock()
            rawSink = raw
            processedSink = processed
            lock.unlock()
            let newSession = try MicrophoneSourceSession(
                inputFormat: microphoneCapture.inputFormat,
                denoiser: processed == nil ? nil : denoiser,
                meter: meter,
                onProcessed: processed.map { sink in { @Sendable buffer in try sink.append(buffer) } },
                dictationStream: stream,
                onFirstSample: stream.map { target in
                    { @Sendable time in
                        target.begin(.microphone, at: offset + max(0, time - origin), url: processed?.outputURL ?? raw.outputURL)
                    }
                },
                onRaw: { buffer in try raw.append(buffer) },
                onFailure: { [weak self] in self?.markFailed() }, now: now
            )
            lock.lock()
            session = newSession
            captureOrigin = origin
            segmentOffset = offset
            finalizedTranscriptionChunks = []
            sourceStatus = .unavailable
            lock.unlock()
            try microphoneCapture.start(onBuffer: { buffer in newSession.append(buffer) })
        } catch {
            microphoneCapture.teardown()
            cancelSession()
            markFailed()
            throw error
        }
    }

    private func makeProcessedSink(format: AVAudioFormat) throws -> MeetingAudioBufferFileSink {
        let outputURL = tempDirectory.appendingPathComponent("voicepen-meeting-processed-mic-\(UUID().uuidString).wav")
        do {
            let writer = try ExtendedAudioFileWriter(
                outputURL: outputURL, clientFormat: format,
                fileFormat: audioFileIO.storageFormat(), writeMode: .synchronous)
            return MeetingAudioBufferFileSink(
                source: source, outputURL: outputURL, format: format,
                audioFileIO: audioFileIO, writer: writer, meterEnabled: false)
        } catch {
            try? fileManager.removeItem(at: outputURL)
            throw error
        }
    }

    func waitUntilReady() async throws {
        let active = currentSession()
        guard let active else { throw MeetingRecordingError.noCapturedAudio }
        do {
            try await active.waitUntilReady()
            confirmReady(active)
        } catch {
            try? await cancel()
            markFailed()
            throw error
        }
    }

    func stop(at offset: TimeInterval) async throws -> [MeetingAudioChunk] {
        try await performOnWorker {
            self.microphoneCapture.stop()
            return try self.finishCapture(at: offset)
        }
    }

    private func finishCapture(at endOffset: TimeInterval) throws -> [MeetingAudioChunk] {
        defer { meter.reset() }
        lock.lock()
        let active = session
        let raw = rawSink
        let processed = processedSink
        let origin = captureOrigin
        let offset = segmentOffset
        let failed = sourceStatus == .failed
        session = nil
        rawSink = nil
        processedSink = nil
        lock.unlock()
        guard let active, let raw else { return [] }
        do {
            let suppressed = try active.finish()
            let start = offset + max(0, (active.firstSampleTime ?? origin) - origin)
            let end = max(start, endOffset)
            guard let rawChunk = try raw.finish(startOffset: start, endOffset: end) else {
                processed?.cancel()
                return []
            }
            var finalChunk = rawChunk
            if suppressed != nil, let processed {
                do {
                    if let chunk = try processed.finish(startOffset: start, endOffset: end) { finalChunk = chunk }
                } catch {
                    processed.cancel()
                    AppLogger.info("Meeting microphone processed audio unavailable: \(error.localizedDescription)")
                }
            } else {
                processed?.cancel()
            }
            lock.lock()
            finalizedTranscriptionChunks = [finalChunk]
            sourceStatus = failed ? .failed : .unavailable
            lock.unlock()
            return [rawChunk]
        } catch {
            raw.cancel()
            processed?.cancel()
            markFailed()
            throw error
        }
    }

    func cancel() async throws {
        try await performOnWorker {
            self.microphoneCapture.teardown()
            self.cancelSession()
        }
    }

    private func performOnWorker<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            worker.async {
                do { continuation.resume(returning: try operation()) } catch { continuation.resume(throwing: error) }
            }
        }
    }

    private func confirmReady(_ active: MicrophoneSourceSession) {
        lock.lock()
        if session === active, sourceStatus != .failed { sourceStatus = .capturing }
        lock.unlock()
    }

    private func currentSession() -> MicrophoneSourceSession? {
        lock.lock()
        defer { lock.unlock() }
        return session
    }

    private func markFailed() {
        lock.lock()
        sourceStatus = .failed
        lock.unlock()
    }

    private func cancelSession() {
        lock.lock()
        let active = session
        let raw = rawSink
        let processed = processedSink
        session = nil
        rawSink = nil
        processedSink = nil
        finalizedTranscriptionChunks = []
        sourceStatus = .unavailable
        lock.unlock()
        active?.cancel()
        raw?.cancel()
        processed?.cancel()
        meter.reset()
    }
}

final class CoreAudioSystemOutputSource: MeetingAudioSourceClient {
    let source = MeetingSourceKind.systemAudio

    private let tempDirectory: URL
    private let fileManager: FileManager
    private let settingsProvider: () -> MeetingSystemAudioSourceSettings
    private let streamProvider: () -> MeetingCaptureStream?
    private let processResolver: MeetingSystemAudioProcessResolving
    private let audioFileIO: MeetingAudioFileIO
    private let queue = DispatchQueue(label: "voicepen.meeting.system-audio")
    private let queueKey = DispatchSpecificKey<Void>()
    private var tap: AudioHardwareTap?
    private var aggregateDevice: AudioHardwareAggregateDevice?
    private var ioProcID: AudioDeviceIOProcID?
    private var currentSink: MeetingAudioBufferFileSink?
    private var inputHandler: CoreAudioTapInputHandler?
    private var currentSegmentStartOffset: TimeInterval = 0
    private var chunks: [MeetingAudioChunk] = []
    private var sourceStatus = MeetingSourceHealth.unavailable

    init(
        tempDirectory: URL,
        fileManager: FileManager = .default,
        settingsProvider: @escaping () -> MeetingSystemAudioSourceSettings = { .all },
        processResolver: MeetingSystemAudioProcessResolving = LiveMeetingSystemAudioProcessResolver(),
        streamProvider: @escaping () -> MeetingCaptureStream? = { nil },
        audioFileIO: MeetingAudioFileIO = AVFoundationMeetingAudioFileIO()
    ) {
        self.tempDirectory = tempDirectory
        self.fileManager = fileManager
        self.settingsProvider = settingsProvider
        self.streamProvider = streamProvider
        self.processResolver = processResolver
        self.audioFileIO = audioFileIO
        queue.setSpecific(key: queueKey, value: ())
    }

    var status: MeetingSourceHealth {
        if inputHandler?.hasFailed == true {
            return .failed
        }
        return sourceStatus
    }

    var reading: (level: Double?, time: TimeInterval?) { currentSink?.reading ?? (nil, nil) }

    var level: Double? {
        currentSink?.level
    }

    func start(at offset: TimeInterval) async throws {
        guard aggregateDevice == nil else { throw MeetingRecordingError.alreadyRecording }
        chunks = []
        try startSegment(at: offset)
    }

    func stop(at offset: TimeInterval) async throws -> [MeetingAudioChunk] {
        if aggregateDevice != nil {
            try finishSegment(at: offset, healthAfterStop: .unavailable)
        }
        let finishedChunks = chunks
        chunks = []
        return finishedChunks
    }

    func cancel() async throws {
        stopCoreAudioObjects()
        drainCallbackQueue()
        currentSink?.cancel()
        currentSink = nil
        inputHandler = nil
        chunks = []
        sourceStatus = .unavailable
    }

    private func startSegment(at offset: TimeInterval) throws {
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        let description = try makeTapDescription()

        guard let tap = try AudioHardwareSystem.shared.makeProcessTap(description: description) else {
            throw MeetingRecordingError.systemAudioPermissionDenied
        }

        guard var streamDescription = try? tap.format,
            let format = AVAudioFormat(streamDescription: &streamDescription)
        else {
            try? AudioHardwareSystem.shared.destroyProcessTap(tap)
            throw MeetingRecordingError.captureFailed("System audio tap format is unavailable.")
        }

        let aggregateDescription: [String: Any] = [
            "name": "VoicePen Meeting System Audio",
            "uid": "com.voicepen.meeting.system-audio.\(UUID().uuidString)",
            "private": true,
            "tapautostart": false,
            "taps": [["uid": try tap.uid]]
        ]
        guard let aggregateDevice = try AudioHardwareSystem.shared.makeAggregateDevice(description: aggregateDescription) else {
            try? AudioHardwareSystem.shared.destroyProcessTap(tap)
            throw MeetingRecordingError.captureFailed("System audio aggregate device could not be created.")
        }

        let outputURL = tempDirectory.appendingPathComponent("voicepen-meeting-system-\(UUID().uuidString).caf")
        let sink = try MeetingAudioBufferFileSink(
            source: source,
            outputURL: outputURL,
            format: format,
            audioFileIO: audioFileIO
        )
        let stream = streamProvider()
        stream?.begin(.systemAudio, at: offset, url: outputURL)
        let inputHandler = CoreAudioTapInputHandler(sink: sink, format: format, stream: stream)
        var ioProcID: AudioDeviceIOProcID?
        let createStatus = AudioDeviceCreateIOProcIDWithBlock(&ioProcID, aggregateDevice.id, queue) { _, inputData, _, _, _ in
            inputHandler.append(inputData)
        }
        guard createStatus == noErr, let ioProcID else {
            sink.cancel()
            try? AudioHardwareSystem.shared.destroyAggregateDevice(aggregateDevice)
            try? AudioHardwareSystem.shared.destroyProcessTap(tap)
            throw MeetingRecordingError.captureFailed("System audio IO callback could not be created.")
        }

        let startStatus = AudioDeviceStart(aggregateDevice.id, ioProcID)
        guard startStatus == noErr else {
            sink.cancel()
            AudioDeviceDestroyIOProcID(aggregateDevice.id, ioProcID)
            try? AudioHardwareSystem.shared.destroyAggregateDevice(aggregateDevice)
            try? AudioHardwareSystem.shared.destroyProcessTap(tap)
            throw MeetingRecordingError.systemAudioPermissionDenied
        }

        self.tap = tap
        self.aggregateDevice = aggregateDevice
        self.ioProcID = ioProcID
        currentSink = sink
        self.inputHandler = inputHandler
        currentSegmentStartOffset = offset
        sourceStatus = .capturing
    }

    private func makeTapDescription() throws -> CATapDescription {
        let plan = MeetingSystemAudioTapPlan.build(settings: settingsProvider())
        let processObjectIDs = meetingSystemAudioProcessObjectIDs(for: plan, resolver: processResolver)
        let description: CATapDescription
        switch plan.mode {
        case .all:
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: [])
        case .selectedAppsOnly:
            description = CATapDescription(stereoMixdownOfProcesses: processObjectIDs)
        case .allExceptSelectedApps:
            description = CATapDescription(stereoGlobalTapButExcludeProcesses: processObjectIDs)
        }

        description.name = "VoicePen Meeting System Audio"
        description.uuid = UUID()
        description.isPrivate = true
        return description
    }

    private func finishSegment(at offset: TimeInterval, healthAfterStop: MeetingSourceHealth) throws {
        guard let currentSink else { return }
        stopCoreAudioObjects()
        drainCallbackQueue()
        if inputHandler?.hasFailed == true {
            sourceStatus = .failed
            currentSink.cancel()
            self.currentSink = nil
            inputHandler = nil
            throw MeetingRecordingError.captureFailed("System audio could not be written.")
        }
        if let chunk = try currentSink.finish(startOffset: currentSegmentStartOffset, endOffset: offset) {
            chunks.append(chunk)
        }
        self.currentSink = nil
        inputHandler = nil
        sourceStatus = healthAfterStop
    }

    private func stopCoreAudioObjects() {
        if let aggregateDevice, let ioProcID {
            AudioDeviceStop(aggregateDevice.id, ioProcID)
            AudioDeviceDestroyIOProcID(aggregateDevice.id, ioProcID)
        }
        if let aggregateDevice {
            try? AudioHardwareSystem.shared.destroyAggregateDevice(aggregateDevice)
        }
        if let tap {
            try? AudioHardwareSystem.shared.destroyProcessTap(tap)
        }
        self.ioProcID = nil
        self.aggregateDevice = nil
        self.tap = nil
    }

    private func drainCallbackQueue() {
        guard DispatchQueue.getSpecific(key: queueKey) == nil else { return }
        queue.sync {}
    }
}

nonisolated protocol MeetingSystemAudioProcessResolving: Sendable {
    func processObjectIDs(matchingBundleIdentifiers bundleIdentifiers: [String]) -> [AudioObjectID]
}

nonisolated struct LiveMeetingSystemAudioProcessResolver: MeetingSystemAudioProcessResolving {
    func processObjectIDs(matchingBundleIdentifiers bundleIdentifiers: [String]) -> [AudioObjectID] {
        let selectedBundleIdentifiers = normalizedBundleIdentifiers(bundleIdentifiers)
        guard !selectedBundleIdentifiers.isEmpty else { return [] }

        return processObjectIDs().filter { processObjectID in
            guard let bundleIdentifier = bundleIdentifier(forProcessObjectID: processObjectID) else {
                return false
            }
            return selectedBundleIdentifiers.contains { selectedBundleIdentifier in
                MeetingSystemAudioProcessBundleMatcher.matches(
                    bundleIdentifier,
                    selectedBundleIdentifier: selectedBundleIdentifier
                )
            }
        }
    }

    private func processObjectIDs() -> [AudioObjectID] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyProcessObjectList,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var propertySize: UInt32 = 0
        guard
            AudioObjectGetPropertyDataSize(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &propertySize
            ) == noErr,
            propertySize >= UInt32(MemoryLayout<AudioObjectID>.size)
        else {
            return []
        }

        let count = Int(propertySize) / MemoryLayout<AudioObjectID>.size
        var processObjectIDs = [AudioObjectID](repeating: kAudioObjectUnknown, count: count)
        let status = processObjectIDs.withUnsafeMutableBufferPointer { buffer -> OSStatus in
            guard let baseAddress = buffer.baseAddress else { return noErr }
            return AudioObjectGetPropertyData(
                AudioObjectID(kAudioObjectSystemObject),
                &address,
                0,
                nil,
                &propertySize,
                baseAddress
            )
        }

        guard status == noErr else { return [] }
        return processObjectIDs.filter { $0 != kAudioObjectUnknown }
    }

    private func bundleIdentifier(forProcessObjectID processObjectID: AudioObjectID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioProcessPropertyBundleID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectHasProperty(processObjectID, &address) else { return nil }

        var bundleIdentifierReference: Unmanaged<CFString>?
        var propertySize = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let status = AudioObjectGetPropertyData(
            processObjectID,
            &address,
            0,
            nil,
            &propertySize,
            &bundleIdentifierReference
        )
        guard status == noErr, let bundleIdentifierReference else { return nil }

        let bundleIdentifier = bundleIdentifierReference.takeRetainedValue() as String
        let trimmedBundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmedBundleIdentifier.isEmpty ? nil : trimmedBundleIdentifier
    }

    private func normalizedBundleIdentifiers(_ bundleIdentifiers: [String]) -> [String] {
        var seen = Set<String>()
        var normalized: [String] = []
        for bundleIdentifier in bundleIdentifiers {
            let trimmed = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, seen.insert(trimmed).inserted else { continue }
            normalized.append(trimmed)
        }
        return normalized
    }
}

nonisolated enum MeetingSystemAudioProcessBundleMatcher {
    static func matches(_ bundleIdentifier: String, selectedBundleIdentifier: String) -> Bool {
        let bundleIdentifier = bundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        let selectedBundleIdentifier = selectedBundleIdentifier.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bundleIdentifier.isEmpty, !selectedBundleIdentifier.isEmpty else { return false }
        return bundleIdentifier == selectedBundleIdentifier
            || bundleIdentifier.hasPrefix("\(selectedBundleIdentifier).")
    }
}

nonisolated func meetingSystemAudioProcessObjectIDs(
    for plan: MeetingSystemAudioTapPlan,
    resolver: MeetingSystemAudioProcessResolving
) -> [AudioObjectID] {
    guard plan.usesBundleIdentifierFilter else { return [] }

    var seen = Set<AudioObjectID>()
    var processObjectIDs: [AudioObjectID] = []
    for processObjectID in resolver.processObjectIDs(matchingBundleIdentifiers: plan.bundleIdentifiers) {
        guard processObjectID != kAudioObjectUnknown, seen.insert(processObjectID).inserted else { continue }
        processObjectIDs.append(processObjectID)
    }
    return processObjectIDs
}

nonisolated private final class CoreAudioTapInputHandler: @unchecked Sendable {
    private let sink: MeetingAudioBufferFileSink
    private let format: AVAudioFormat
    private let lock = NSLock()
    private var failed = false

    private let stream: MeetingCaptureStream?

    init(sink: MeetingAudioBufferFileSink, format: AVAudioFormat, stream: MeetingCaptureStream?) {
        self.stream = stream
        self.sink = sink
        self.format = format
    }

    var hasFailed: Bool {
        lock.lock()
        defer { lock.unlock() }
        return failed
    }

    func append(_ inputData: UnsafePointer<AudioBufferList>?) {
        guard let inputData,
            let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                bufferListNoCopy: inputData,
                deallocator: nil
            ),
            buffer.frameLength > 0
        else {
            return
        }

        do {
            try sink.append(buffer)
            stream?.appendSystem(buffer)
        } catch {
            lock.lock()
            failed = true
            lock.unlock()
        }
    }
}
