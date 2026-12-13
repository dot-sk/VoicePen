@preconcurrency import AVFoundation
import CRNNoise
import Foundation

nonisolated protocol MicrophoneDenoising: Sendable {
    func makeStream(sampleRate: Double) throws -> any MicrophoneDenoisingStream
}

nonisolated protocol MicrophoneDenoisingStream: AnyObject {
    func append(_ samples: [Float]) throws -> [Float]
    func finish() throws -> [Float]
}

nonisolated protocol RNNoiseFrameProcessing: AnyObject {
    var frameSize: Int { get }
    var latencyFrames: Int { get }
    func process(_ samples: [Float]) throws -> [Float]
}

nonisolated final class RNNoiseAudioDenoiser: MicrophoneDenoising, @unchecked Sendable {
    private static let modelResourceName = "rnnoise-model-v0.2"
    private let lock = NSLock()
    private let model: OpaquePointer

    init?(modelURL: URL?) {
        guard let modelURL,
            FileManager.default.fileExists(atPath: modelURL.path),
            let model = modelURL.path.withCString({ rnnoise_model_from_filename($0) })
        else { return nil }
        self.model = model
    }

    deinit {
        rnnoise_model_free(model)
    }

    func makeStream(sampleRate: Double) throws -> any MicrophoneDenoisingStream {
        lock.lock()
        let state = rnnoise_create(model)
        lock.unlock()
        guard let state else { throw RNNoiseAudioDenoiserError.couldNotCreateState }
        let processor = RNNoiseFrameProcessor(owner: self, state: state)
        return try RNNoiseMicrophoneStream(sampleRate: sampleRate, frameProcessor: processor)
    }

    static func bundledModelURL() -> URL? {
        #if SWIFT_PACKAGE
            modelURL(in: .module)
        #else
            modelURL(in: .main)
        #endif
    }

    static func modelURL(in bundle: Bundle) -> URL? {
        bundle.url(forResource: modelResourceName, withExtension: "bin")
            ?? bundle.url(forResource: modelResourceName, withExtension: "bin", subdirectory: "Resources")
    }
}

nonisolated private final class RNNoiseFrameProcessor: RNNoiseFrameProcessing {
    private let owner: RNNoiseAudioDenoiser
    private let state: OpaquePointer
    let frameSize = Int(rnnoise_get_frame_size())
    var latencyFrames: Int { frameSize * 2 }

    init(owner: RNNoiseAudioDenoiser, state: OpaquePointer) {
        self.owner = owner
        self.state = state
    }

    deinit {
        rnnoise_destroy(state)
    }

    func process(_ samples: [Float]) throws -> [Float] {
        guard frameSize > 0, samples.count == frameSize else {
            throw RNNoiseAudioDenoiserError.invalidFrameSize
        }
        let input = samples.map { $0 * 32_768 }
        var output = Array(repeating: Float.zero, count: frameSize)
        input.withUnsafeBufferPointer { inputBuffer in
            output.withUnsafeMutableBufferPointer { outputBuffer in
                _ = rnnoise_process_frame(state, outputBuffer.baseAddress!, inputBuffer.baseAddress!)
            }
        }
        for index in output.indices { output[index] /= 32_768 }
        guard output.allSatisfy(\.isFinite) else { throw RNNoiseAudioDenoiserError.invalidSamples }
        return output
    }
}

nonisolated final class RNNoiseMicrophoneStream: MicrophoneDenoisingStream {
    private let sampleRate: Double
    private let frameProcessor: any RNNoiseFrameProcessing
    private let inputResampler: MonoPCMStreamResampler
    private let outputResampler: MonoPCMStreamResampler
    private var frameInput: [Float] = []
    private var pendingOutput: [Float] = []
    private var latencyRemaining: Int
    private var inputSampleCount = 0
    private var outputSampleCount = 0
    private var isFinished = false
    private var conversionInNanoseconds: UInt64 = 0
    private var processingNanoseconds: UInt64 = 0
    private var conversionOutNanoseconds: UInt64 = 0

    init(sampleRate: Double, frameProcessor: any RNNoiseFrameProcessing) throws {
        guard sampleRate.isFinite, sampleRate > 0 else { throw RNNoiseAudioDenoiserError.invalidSampleRate }
        guard frameProcessor.frameSize > 0, frameProcessor.latencyFrames >= 0 else {
            throw RNNoiseAudioDenoiserError.invalidFrameSize
        }
        self.sampleRate = sampleRate
        self.frameProcessor = frameProcessor
        self.inputResampler = try MonoPCMStreamResampler(inputRate: sampleRate, outputRate: 48_000)
        self.outputResampler = try MonoPCMStreamResampler(inputRate: 48_000, outputRate: 16_000)
        self.latencyRemaining = frameProcessor.latencyFrames
    }

    func append(_ samples: [Float]) throws -> [Float] {
        guard !isFinished else { throw RNNoiseAudioDenoiserError.streamFinished }
        guard samples.allSatisfy(\.isFinite) else { throw RNNoiseAudioDenoiserError.invalidSamples }
        inputSampleCount += samples.count
        let start = DispatchTime.now().uptimeNanoseconds
        let input = try inputResampler.append(samples)
        conversionInNanoseconds += DispatchTime.now().uptimeNanoseconds - start
        try processAvailable(input)
        let available = max(0, pendingOutput.count - 32)
        let allowed = max(0, Int((Double(inputSampleCount) * 16_000 / sampleRate).rounded(.down)) - outputSampleCount)
        return takeOutput(min(available, allowed))
    }

    func finish() throws -> [Float] {
        guard !isFinished else { return [] }
        isFinished = true
        guard inputSampleCount > 0 else { return [] }
        let start = DispatchTime.now().uptimeNanoseconds
        let inputTail = try inputResampler.finish()
        conversionInNanoseconds += DispatchTime.now().uptimeNanoseconds - start
        try processAvailable(inputTail)
        if !frameInput.isEmpty {
            let padding = frameProcessor.frameSize - frameInput.count
            try processAvailable(Array(repeating: 0, count: padding))
        }
        let flushFrames = (frameProcessor.latencyFrames + frameProcessor.frameSize - 1) / frameProcessor.frameSize
        for _ in 0..<flushFrames {
            try processAvailable(Array(repeating: 0, count: frameProcessor.frameSize))
        }
        let outputStart = DispatchTime.now().uptimeNanoseconds
        pendingOutput += try outputResampler.finish()
        conversionOutNanoseconds += DispatchTime.now().uptimeNanoseconds - outputStart
        let remaining = Int((Double(inputSampleCount) * 16_000 / sampleRate).rounded()) - outputSampleCount
        guard remaining >= 0, pendingOutput.count >= remaining else {
            throw RNNoiseAudioDenoiserError.incompleteOutput
        }
        let result = takeOutput(remaining)
        pendingOutput.removeAll()
        AppLogger.info(
            String(
                format: "RNNoise timings: resample-in=%.3fs, rnnoise=%.3fs, resample-out=%.3fs, input-frames=%d, output-frames=%d",
                Double(conversionInNanoseconds) / 1_000_000_000,
                Double(processingNanoseconds) / 1_000_000_000,
                Double(conversionOutNanoseconds) / 1_000_000_000,
                inputSampleCount,
                outputSampleCount
            ))
        return result
    }

    private func processAvailable(_ samples: [Float]) throws {
        frameInput += samples
        var offset = 0
        while frameInput.count - offset >= frameProcessor.frameSize {
            let frame = Array(frameInput[offset..<(offset + frameProcessor.frameSize)])
            offset += frameProcessor.frameSize
            let start = DispatchTime.now().uptimeNanoseconds
            let processed = try frameProcessor.process(frame)
            processingNanoseconds += DispatchTime.now().uptimeNanoseconds - start
            guard processed.count == frameProcessor.frameSize, processed.allSatisfy(\.isFinite) else {
                throw RNNoiseAudioDenoiserError.invalidSamples
            }
            // Analysis overlap and the bundled model's lookahead each delay one frame.
            let discarded = min(latencyRemaining, processed.count)
            latencyRemaining -= discarded
            let outputStart = DispatchTime.now().uptimeNanoseconds
            pendingOutput += try outputResampler.append(Array(processed.dropFirst(discarded)))
            conversionOutNanoseconds += DispatchTime.now().uptimeNanoseconds - outputStart
        }
        frameInput.removeFirst(offset)
    }

    private func takeOutput(_ count: Int) -> [Float] {
        let output = Array(pendingOutput.prefix(count))
        pendingOutput.removeFirst(count)
        outputSampleCount += count
        return output
    }
}

nonisolated private final class MonoPCMStreamResampler {
    private let inputRate: Double
    private let converter: PCMStreamConverter
    private let blockSize: Int
    private var pending: [Float] = []

    init(inputRate: Double, outputRate: Double) throws {
        guard let inputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: inputRate, channels: 1, interleaved: false),
            let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: outputRate, channels: 1, interleaved: false)
        else { throw RNNoiseAudioDenoiserError.invalidSampleRate }
        self.inputRate = inputRate
        self.blockSize = max(1, Int((inputRate / 100).rounded()))
        self.converter = try PCMStreamConverter(inputFormat: inputFormat, outputFormat: outputFormat)
    }

    func append(_ samples: [Float]) throws -> [Float] {
        pending += samples
        var output: [Float] = []
        var offset = 0
        while pending.count - offset >= blockSize {
            let input = Array(pending[offset..<(offset + blockSize)])
            output += try convert(input)
            offset += blockSize
        }
        pending.removeFirst(offset)
        return output
    }

    func finish() throws -> [Float] {
        var result: [Float] = []
        if !pending.isEmpty {
            result += try convert(pending)
            pending.removeAll()
        }
        if let tail = try converter.finish() { result += try MonoPCM(buffer: tail).samples }
        return result
    }

    private func convert(_ samples: [Float]) throws -> [Float] {
        let buffer = try MonoPCM(samples: samples, sampleRate: inputRate).makeBuffer()
        return try MonoPCM(buffer: converter.convert(buffer)).samples
    }
}

nonisolated private enum RNNoiseAudioDenoiserError: LocalizedError {
    case invalidSampleRate
    case couldNotCreateState
    case invalidFrameSize
    case invalidSamples
    case incompleteOutput
    case streamFinished

    var errorDescription: String? {
        switch self {
        case .invalidSampleRate: return "RNNoise received an invalid sample rate."
        case .couldNotCreateState: return "RNNoise could not create a processing state."
        case .invalidFrameSize: return "RNNoise returned an invalid frame size."
        case .invalidSamples: return "RNNoise received or produced invalid samples."
        case .incompleteOutput: return "RNNoise output does not cover the captured duration."
        case .streamFinished: return "RNNoise stream has already finished."
        }
    }
}
