@preconcurrency import AVFoundation
import Foundation

nonisolated final class LiveAudioRecordingClient: NSObject, AudioRecordingClient, @unchecked Sendable {
    private let tempDirectory: URL
    private let fileManager: FileManager
    private let microphoneCapture: CoreAudioMicrophoneCapturing
    private let workerQueue = DispatchQueue(label: "voicepen.live-audio-recording", qos: .userInitiated)
    private let recordingMeter = LiveRecordingMeter()
    private let now: @Sendable () -> TimeInterval
    private var onCaptureFailure: @Sendable () -> Void
    private var session: LiveAudioRecordingSession?
    private var denoiser: (any MicrophoneDenoising)?
    private var shouldInvalidatePreparedCaptureAfterRecording = false

    init(
        tempDirectory: URL,
        fileManager: FileManager = .default,
        microphoneCapture: CoreAudioMicrophoneCapturing = CoreAudioMicrophoneCapture(),
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        onCaptureFailure: @escaping @Sendable () -> Void = {}
    ) {
        self.tempDirectory = tempDirectory
        self.fileManager = fileManager
        self.microphoneCapture = microphoneCapture
        self.now = now
        self.onCaptureFailure = onCaptureFailure
    }

    func setCaptureFailureHandler(_ callback: @escaping @Sendable () -> Void) async {
        await performOnWorker { [self] in onCaptureFailure = callback }
    }

    func configureDenoising(_ denoiser: (any MicrophoneDenoising)?) async {
        await performOnWorker { [self] in self.denoiser = denoiser }
    }

    func prepareForRecording() async {
        do {
            try await performOnWorker { [self] in
                guard session == nil else { return }
                try microphoneCapture.prepare()
            }
        } catch {
            AppLogger.error("Failed to prepare dictation microphone capture: \(error.localizedDescription)")
        }
    }

    func invalidatePreparedRecording() async {
        await performOnWorker { [self] in
            guard session == nil else {
                shouldInvalidatePreparedCaptureAfterRecording = true
                return
            }
            microphoneCapture.teardown()
            recordingMeter.reset()
        }
    }

    func startRecording() async throws { try await startRecording(stream: nil) }

    func startRecording(stream: DictationStream?) async throws {
        let requestedAt = DispatchTime.now().uptimeNanoseconds
        let startedSession = try await performOnWorker { [self] in
            try startRecordingOnWorker(stream: stream, requestedAt: requestedAt)
        }
        do {
            try await withTaskCancellationHandler {
                try Task.checkCancellation()
                try await startedSession.source.waitUntilReady()
            } onCancel: { [self] in
                workerQueue.async {
                    self.cancelSession(startedSession)
                }
            }
        } catch {
            await performOnWorker { [self] in
                cancelSession(startedSession)
                if !(error is CancellationError) { microphoneCapture.teardown() }
            }
            throw error
        }
    }

    func discardRecording() async {
        await performOnWorker { [self] in
            if let session { cancelSession(session) }
        }
    }

    func stopRecording() async throws -> RecordingResult? {
        try await performOnWorker { [self] in
            guard let session else { return nil }
            self.session = nil
            defer {
                if shouldInvalidatePreparedCaptureAfterRecording {
                    microphoneCapture.teardown()
                    shouldInvalidatePreparedCaptureAfterRecording = false
                }
                recordingMeter.reset()
            }
            do {
                return try session.stop()
            } catch {
                microphoneCapture.teardown()
                throw error
            }
        }
    }

    func currentLevel() -> Double? { recordingMeter.currentLevel() }

    func currentWaveform() -> SIMD4<Double> { recordingMeter.waveform() }

    private func startRecordingOnWorker(stream: DictationStream?, requestedAt: UInt64) throws -> LiveAudioRecordingSession {
        guard session == nil else { throw RecordingError.alreadyRecording }
        let prepareAt = DispatchTime.now().uptimeNanoseconds
        try microphoneCapture.prepare()
        let preparedAt = DispatchTime.now().uptimeNanoseconds
        try fileManager.createDirectory(at: tempDirectory, withIntermediateDirectories: true)
        let url = tempDirectory.appendingPathComponent("voicepen-\(UUID().uuidString).wav")
        let session = try LiveAudioRecordingSession(
            capture: microphoneCapture,
            url: url,
            fileManager: fileManager,
            meter: recordingMeter,
            denoiser: denoiser, stream: stream,
            now: now, onFailure: onCaptureFailure
        )
        self.session = session
        recordingMeter.reset()
        do {
            try microphoneCapture.start { [source = session.source] buffer in source.append(buffer) }
            AppLogger.info(
                String(
                    format: "Dictation startup timings: queue=%.3fs, prepare=%.3fs, file=%.3fs, start=%.3fs", Double(prepareAt - requestedAt) / 1e9,
                    Double(preparedAt - prepareAt) / 1e9, Double(session.createdAt - preparedAt) / 1e9, Double(DispatchTime.now().uptimeNanoseconds - session.createdAt) / 1e9))
            return session
        } catch {
            cancelSession(session)
            microphoneCapture.teardown()
            throw error
        }
    }

    private func cancelSession(_ canceled: LiveAudioRecordingSession) {
        guard session === canceled else { return }
        session = nil
        canceled.cancel()
        if shouldInvalidatePreparedCaptureAfterRecording {
            microphoneCapture.teardown()
            shouldInvalidatePreparedCaptureAfterRecording = false
        }
        recordingMeter.reset()
    }

    private func performOnWorker(_ operation: @escaping @Sendable () -> Void) async {
        await withCheckedContinuation { continuation in
            workerQueue.async {
                operation()
                continuation.resume()
            }
        }
    }

    private func performOnWorker<T: Sendable>(_ operation: @escaping @Sendable () throws -> T) async throws -> T {
        try await withCheckedThrowingContinuation { continuation in
            workerQueue.async {
                do { continuation.resume(returning: try operation()) } catch { continuation.resume(throwing: error) }
            }
        }
    }
}

nonisolated private final class DictationAudioFile: @unchecked Sendable {
    var file: AVAudioFile?
    init(url: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false) else { throw RecordingError.couldNotStart }
        file = try AVAudioFile(forWriting: url, settings: format.settings)
    }
    func append(_ buffer: AVAudioPCMBuffer) throws { try file?.write(from: buffer) }
}

nonisolated private final class LiveAudioRecordingSession: @unchecked Sendable {
    let source: MicrophoneSourceSession
    let createdAt: UInt64
    private let capture: CoreAudioMicrophoneCapturing
    private let inputDeviceName: String?
    private let audioFile: DictationAudioFile
    private let url: URL
    private let startedAt: Date
    private let fileManager: FileManager

    init(
        capture: CoreAudioMicrophoneCapturing, url: URL, fileManager: FileManager, meter: LiveRecordingMeter, denoiser: (any MicrophoneDenoising)?, stream: DictationStream?,
        now: @escaping @Sendable () -> TimeInterval, onFailure: @escaping @Sendable () -> Void
    ) throws {
        self.capture = capture
        self.inputDeviceName = capture.inputDeviceName
        self.url = url
        self.fileManager = fileManager
        self.startedAt = Date()
        let file = try DictationAudioFile(url: url)
        self.audioFile = file
        do {
            source = try MicrophoneSourceSession(
                inputFormat: capture.inputFormat, denoiser: denoiser, meter: meter, dictationStream: stream, onRaw: { buffer in try file.append(buffer) }, onFailure: onFailure,
                now: now)
        } catch {
            file.file = nil
            try? fileManager.removeItem(at: url)
            throw error
        }
        createdAt = DispatchTime.now().uptimeNanoseconds
    }

    func stop() throws -> RecordingResult {
        let stoppingAt = DispatchTime.now().uptimeNanoseconds
        capture.stop()
        do {
            let processed = try source.finish()
            audioFile.file = nil
            guard fileManager.fileExists(atPath: url.path) else { throw RecordingError.missingOutputFile }
            AppLogger.info(
                String(
                    format: "Dictation finalization: duration=%.3fs, frames=%d, finalize=%.3fs", Double(source.writtenFrames) / 16_000, source.writtenFrames,
                    Double(DispatchTime.now().uptimeNanoseconds - stoppingAt) / 1e9))
            return RecordingResult(
                url: url, startedAt: startedAt, endedAt: Date(), writtenFrameCount: source.writtenFrames,
                processedSamples: processed, inputDeviceName: inputDeviceName
            )
        } catch {
            source.cancel()
            audioFile.file = nil
            try? fileManager.removeItem(at: url)
            throw error
        }
    }

    func cancel() {
        capture.stop()
        source.cancel()
        audioFile.file = nil
        try? fileManager.removeItem(at: url)
    }
}
