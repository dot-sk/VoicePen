@preconcurrency import AVFoundation
import Foundation

nonisolated enum MeetingMicrophoneRecoveryProcessor {
    struct Result: Sendable {
        var chunks: [MeetingAudioChunk]
        var temporaryURLs: [URL]
    }

    static func prepare(
        _ chunks: [MeetingAudioChunk],
        denoiser: (any MicrophoneDenoising)?,
        audioFileIO: MeetingAudioFileIO
    ) async throws -> Result {
        guard let denoiser else { return Result(chunks: chunks, temporaryURLs: []) }
        let task = Task.detached(priority: .userInitiated) {
            var result = Result(chunks: [], temporaryURLs: [])
            do {
                for chunk in chunks {
                    try Task.checkCancellation()
                    guard chunk.source == .microphone else {
                        result.chunks.append(chunk)
                        continue
                    }
                    let processed = try process(chunk, denoiser: denoiser, audioFileIO: audioFileIO)
                    result.chunks.append(processed)
                    if processed.url != chunk.url { result.temporaryURLs.append(processed.url) }
                }
                return result
            } catch {
                for url in result.temporaryURLs { try? FileManager.default.removeItem(at: url) }
                throw error
            }
        }
        return try await withTaskCancellationHandler {
            let result = try await task.value
            if Task.isCancelled {
                for url in result.temporaryURLs { try? FileManager.default.removeItem(at: url) }
                throw CancellationError()
            }
            return result
        } onCancel: {
            task.cancel()
        }
    }

    private static func process(
        _ chunk: MeetingAudioChunk,
        denoiser: any MicrophoneDenoising,
        audioFileIO: MeetingAudioFileIO
    ) throws -> MeetingAudioChunk {
        let outputURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("voicepen-meeting-retry-mic-\(UUID().uuidString).wav")
        var writer: ExtendedAudioFileWriter?
        do {
            let stream = try denoiser.makeStream(sampleRate: audioFileIO.sampleRate)
            let format = try audioFileIO.processingFormat()
            writer = try ExtendedAudioFileWriter(
                outputURL: outputURL, clientFormat: format,
                fileFormat: audioFileIO.storageFormat(), writeMode: .synchronous)
            var position = chunk.startOffset
            let end = chunk.startOffset + chunk.duration
            var expected = 0
            var written = 0
            var pending: [Float] = []
            func write(_ samples: [Float]) throws {
                guard !samples.isEmpty else { return }
                let conditioned = try RNNoiseOutputConditioner.condition(samples)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)),
                    let channel = buffer.floatChannelData?[0]
                else { throw MeetingRecordingError.noCapturedAudio }
                buffer.frameLength = AVAudioFrameCount(samples.count)
                conditioned.samples.withUnsafeBufferPointer { source in
                    if let base = source.baseAddress { channel.update(from: base, count: samples.count) }
                }
                try writer?.write(buffer)
                written += samples.count
            }
            while position < end {
                try Task.checkCancellation()
                let window = MeetingAudioChunk(
                    url: chunk.url, source: .microphone,
                    startOffset: position, duration: min(30, end - position))
                guard let audio = try audioFileIO.readMonoSampleWindow(window, in: chunk), !audio.samples.isEmpty else { break }
                expected += audio.samples.count
                pending += try stream.append(audio.samples)
                // Condition complete windows before quantizing the derived PCM file.
                while pending.count >= 480_000 {
                    try write(Array(pending.prefix(480_000)))
                    pending.removeFirst(480_000)
                }
                position += audio.duration
            }
            pending += try stream.finish()
            try write(pending)
            guard expected > 0, written == expected else {
                throw MeetingRecordingError.captureFailed("Meeting microphone processing changed the audio duration.")
            }
            try writer?.close()
            return MeetingAudioChunk(
                url: outputURL, source: .microphone,
                startOffset: chunk.startOffset, duration: Double(written) / audioFileIO.sampleRate)
        } catch {
            try? writer?.close()
            try? FileManager.default.removeItem(at: outputURL)
            if error is CancellationError { throw error }
            AppLogger.info("Meeting recovery microphone suppression skipped: \(error.localizedDescription)")
            return chunk
        }
    }
}
