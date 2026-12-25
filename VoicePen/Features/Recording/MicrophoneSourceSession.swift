@preconcurrency import AVFoundation
import Foundation

nonisolated protocol MicrophoneSampleSink: Sendable {
    func append(_ samples: [Float])
    func cancel()
}

extension DictationStream: MicrophoneSampleSink {}

// Capture delivers ordered buffers. The owner drains capture before finish or cancel.
nonisolated final class MicrophoneSourceSession: @unchecked Sendable {
    typealias Sink = @Sendable (AVAudioPCMBuffer) throws -> Void
    private let mono: PCMStreamConverter?
    private let raw: PCMStreamConverter
    private let rawStream: (any MicrophoneSampleSink)?
    private let onFirstSample: (@Sendable (TimeInterval) -> Void)?
    private let onRaw: Sink
    private let meter: LiveRecordingMeter
    private let suppression: MicrophoneSuppressionWorker?
    private let onFailure: @Sendable () -> Void
    private let now: @Sendable () -> TimeInterval
    private let started: TimeInterval
    private let timer: DispatchSourceTimer
    private let lock = NSLock()
    private var waiter: CheckedContinuation<Void, Error>?
    private var first: TimeInterval?
    private var firstDuration: TimeInterval = 0
    private var last: TimeInterval?
    private var failure: Error?
    private var closed = false
    private(set) var writtenFrames = 0

    var firstSampleTime: TimeInterval? { lock.withLock { first.map { $0 - firstDuration } } }
    var suppressionPeakBuffers: Int { suppression?.highWaterMark ?? 0 }
    var firstBufferTime: TimeInterval? { lock.withLock { first } }

    init(
        inputFormat: AVAudioFormat,
        denoiser: (any MicrophoneDenoising)?,
        meter: LiveRecordingMeter,
        onProcessed: Sink? = nil,
        dictationStream: (any MicrophoneSampleSink)? = nil,
        onFirstSample: (@Sendable (TimeInterval) -> Void)? = nil,
        onRaw: @escaping Sink,
        onFailure: @escaping @Sendable () -> Void,
        now: @escaping @Sendable () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
        maxPendingBuffers: Int = 128
    ) throws {
        guard let deviceMono = AVAudioFormat(standardFormatWithSampleRate: inputFormat.sampleRate, channels: 1),
            let target = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)
        else { throw RecordingError.couldNotStart }
        mono = inputFormat.matches(deviceMono) ? nil : try PCMStreamConverter(inputFormat: inputFormat, outputFormat: deviceMono)
        raw = try PCMStreamConverter(inputFormat: deviceMono, outputFormat: target)
        self.now = now
        started = now()
        self.onFirstSample = onFirstSample
        self.onRaw = onRaw
        self.onFailure = onFailure
        self.meter = meter
        rawStream = denoiser == nil ? dictationStream : nil
        suppression = denoiser.flatMap {
            do {
                return try MicrophoneSuppressionWorker(
                    stream: $0.makeStream(sampleRate: deviceMono.sampleRate), meter: meter,
                    sink: onProcessed, dictationStream: dictationStream, limit: maxPendingBuffers)
            } catch {
                dictationStream?.cancel()
                AppLogger.info("Microphone suppression unavailable: \(error.localizedDescription)")
                return nil
            }
        }
        timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))
        timer.setEventHandler { [weak self] in self?.checkDeadline() }
        timer.schedule(deadline: .now() + .seconds(1), repeating: .milliseconds(250))
        timer.resume()
    }

    deinit { timer.cancel() }

    func waitUntilReady() async throws {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                lock.withLock {
                    if let failure {
                        continuation.resume(throwing: failure)
                    } else if closed {
                        continuation.resume(throwing: CancellationError())
                    } else if first != nil {
                        continuation.resume()
                    } else {
                        waiter = continuation
                    }
                }
            }
        } onCancel: {
            self.fail(CancellationError(), notify: false)
        }
    }

    func checkDeadline() {
        let shouldNotify = lock.withLock {
            guard failure == nil, !closed else { return false }
            if let last {
                guard now() - last >= 5 else { return false }
                return recordFailure(RecordingError.microphoneStalled)
            }
            guard now() - started >= 10 else { return false }
            return recordFailure(RecordingError.couldNotStart)
        }
        if shouldNotify { onFailure() }
    }

    private func fail(_ error: Error, notify: Bool = true) {
        if lock.withLock({ recordFailure(error) }) && notify { onFailure() }
    }

    private func recordFailure(_ error: Error) -> Bool {
        guard failure == nil, !closed else { return false }
        failure = error
        waiter?.resume(throwing: error)
        waiter = nil
        return true
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        let arrival = now()
        guard lock.withLock({ !closed && failure == nil }) else { return }
        do {
            if let onFirstSample, firstBufferTime == nil {
                onFirstSample(arrival - Double(buffer.frameLength) / buffer.format.sampleRate)
            }
            try consume(mono?.convert(buffer) ?? buffer)
            lock.withLock {
                guard !closed, failure == nil else { return }
                if first == nil {
                    firstDuration = Double(buffer.frameLength) / buffer.format.sampleRate
                    first = arrival
                    waiter?.resume()
                    waiter = nil
                }
                last = arrival
            }
        } catch {
            AppLogger.error("Microphone conversion or write failed: \(error.localizedDescription)")
            fail(RecordingError.audioWriteFailed)
        }
    }

    private func consume(_ buffer: AVAudioPCMBuffer) throws {
        guard buffer.frameLength > 0 else { return }
        let converted = try raw.convert(buffer)
        try writeRaw(converted)
        if suppression?.submit(buffer) != true { meter.ingest(converted) }
    }

    private func writeRaw(_ buffer: AVAudioPCMBuffer) throws {
        guard buffer.frameLength > 0 else { return }
        try onRaw(buffer)
        if let rawStream, let data = buffer.floatChannelData?[0] {
            rawStream.append(Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength))))
        }
        writtenFrames += Int(buffer.frameLength)
    }

    private func close() -> Error? {
        timer.cancel()
        let firstDelay = firstBufferTime.map { String(format: "%.3f", $0 - started) } ?? "missing"
        AppLogger.info("Microphone startup to first PCM=\(firstDelay)s")
        return lock.withLock {
            closed = true
            waiter?.resume(throwing: CancellationError())
            waiter = nil
            return failure
        }
    }

    func cancel() {
        _ = close()
        suppression?.cancel()
    }

    func finish() throws -> [Float]? {
        do {
            if let error = close() { throw error }
            if let tail = try mono?.finish() { try consume(tail) }
            if let tail = try raw.finish() { try writeRaw(tail) }
            return suppression?.finish(expected: writtenFrames)
        } catch {
            suppression?.cancel()
            throw error
        }
    }
}

// Only the optional branch can fall behind. Discard its entire result on overload.
nonisolated private final class MicrophoneSuppressionWorker: @unchecked Sendable {
    private let queue = DispatchQueue(label: "voicepen.microphone.suppression", qos: .userInitiated)
    private let lock = NSLock()
    private var invalid = false
    private var pending = 0
    private var peak = 0
    var highWaterMark: Int { lock.withLock { peak } }
    private let limit: Int
    private let stream: any MicrophoneDenoisingStream
    private let meter: LiveRecordingMeter
    private let sink: MicrophoneSourceSession.Sink?
    private let dictationStream: (any MicrophoneSampleSink)?
    private var samples: [Float] = []
    private var emitted = 0

    init(
        stream: any MicrophoneDenoisingStream, meter: LiveRecordingMeter,
        sink: MicrophoneSourceSession.Sink?, dictationStream: (any MicrophoneSampleSink)?, limit: Int
    ) {
        self.stream = stream
        self.meter = meter
        self.sink = sink
        self.dictationStream = dictationStream
        self.limit = limit
    }

    func submit(_ buffer: AVAudioPCMBuffer) -> Bool {
        guard let data = buffer.floatChannelData?[0] else { return false }
        let accepted = lock.withLock {
            guard !invalid, pending < limit else { return false }
            pending += 1
            peak = max(peak, pending)
            return true
        }
        guard accepted else {
            discard("queue full")
            return false
        }
        let input = Array(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
        queue.async { [self] in
            defer { lock.withLock { pending -= 1 } }
            guard !lock.withLock({ invalid }) else { return }
            do { try collect(stream.append(input)) } catch { discard(error.localizedDescription) }
        }
        return true
    }

    private func discard(_ reason: String) {
        let report = lock.withLock {
            guard !invalid else { return false }
            invalid = true
            return true
        }
        dictationStream?.cancel()
        if report { AppLogger.info("Microphone suppression discarded: \(reason)") }
    }

    private func collect(_ output: [Float]) throws {
        guard !output.isEmpty else { return }
        guard output.allSatisfy(\.isFinite) else { throw RNNoiseOutputConditionerError.nonFiniteSample }
        meter.ingest(samples: output, sampleRate: 16_000)
        if let dictationStream {
            // Whole-recording attenuation depends on future peaks. Fall back if it is required.
            if output.contains(where: { abs($0) > 1 }) { dictationStream.cancel() } else { dictationStream.append(output) }
        }
        samples.append(contentsOf: output)
        if sink != nil && samples.count >= 16_000 * 60 { _ = try flush() }
    }

    private func flush() throws -> [Float] {
        let result = try RNNoiseOutputConditioner.condition(samples)
        AppLogger.info("Microphone RNNoise input-peak=\(result.inputPeak) output-peak=\(result.outputPeak) attenuation-applied=\(result.attenuationApplied)")
        if let sink, !samples.isEmpty {
            try sink(MonoPCM(samples: result.samples, sampleRate: 16_000).makeBuffer())
        }
        emitted += samples.count
        samples.removeAll(keepingCapacity: false)
        return sink == nil ? result.samples : []
    }

    func finish(expected: Int) -> [Float]? {
        queue.sync {
            AppLogger.info("Microphone suppression queue peak=\(peak) limit=\(limit)")
            guard !lock.withLock({ invalid }) else { return nil }
            do {
                try collect(stream.finish())
                let difference = expected - emitted - samples.count
                guard abs(difference) <= 1, samples.count + difference >= 0 else {
                    throw RecordingError.audioWriteFailed
                }
                if difference == 1 { samples.append(0) }
                if difference == -1 { samples.removeLast() }
                return try flush()
            } catch {
                discard(error.localizedDescription)
                return nil
            }
        }
    }

    func cancel() {
        lock.withLock { invalid = true }
        queue.sync {}
    }
}
