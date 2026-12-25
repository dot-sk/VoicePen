@preconcurrency import AVFoundation
import Foundation

nonisolated struct MeetingStreamProfile: Equatable, Sendable {
    let model: ModelManifestModel
    let language: String
    let dictionary: [TermEntry]
    let leveling: Bool
    let denoising: Bool
    let timecodes: Bool
    let speakers: Bool
}

@MainActor
final class MeetingStreamCoordinator {
    private let directory: URL
    let profile: () -> MeetingStreamProfile?
    let recognize: MeetingCaptureStream.Recognize
    private(set) var current: MeetingCaptureStream?

    init(directory: URL, profile: @escaping () -> MeetingStreamProfile?, recognize: @escaping MeetingCaptureStream.Recognize) {
        self.directory = directory
        self.profile = profile
        self.recognize = recognize
    }

    func start() {
        cancel()
        guard let profile = profile(), profile.model.backendKind == .gigaAM else { return }
        current = MeetingCaptureStream(profile: profile, directory: directory, recognize: recognize)
    }

    func cancel() {
        current?.cancel()
        current = nil
    }

    func take() -> MeetingCaptureStream? {
        defer { current = nil }
        return current
    }
}

nonisolated final class MeetingCaptureStream: MicrophoneSampleSink, Sendable {
    typealias Recognize = @Sendable (ModelManifestModel, AsyncStream<[Float]>) async throws -> TranscriptionClientResult
    private enum Event: @unchecked Sendable {
        case begin(MeetingSourceKind, Int, URL)
        case microphone([Float])
        case system(AVAudioPCMBuffer)
        case stop(MeetingRecordingResult)
    }

    let profile: MeetingStreamProfile
    private final class TemporaryMaster: Sendable {
        let url: URL

        init(directory: URL) {
            url = directory.appendingPathComponent("voicepen-meeting-master-\(UUID().uuidString).wav")
        }

        deinit { try? FileManager.default.removeItem(at: url) }
    }

    private let master: TemporaryMaster
    var masterURL: URL { master.url }
    private let input: AsyncStream<Event>.Continuation
    private let consumer: Task<TranscriptionClientResult?, Never>
    struct Summary: Sendable {
        let count: Int
        let energy: [MeetingSourceKind: [Double]]
        let confirmedSpeech: Bool
    }

    private let worker: Task<Summary?, Never>
    var summary: Summary? { get async { await worker.value } }

    init(profile: MeetingStreamProfile, directory: URL, capacity: Int = 128, recognize: @escaping Recognize) {
        self.profile = profile
        let master = TemporaryMaster(directory: directory)
        self.master = master
        let (events, input) = AsyncStream<Event>.makeStream(bufferingPolicy: .bufferingOldest(capacity))
        self.input = input
        let (packets, output) = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingOldest(32))
        let consumer = Task.detached(priority: .utility) {
            defer { input.finish() }
            return try? await recognize(profile.model, packets)
        }
        self.consumer = consumer
        worker = Task.detached(priority: .utility) {
            defer {
                output.finish()
                withExtendedLifetime(master) {}
            }
            do {
                try Task.checkCancellation()
                try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
                let format = try AVFoundationMeetingAudioFileIO().storageFormat()
                let writer = try AVAudioFile(forWriting: master.url, settings: format.settings)
                var timeline = try Timeline(leveling: profile.leveling)
                var speech = SpeechEvidence()
                var pending: [Float] = []
                func send(_ samples: [Float]) throws {
                    speech.append(samples)
                    try writer.write(from: MonoPCM(samples: samples, sampleRate: 16_000).makeBuffer())
                    guard case .enqueued = output.yield(samples) else { throw IncrementalMeetingMixer.Failure.overflow }
                }
                func emit(_ samples: [Float]) throws {
                    pending += samples
                    while pending.count >= 1_600 {
                        try send(Array(pending.prefix(1_600)))
                        pending.removeFirst(1_600)
                    }
                }
                for await event in events {
                    try Task.checkCancellation()
                    switch event {
                    case let .begin(source, offset, url):
                        try timeline.begin(source, offset, url, emit)
                    case let .microphone(samples):
                        try timeline.append(samples, .microphone, emit)
                    case let .system(buffer):
                        try timeline.system(buffer, emit)
                    case let .stop(recording):
                        let count = try timeline.finish(recording, emit)
                        if !pending.isEmpty { try send(pending) }
                        return Summary(count: count, energy: timeline.energy.mapValues { $0.bins }, confirmedSpeech: speech.confirmed)
                    }
                }
            } catch {
                AppLogger.info("Meeting stream discarded: \(error.localizedDescription)")
            }
            consumer.cancel()
            input.finish()
            return nil
        }
    }

    private func submit(_ event: Event) {
        guard !worker.isCancelled, case .enqueued = input.yield(event) else {
            cancel()
            return
        }
    }

    func begin(_ source: MeetingSourceKind, at offset: TimeInterval, url: URL) {
        guard offset.isFinite, offset >= 0, offset < 86_400 else {
            cancel()
            return
        }
        submit(.begin(source, Int((offset * 16_000).rounded()), url))
    }

    func append(_ samples: [Float]) {
        guard samples.count <= 16_000 else {
            cancel()
            return
        }
        submit(.microphone(samples))
    }

    func appendSystem(_ buffer: AVAudioPCMBuffer) {
        guard !worker.isCancelled, buffer.frameLength <= 16_384, buffer.format.channelCount <= 8,
            let copy = buffer.copyPCMFrames()
        else {
            cancel()
            return
        }
        submit(.system(copy))
    }

    func cancel() {
        worker.cancel()
        consumer.cancel()
        input.finish()
    }

    func finish(_ recording: MeetingRecordingResult) async -> TranscriptionClientResult? {
        submit(.stop(recording))
        input.finish()
        return await withTaskCancellationHandler {
            guard let count = await worker.value?.count, let result = await consumer.value,
                !worker.isCancelled, !consumer.isCancelled, !Task.isCancelled,
                result.executionDiagnostics?.inputSampleCount == count,
                result.text.isEmpty || !(profile.timecodes || profile.speakers) || !result.segments.isEmpty
            else { return nil }
            var metadata = VoiceTranscriptionModelMetadata(model: profile.model)
            metadata.recognitionLanguage = RecognitionCapabilities.gigaAM.effectiveLanguage(
                TranscriptionLanguageResolver.resolve(profile.language))
            return TranscriptionClientResult(
                text: result.text, segments: result.segments, modelMetadata: metadata,
                executionDiagnostics: result.executionDiagnostics, confidence: result.confidence)
        } onCancel: {
            cancel()
        }
    }

    deinit { cancel() }

    // A positive result must still hold after Int16 quantization and excluding
    // the final partial analysis window. Uncertain input uses the full file check.
    private struct SpeechEvidence {
        var confirmed = false
        private var samples: [Float] = []

        mutating func append(_ packet: [Float]) {
            guard !confirmed else { return }
            samples += packet
            while samples.count >= 9_600 {
                confirmed = AudioSilenceTrimmer.containsSpeech(
                    samples: Array(samples.prefix(9_600)), sampleRate: 16_000,
                    threshold: AudioSilenceTrimmer.defaultThreshold + 2.0 / 32_768,
                    minimumSpeechDuration: VoicePenConfig.minimumSpeechSignalDuration + AudioSilenceTrimmer.defaultAnalysisWindowDuration)
                samples.removeFirst(9_600)
                if confirmed {
                    samples.removeAll()
                    return
                }
            }
        }
    }

    private struct SourceEnergy {
        private(set) var bins: [Double] = []
        private var tail: [Float] = []

        mutating func append(_ samples: [Float]) {
            tail += samples
            // A source can lead the other by up to the mixer's ring capacity.
            while tail.count >= 32_000 + 1_600 { commit(1_600) }
        }

        mutating func finish(at count: Int) throws {
            let remaining = count - bins.count * 1_600
            guard (0...tail.count).contains(remaining) else { throw IncrementalMeetingMixer.Failure.coverage }
            tail.removeLast(tail.count - remaining)
            while !tail.isEmpty { commit(min(1_600, tail.count)) }
        }

        private mutating func commit(_ frames: Int) {
            bins.append(tail.prefix(frames).reduce(0.0) { $0 + Double(abs($1)) } / Double(frames))
            tail.removeFirst(frames)
        }
    }

    private struct Timeline {
        var energy: [MeetingSourceKind: SourceEnergy] = [:]
        private var converter: PCMStreamConverter?
        private var mixer: IncrementalMeetingMixer
        private var origins: [MeetingSourceKind: (offset: Int, url: URL)] = [:]
        private var next: [MeetingSourceKind: Int] = [:]
        typealias Emit = ([Float]) throws -> Void
        typealias Failure = IncrementalMeetingMixer.Failure

        init(leveling: Bool) throws {
            mixer = try IncrementalMeetingMixer(
                gains: [.microphone: 1, .systemAudio: 1], scale: 1,
                leveler: MeetingStreamingLeveler(enabled: leveling), reserve: 5_120)
        }

        mutating func begin(_ source: MeetingSourceKind, _ offset: Int, _ url: URL, _ emit: Emit) throws {
            guard origins[source] == nil else { throw Failure.coverage }
            origins[source] = (offset, url)
            next[source] = offset
            try mixer.silence(0..<offset, source: source, emit: emit)
        }

        mutating func append(_ samples: [Float], _ source: MeetingSourceKind, _ emit: Emit) throws {
            guard let offset = next[source] else { throw Failure.coverage }
            try mixer.append(samples, source: source, at: offset, emit: emit)
            energy[source, default: SourceEnergy()].append(samples)
            next[source] = offset + samples.count
        }

        mutating func system(_ buffer: AVAudioPCMBuffer, _ emit: Emit) throws {
            if converter == nil {
                converter = try PCMStreamConverter(inputFormat: buffer.format, outputFormat: AVFoundationMeetingAudioFileIO().processingFormat())
            }
            guard let converter, converter.inputFormat.matches(buffer.format) else { throw Failure.coverage }
            try appendSystemSamples(converter.convert(buffer), emit)
        }

        mutating func appendSystemSamples(_ buffer: AVAudioPCMBuffer, _ emit: Emit) throws {
            guard buffer.frameLength > 0 else { return }
            guard let samples = buffer.floatChannelData?[0] else { throw Failure.invalidAudio }
            try append(Array(UnsafeBufferPointer(start: samples, count: Int(buffer.frameLength))), .systemAudio, emit)
        }

        mutating func finish(_ recording: MeetingRecordingResult, _ emit: Emit) throws -> Int {
            if let tail = try converter?.finish() { try appendSystemSamples(tail, emit) }
            let chunks = recording.transcriptionChunks ?? recording.chunks
            guard chunks.count == 2, !recording.sourceFlags.partial,
                recording.sourceFlags.systemAudioCaptured, recording.sourceFlags.microphoneCaptured,
                recording.duration.isFinite, recording.duration > 0, recording.duration < 86_400
            else { throw Failure.coverage }
            let count = Int((recording.duration * 16_000).rounded())
            for source in [MeetingSourceKind.microphone, .systemAudio] {
                guard let chunk = chunks.first(where: { $0.source == source }),
                    let origin = origins[source], origin.url == chunk.url,
                    abs(Double(origin.offset) - chunk.startOffset * 16_000) <= 0.51,
                    let end = next[source], end > origin.offset, origin.offset < count,
                    abs(Double(min(end, count) - origin.offset) - chunk.duration * 16_000) <= 1.01,
                    let readable = try AVFoundationMeetingAudioFileIO().readableDuration(for: chunk),
                    abs(readable * 16_000 - Double(end - origin.offset)) <= 1
                else { throw Failure.coverage }
                try energy[source]?.finish(at: min(end, count) - origin.offset)
                if end < count { try mixer.silence(end..<count, source: source, emit: emit) }
            }
            try mixer.finish(at: count, emit: emit)
            return count
        }
    }
}
