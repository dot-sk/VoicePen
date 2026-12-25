import AVFoundation
import Foundation

@testable import VoicePenCore

@main
struct MeetingLevelProbe {
    static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let manifest = try JSONDecoder().decode(ModelManifest.self, from: Data(contentsOf: root.appendingPathComponent("VoicePen/Resources/model-manifest.json")))
        guard let model = manifest.compatibleModels.first(where: { $0.id == TranscribeNativeContext.modelID }) else { throw TranscribeError.incompatibleModel }
        let context = try TranscribeNativeContext.load(path: root.appendingPathComponent(".local/asr-quality/v4-probe/v4-Q8_0.gguf").path, model: model)
        if let arg = CommandLine.arguments.dropFirst().first, let seconds = Int(arg), (12...7200).contains(seconds) {
            return try await replay(seconds: seconds, model: model, context: context, root: root)
        }
        for name in ["ru", "ru-short", "ru-long", "dots", "jfk"] {
            let input = try Data(contentsOf: root.appendingPathComponent(".local/gigaam-stream-native/\(name).pcm"))
            let samples = input.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
            try await compare(name: name, samples: samples, context: context)
        }
    }

    private static func compare(name: String, samples: [Float], context: TranscribeLoadedContext) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let io = AVFoundationMeetingAudioFileIO()
        let duration = Double(samples.count) / 16_000
        var mic = samples.map { $0 * 0.1 }
        var remote = [Float](repeating: 0, count: samples.count)
        for i in samples.count / 2..<samples.count {
            mic[i] = 0
            remote[i] = samples[i]
        }
        mic[samples.count * 9 / 10] = 0.95
        var chunks: [MeetingAudioChunk] = []
        for (kind, track) in [(MeetingSourceKind.microphone, mic), (.systemAudio, remote)] {
            let url = directory.appendingPathComponent(kind.rawValue + ".wav")
            _ = try io.writeMonoSamples(track, to: url)
            chunks.append(MeetingAudioChunk(url: url, source: kind, startOffset: 0, duration: duration))
        }
        let master = try await AVFoundationMeetingAudioChunker(outputDirectory: directory).master(chunks, duration: duration)
        guard let url = master.chunks.first?.url else { throw TranscribeError.invalidAudio }
        let leveled = try await SystemVoiceLevelingProcessor(outputDirectory: directory).process(audioURL: url)
        let offlinePCM = try io.readMonoSamples(from: leveled, targetSampleRate: 16_000)
        let batch = try context.transcribe(offlinePCM, NativeAbortToken(), true)
        var leveler = MeetingStreamingLeveler()
        guard let session = try context.beginMeetingStream?(NativeAbortToken()) else { throw TranscribeError.unsupportedOptions }
        for start in stride(from: 0, to: samples.count, by: 997) {
            let range = start..<min(samples.count, start + 997)
            let output = leveler.process(microphone: Array(mic[range]), systemAudio: Array(remote[range]))
            guard output.count == range.count else { throw TranscribeError.invalidAudio }
            try session.feed(output, preview: nil)
        }
        let live = try session.finish()
        let control = try context.transcribe(samples, NativeAbortToken(), true)
        func words(_ result: TranscriptionClientResult) -> [String] {
            result.text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
        }
        let timings = live.segments.flatMap(\.words)
        guard !timings.isEmpty, !words(control).isEmpty,
            zip(timings, timings.dropFirst()).allSatisfy({ $0.startTime <= $1.startTime }),
            live.executionDiagnostics?.inputSampleCount == samples.count
        else { throw TranscribeError.incompleteOutput }
        let metrics = [words(control), words(batch), words(live)]
        print(
            name, "control/batch/live counts", metrics.map(\.count), "edits from clean control", metrics.map { distance(metrics[0], $0) },
            "first/last", metrics.map { [$0.first ?? "", $0.last ?? ""] }, "times", timings.first!.startTime, timings.last!.endTime)
    }

    private static func distance(_ lhs: [String], _ rhs: [String]) -> Int {
        var row = Array(0...rhs.count)
        for (i, word) in lhs.enumerated() {
            var next = [i + 1]
            for (j, other) in rhs.enumerated() {
                next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + (word == other ? 0 : 1)))
            }
            row = next
        }
        return row[rhs.count]
    }
    @MainActor private final class Recorder: MeetingRecordingClient {
        let sourceStatus = MeetingSourceStatus.idle
        let recording: MeetingRecordingResult
        init(_ recording: MeetingRecordingResult) { self.recording = recording }
        func start() async throws {}
        func stop() async throws -> MeetingRecordingResult { recording }
        func cancel() async throws {}
    }

    private actor Batch: TranscriptionClient {
        let context: TranscribeLoadedContext
        private(set) var calls = 0
        init(_ context: TranscribeLoadedContext) { self.context = context }
        func prepareTranscription() async throws -> PreparedTranscription {
            PreparedTranscription(capabilities: .gigaAM) { try await self.transcribe($0) }
        }
        func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionClientResult {
            calls += 1
            let samples = try AVFoundationMeetingAudioFileIO().readMonoSamples(from: request.audioURL, targetSampleRate: 16_000)
            return try context.transcribe(samples, NativeAbortToken(), true)
        }
    }

    private actor Progress {
        private var samples = 0
        private(set) var result: (TranscriptionClientResult, ContinuousClock.Instant)?
        func complete(_ value: TranscriptionClientResult) { result = (value, ContinuousClock.now) }

        func advance(_ count: Int) { samples += count }

        func waitFor(_ target: Int) async throws {
            let clock = ContinuousClock()
            let deadline = clock.now.advanced(by: .seconds(10))
            while samples < target {
                if clock.now > deadline { throw TranscribeError.incompleteOutput }
                try await Task.sleep(for: .milliseconds(2))
            }
        }
    }

    @MainActor private final class SpeakerProbe: MeetingDiarizationClient {
        let client = NemotronMeetingDiarizationClient(
            cacheDirectory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/VoicePen/DiarizationModels"))
        func warmUp() async throws { try await client.warmUp() }
        func resetCache() async { await client.resetCache() }
        func diarize(recording: MeetingDiarizationRecording) async throws -> MeetingDiarizationResult {
            let result = try await client.diarize(recording: recording)
            for turn in result.turns { print("TURN", turn.startOffset, turn.endOffset, turn.speakerId) }
            return result
        }
    }

    @MainActor private static func replay(seconds: Int, model: ModelManifestModel, context: TranscribeLoadedContext, root: URL) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let timing = CommandLine.arguments.contains("--timing")
        let diarizer = timing ? SpeakerProbe() : nil
        if let diarizer, !diarizer.client.isModelInstalled { throw TranscribeError.incompatibleModel }
        func pcm(_ name: String) throws -> [Float] {
            let input = try Data(contentsOf: root.appendingPathComponent(".local/gigaam-stream-native/\(name).pcm"))
            return input.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        let samples = try pcm("dots")
        var tracks: ([Float], [Float])?
        if timing {
            if seconds == 12 || seconds == 14 {
                let name = seconds == 12 ? "sortformer" : "multitalker"
                let url = root.appendingPathComponent(".local/gigaam-stream-native/verify/samples/\(name)-2spk-mix.wav")
                let mix = try AVFoundationMeetingAudioFileIO().readMonoSamples(from: url, targetSampleRate: 16_000)
                guard mix.count == seconds * 16_000 else { throw TranscribeError.invalidAudio }
                tracks = (mix, Array(repeating: 0, count: mix.count))
            } else {
                guard seconds.isMultiple(of: 24) else { throw TranscribeError.invalidAudio }
                let shifts = CommandLine.arguments.contains("--stagger") ? [0, 3_680, 7_840, 12_640] : [0]
                var local = [Float](repeating: 0, count: 24 * 16_000 * shifts.count)
                var remote = local
                var a = try pcm("ru-short")
                var b =
                    try CommandLine.arguments.contains("--russian")
                    ? AVFoundationMeetingAudioFileIO().readMonoSamples(
                        from: root.appendingPathComponent(".local/gigaam-stream-native/verify/samples/fleurs-ru.wav"), targetSampleRate: 16_000)
                    : pcm("jfk")
                if CommandLine.arguments.contains("--reverse") { swap(&a, &b) }
                for (i, shift) in shifts.enumerated() {
                    let start = i * 384_000 + shift
                    local.replaceSubrange(start..<(start + a.count), with: a)
                    remote.replaceSubrange((start + 192_000)..<(start + 192_000 + b.count), with: b)
                }
                tracks = (local, remote)
            }
        } else if seconds < 30 {
            throw TranscribeError.invalidAudio
        }
        let format = try AVFoundationMeetingAudioFileIO().processingFormat()
        let mic = try MeetingAudioBufferFileSink(source: .microphone, outputURL: directory.appendingPathComponent("mic.wav"), format: format)
        let system = try MeetingAudioBufferFileSink(source: .systemAudio, outputURL: directory.appendingPathComponent("remote.wav"), format: format)
        let profile = MeetingStreamProfile(model: model, language: "auto", dictionary: [], leveling: true, denoising: false, timecodes: true, speakers: timing)
        let progress = Progress()
        let coordinator = MeetingStreamCoordinator(
            directory: directory, profile: { profile },
            recognize: { _, packets in
                guard let decoder = try context.beginMeetingStream?(NativeAbortToken()) else { throw TranscribeError.incompleteOutput }
                for await packet in packets {
                    try Task.checkCancellation()
                    try decoder.feed(packet, preview: nil)
                    await progress.advance(packet.count)
                }
                let result = try decoder.finish()
                await progress.complete(result)
                return result
            })
        coordinator.start()
        guard let stream = coordinator.current else { throw TranscribeError.incompleteOutput }
        let batch = Batch(context)
        let history = MeetingHistoryStore(databaseURL: directory.appendingPathComponent("history.db"))
        let clock = ContinuousClock()
        let start = clock.now
        stream.begin(.microphone, at: 0, url: mic.outputURL)
        stream.begin(.systemAudio, at: 0, url: system.outputURL)
        let count = seconds * 16_000
        let size = 3200
        guard let local = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size)),
            let remote = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(size)),
            let left = local.floatChannelData?[0], let right = remote.floatChannelData?[0]
        else { throw TranscribeError.invalidAudio }
        for start in stride(from: 0, to: count, by: size) {
            // Accelerate the simulated clock while keeping a bounded producer lead.
            try await progress.waitFor(start - 32_000)
            let length = min(size, count - start)
            local.frameLength = AVAudioFrameCount(length)
            remote.frameLength = AVAudioFrameCount(length)
            for i in 0..<length {
                if let tracks {
                    let pos = (start + i) % tracks.0.count
                    left[i] = tracks.0[pos]
                    right[i] = tracks.1[pos]
                    continue
                }
                let position = (start + i) % samples.count
                left[i] = position < samples.count / 2 ? samples[position] * 0.1 : 0
                right[i] = position >= samples.count / 2 ? samples[position] : 0
                if position == samples.count * 9 / 10 { left[i] = 0.95 }
            }
            try mic.append(local)
            try system.append(remote)
            stream.append(Array(UnsafeBufferPointer(start: left, count: length)))
            stream.appendSystem(remote)
        }
        try await progress.waitFor(count - 16_000)
        let stop = clock.now
        let duration = Double(seconds)
        guard let micChunk = try mic.finish(startOffset: 0, endOffset: duration),
            let systemChunk = try system.finish(startOffset: 0, endOffset: duration)
        else { throw TranscribeError.invalidAudio }
        let recording = MeetingRecordingResult(
            startedAt: Date().addingTimeInterval(-duration), endedAt: Date(), chunks: [micChunk, systemChunk],
            sourceFlags: MeetingSourceFlags(microphoneCaptured: true, systemAudioCaptured: true), errorMessage: nil, duration: duration)
        let pipeline = MeetingPipeline(
            recorder: Recorder(recording),
            audioPreprocessor: LiveAudioPreprocessingClient(outputDirectory: directory),
            voiceLevelingProcessor: SystemVoiceLevelingProcessor(outputDirectory: directory),
            chunker: AVFoundationMeetingAudioChunker(outputDirectory: directory),
            transcriber: batch, diarizer: diarizer, historyStore: history, streamCoordinator: coordinator,
            recoveryAudioStore: MeetingRecoveryAudioStore(directory: directory.appendingPathComponent("recovery")),
            meetingVoiceLevelingEnabledProvider: { true }, meetingDiarizationEnabledProvider: { timing })
        let entry = try await pipeline.stopAndProcess()
        guard let saved = try history.loadEntry(id: entry.id), saved.status == .completed,
            saved.recoveryAudio?.isAvailableForRetry() == true, !saved.transcriptText.isEmpty,
            await batch.calls == 0, let (result, end) = await progress.result
        else { throw TranscribeError.incompleteOutput }
        let persisted = clock.now
        let words = result.segments.flatMap(\.words)
        if timing {
            for word in words { print("WORD", word.startTime, word.endTime, word.text) }
            print("SAVED", saved.speakerCount ?? 0)
            print(saved.transcriptText)
            guard saved.speakerCount != nil else { throw TranscribeError.incompleteOutput }
        }
        guard let first = words.first, let last = words.last, timing || (first.startTime < 2 && last.endTime > duration - 5),
            zip(words, words.dropFirst()).allSatisfy({ $0.startTime <= $1.startTime }),
            result.executionDiagnostics?.inputSampleCount == count
        else { throw TranscribeError.incompleteOutput }
        print(
            "replay", seconds, "elapsed", start.duration(to: end), "stop-to-ASR", stop.duration(to: end), "samples", count,
            "words", words.count, "first", first.startTime, "last", last.endTime, "stop-to-saved", stop.duration(to: persisted))
        if CommandLine.arguments.contains("--paired") {
            let retry = clock.now
            let reference = try await pipeline.retryProcessing(saved)
            guard reference.status == .completed, await batch.calls == 1, reference.id == saved.id,
                let updated = try history.loadEntry(id: saved.id), !updated.transcriptText.isEmpty
            else { throw TranscribeError.incompleteOutput }
            if timing {
                print("BATCH", updated.speakerCount ?? 0)
                print(updated.transcriptText)
            }
            print("batch retry", retry.duration(to: clock.now), "recognized words", updated.recognizedWordCount ?? 0, "live", saved.recognizedWordCount ?? 0)
        }
    }
}
