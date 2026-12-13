import AVFoundation
import Foundation

final class LiveAudioPreprocessingClient: AudioPreprocessingClient {
    private let detectSpeech: (@Sendable ([Float]) -> Bool?)?
    private let outputDirectory: URL
    private let clarityProcessor: WhisperOptimalAudioProcessor?

    init(
        outputDirectory: URL,
        clarityProcessor: WhisperOptimalAudioProcessor? = nil,
        detectSpeech: (@Sendable ([Float]) -> Bool?)? = nil
    ) {
        self.detectSpeech = detectSpeech
        self.outputDirectory = outputDirectory
        self.clarityProcessor = clarityProcessor
    }

    func preprocess(audioURL: URL) async throws -> URL {
        try await preprocess(audioURL: audioURL, processedSamples: nil)
    }

    func preprocess(audioURL: URL, processedSamples: [Float]?) async throws -> URL {
        let outputDirectory = outputDirectory
        let clarityProcessor = clarityProcessor
        let detectSpeech = detectSpeech
        return try await Task.detached(priority: .userInitiated) {
            try FileManager.default.createDirectory(
                at: outputDirectory,
                withIntermediateDirectories: true
            )

            return try preprocessAudio(
                inputURL: audioURL,
                outputDirectory: outputDirectory,
                processedSamples: processedSamples,
                clarityProcessor: clarityProcessor,
                detectSpeech: detectSpeech
            )
        }.value
    }
}

nonisolated private func preprocessAudio(
    inputURL: URL,
    outputDirectory: URL,
    processedSamples: [Float]?,
    clarityProcessor: WhisperOptimalAudioProcessor?,
    detectSpeech: (@Sendable ([Float]) -> Bool?)?
) throws -> URL {
    let totalStart = DispatchTime.now().uptimeNanoseconds

    let readStart = DispatchTime.now().uptimeNanoseconds
    let input = try processedSamples.map { MonoPCM(samples: $0, sampleRate: 16_000) } ?? MonoPCM.read(from: inputURL)
    let readDuration = elapsedTime(since: readStart)

    var samples = input.samples
    let didDenoise = processedSamples != nil

    let clarityStart = DispatchTime.now().uptimeNanoseconds
    var didClarity = false
    if let clarityProcessor {
        samples = clarityProcessor.process(
            samples: samples,
            sampleRate: input.sampleRate
        )
        didClarity = true
    }
    let clarityDuration = elapsedTime(since: clarityStart)

    let silenceStart = DispatchTime.now().uptimeNanoseconds
    let analysis = AudioSilenceTrimmer.analyze(
        samples: samples,
        sampleRate: input.sampleRate,
        minimumSpeechDuration: VoicePenConfig.minimumSpeechSignalDuration
    )
    let detected = input.sampleRate == 16_000 ? detectSpeech?(samples) : nil
    guard detected ?? (analysis != nil) else {
        throw AudioPreprocessingError.noSpeechDetected
    }
    let trimRange = analysis?.trimRange(
        sampleCount: samples.count,
        sampleRate: input.sampleRate
    )
    let silenceDuration = elapsedTime(since: silenceStart)

    if !didDenoise && !didClarity && trimRange == nil {
        return inputURL
    }

    let outputName: String
    if trimRange != nil {
        outputName = "voicepen-trimmed"
    } else if didDenoise {
        outputName = "voicepen-denoised"
    } else {
        outputName = "voicepen-processed"
    }

    let outputURL =
        outputDirectory
        .appendingPathComponent("\(outputName)-\(UUID().uuidString)")
        .appendingPathExtension("wav")
    let writeStart = DispatchTime.now().uptimeNanoseconds
    let resultURL = try createTemporaryAudioFile(at: outputURL) {
        let output = MonoPCM(samples: samples, sampleRate: input.sampleRate)
        if let trimRange {
            try output.write(to: outputURL, sampleRange: trimRange)
        } else {
            try output.write(to: outputURL)
        }
    }
    let writeDuration = elapsedTime(since: writeStart)

    AppLogger.info(
        String(
            format:
                "Audio preprocessing timings: read=%.3fs, clarity=%.3fs, silence=%.3fs, write=%.3fs, total=%.3fs",
            readDuration,
            clarityDuration,
            silenceDuration,
            writeDuration,
            elapsedTime(since: totalStart)
        )
    )
    return resultURL
}

nonisolated private func createTemporaryAudioFile(
    at url: URL,
    operation: () throws -> Void
) throws -> URL {
    do {
        try operation()
        return url
    } catch {
        try? FileManager.default.removeItem(at: url)
        throw error
    }
}

nonisolated private func elapsedTime(since start: UInt64) -> TimeInterval {
    TimeInterval(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
}

enum AudioPreprocessingError: LocalizedError, Equatable {
    case couldNotCreateRenderBuffer
    case renderFailed
    case noSpeechDetected

    var errorDescription: String? {
        switch self {
        case .couldNotCreateRenderBuffer:
            return "VoicePen could not create an audio preprocessing buffer."
        case .renderFailed:
            return "VoicePen could not preprocess the recording."
        case .noSpeechDetected:
            return "VoicePen did not detect speech in the recording."
        }
    }
}
