@preconcurrency import AVFoundation
import Foundation

protocol MeetingAudioChunker: AnyObject {
    func master(
        _ chunks: [MeetingAudioChunk],
        duration: TimeInterval
    ) async throws -> MeetingAudioChunkingResult
}

nonisolated struct MeetingAudioChunkingResult: Equatable, Sendable {
    var chunks: [MeetingAudioChunk]
    var temporaryURLs: [URL]
    var sourceSpans: [MeetingAudioSourceSpan] = []
}

nonisolated struct MeetingAudioSourceSpan: Equatable, Sendable {
    var chunkURL: URL
    var source: MeetingSourceKind
    var sourceURL: URL
    var sourceStartOffset: TimeInterval
    var streamedEnergy: [Double]?
    var startOffset: TimeInterval
    var duration: TimeInterval
}

nonisolated enum MeetingAudioMasteringMode: Equatable, Sendable {
    case transcription
    case rawMix
}

final class AVFoundationMeetingAudioChunker: MeetingAudioChunker {
    private let outputDirectory: URL
    private let audioFileIO: MeetingAudioFileIO
    private let mode: MeetingAudioMasteringMode

    init(
        outputDirectory: URL,
        audioFileIO: MeetingAudioFileIO = AVFoundationMeetingAudioFileIO(),
        mode: MeetingAudioMasteringMode = .transcription
    ) {
        self.outputDirectory = outputDirectory
        self.audioFileIO = audioFileIO
        self.mode = mode
    }

    func master(
        _ chunks: [MeetingAudioChunk],
        duration: TimeInterval
    ) async throws -> MeetingAudioChunkingResult {
        let outputDirectory = outputDirectory
        let audioFileIO = audioFileIO
        let mode = mode
        return try await Task.detached(priority: .userInitiated) {
            try masterChunks(
                chunks,
                duration: duration,
                outputDirectory: outputDirectory,
                fileManager: .default,
                audioFileIO: audioFileIO,
                mode: mode
            )
        }.value
    }
}

final class PassthroughMeetingAudioChunker: MeetingAudioChunker {
    func master(
        _ chunks: [MeetingAudioChunk],
        duration: TimeInterval
    ) async throws -> MeetingAudioChunkingResult {
        guard
            let first = chunks.sorted(by: { lhs, rhs in
                if lhs.startOffset != rhs.startOffset {
                    return lhs.startOffset < rhs.startOffset
                }
                return lhs.source == .microphone && rhs.source == .systemAudio
            }).first
        else {
            return MeetingAudioChunkingResult(chunks: [], temporaryURLs: [], sourceSpans: [])
        }
        let master = MeetingAudioChunk(
            url: first.url,
            source: first.source,
            startOffset: 0,
            duration: duration
        )
        return MeetingAudioChunkingResult(
            chunks: [master],
            temporaryURLs: [],
            sourceSpans: chunks.map { chunk in
                MeetingAudioSourceSpan(
                    chunkURL: master.url,
                    source: chunk.source,
                    sourceURL: chunk.url,
                    sourceStartOffset: chunk.startOffset,
                    startOffset: chunk.startOffset,
                    duration: chunk.duration
                )
            }
        )
    }
}

nonisolated private func masterChunks(
    _ chunks: [MeetingAudioChunk],
    duration: TimeInterval,
    outputDirectory: URL,
    fileManager: FileManager,
    audioFileIO: MeetingAudioFileIO,
    mode: MeetingAudioMasteringMode
) throws -> MeetingAudioChunkingResult {
    guard duration > 0 else {
        return MeetingAudioChunkingResult(chunks: [], temporaryURLs: [], sourceSpans: [])
    }
    try fileManager.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

    let originalReadableChunks = try chunks.compactMap { chunk -> MeetingAudioChunk? in
        guard let readableDuration = try audioFileIO.readableDuration(for: chunk), readableDuration > 0 else {
            if mode == .rawMix {
                throw MeetingRecordingError.noCapturedAudio
            }
            return nil
        }
        return MeetingAudioChunk(
            url: chunk.url,
            source: chunk.source,
            startOffset: chunk.startOffset,
            duration: min(chunk.duration, readableDuration)
        )
    }
    guard !originalReadableChunks.isEmpty else {
        return MeetingAudioChunkingResult(chunks: [], temporaryURLs: [], sourceSpans: [])
    }

    let readableChunks = originalReadableChunks

    let sourceGains =
        mode == .rawMix
        ? [:]
        : try MeetingSourceLevelNormalizer.gains(
            for: readableChunks,
            audioFileIO: audioFileIO
        )
    let masterScale =
        mode == .rawMix
        ? Float(1)
        : try consistentMasterScale(
            chunks: readableChunks,
            duration: duration,
            gains: sourceGains,
            audioFileIO: audioFileIO
        )
    let outputURL =
        outputDirectory
        .appendingPathComponent("voicepen-meeting-\(mode == .rawMix ? "raw-mix" : "master")-\(UUID().uuidString)")
        .appendingPathExtension("wav")
    let processingFormat = try audioFileIO.processingFormat()
    let writer = try ExtendedAudioFileWriter(
        outputURL: outputURL,
        clientFormat: processingFormat,
        fileFormat: audioFileIO.storageFormat(),
        writeMode: .synchronous
    )

    do {
        var blockStart: TimeInterval = 0
        while blockStart < duration {
            let blockDuration = min(MeetingSourceLevelNormalizer.blockDuration, duration - blockStart)
            var samples =
                try mode == .rawMix
                ? rawMixedSamples(
                    chunks: readableChunks,
                    startOffset: blockStart,
                    duration: blockDuration,
                    audioFileIO: audioFileIO
                )
                : masteredSamples(
                    chunks: readableChunks,
                    startOffset: blockStart,
                    duration: blockDuration,
                    gains: sourceGains,
                    audioFileIO: audioFileIO
                )
            if !samples.isEmpty {
                applyScale(masterScale, to: &samples)
                try writer.write(try pcmBuffer(samples: samples, format: processingFormat))
            }
            blockStart += blockDuration
        }
        try writer.close()
    } catch {
        try? writer.close()
        try? fileManager.removeItem(at: outputURL)
        throw error
    }

    let probe = MeetingAudioChunk(url: outputURL, source: .microphone, startOffset: 0, duration: duration)
    guard let masteredDuration = try audioFileIO.readableDuration(for: probe), masteredDuration > 0 else {
        try? fileManager.removeItem(at: outputURL)
        return MeetingAudioChunkingResult(chunks: [], temporaryURLs: [], sourceSpans: [])
    }
    let master = MeetingAudioChunk(
        url: outputURL,
        source: readableChunks.contains { $0.source == .microphone } ? .microphone : .systemAudio,
        startOffset: 0,
        duration: min(duration, masteredDuration)
    )
    let sourceSpans = originalReadableChunks.map { chunk in
        MeetingAudioSourceSpan(
            chunkURL: outputURL,
            source: chunk.source,
            sourceURL: chunk.url,
            sourceStartOffset: chunk.startOffset,
            startOffset: chunk.startOffset,
            duration: chunk.duration
        )
    }
    return MeetingAudioChunkingResult(
        chunks: [master],
        temporaryURLs: [outputURL],
        sourceSpans: sourceSpans
    )
}

nonisolated enum MeetingSourceLevelNormalizer {
    static let blockDuration: TimeInterval = 30
    private static let analysisFrameDuration: TimeInterval = 0.1
    private static let targetRMS = pow(10, -20.0 / 20.0)
    private static let minimumGain = pow(10, -12.0 / 20.0)
    private static let maximumGain = pow(10, 18.0 / 20.0)

    static func gain(referenceRMS: Double) -> Float {
        Float(min(maximumGain, max(minimumGain, targetRMS / referenceRMS)))
    }

    static func gains(
        for chunks: [MeetingAudioChunk],
        audioFileIO: MeetingAudioFileIO
    ) throws -> [MeetingSourceKind: Float] {
        var levelsBySource: [MeetingSourceKind: [Double]] = [:]
        let frameCount = max(1, Int((analysisFrameDuration * audioFileIO.sampleRate).rounded()))

        for chunk in chunks {
            var offset = chunk.startOffset
            let endOffset = chunk.startOffset + chunk.duration
            while offset < endOffset {
                let duration = min(blockDuration, endOffset - offset)
                let window = MeetingAudioChunk(
                    url: chunk.url,
                    source: chunk.source,
                    startOffset: offset,
                    duration: duration
                )
                if let sampleWindow = try audioFileIO.readMonoSampleWindow(window, in: chunk) {
                    var frameStart = 0
                    while frameStart < sampleWindow.samples.count {
                        let frameEnd = min(sampleWindow.samples.count, frameStart + frameCount)
                        let frame = sampleWindow.samples[frameStart..<frameEnd]
                        let meanSquare =
                            frame.reduce(0.0) { partial, sample in
                                partial + Double(sample * sample)
                            } / Double(frame.count)
                        levelsBySource[chunk.source, default: []].append(sqrt(meanSquare))
                        frameStart = frameEnd
                    }
                }
                offset += duration
            }
        }

        return Dictionary(
            uniqueKeysWithValues: Set(chunks.map(\.source)).map { source in
                let usefulLevels = (levelsBySource[source] ?? [])
                    .filter { $0 > 0.000_1 }
                    .sorted()
                guard !usefulLevels.isEmpty else { return (source, Float(1)) }
                let index = min(usefulLevels.count - 1, Int(Double(usefulLevels.count - 1) * 0.9))
                let referenceRMS = usefulLevels[index]
                return (source, gain(referenceRMS: referenceRMS))
            })
    }
}

nonisolated private func masteredSamples(
    chunks: [MeetingAudioChunk],
    startOffset: TimeInterval,
    duration: TimeInterval,
    gains: [MeetingSourceKind: Float],
    audioFileIO: MeetingAudioFileIO
) throws -> [Float] {
    let frameCount = max(1, Int((duration * audioFileIO.sampleRate).rounded()))
    var output = [Float](repeating: 0, count: frameCount)
    let blockEnd = startOffset + duration

    for chunk in chunks {
        let overlapStart = max(startOffset, chunk.startOffset)
        let overlapEnd = min(blockEnd, chunk.startOffset + chunk.duration)
        guard overlapEnd > overlapStart else { continue }
        let window = MeetingAudioChunk(
            url: chunk.url,
            source: chunk.source,
            startOffset: overlapStart,
            duration: overlapEnd - overlapStart
        )
        guard let sampleWindow = try audioFileIO.readMonoSampleWindow(window, in: chunk) else { continue }
        let destinationOffset = max(0, Int(((overlapStart - startOffset) * audioFileIO.sampleRate).rounded()))
        let count = min(sampleWindow.samples.count, output.count - destinationOffset)
        guard count > 0 else { continue }
        let gain = gains[chunk.source] ?? 1
        for index in 0..<count {
            output[destinationOffset + index] += sampleWindow.samples[index] * gain
        }
    }

    return output
}

nonisolated private func rawMixedSamples(
    chunks: [MeetingAudioChunk],
    startOffset: TimeInterval,
    duration: TimeInterval,
    audioFileIO: MeetingAudioFileIO
) throws -> [Float] {
    let frameCount = max(1, Int((duration * audioFileIO.sampleRate).rounded()))
    var output = [Float](repeating: 0, count: frameCount)
    let blockEnd = startOffset + duration

    for chunk in chunks {
        let overlapStart = max(startOffset, chunk.startOffset)
        let overlapEnd = min(blockEnd, chunk.startOffset + chunk.duration)
        guard overlapEnd > overlapStart else { continue }
        let window = MeetingAudioChunk(
            url: chunk.url,
            source: chunk.source,
            startOffset: overlapStart,
            duration: overlapEnd - overlapStart
        )
        guard let sampleWindow = try audioFileIO.readMonoSampleWindow(window, in: chunk) else {
            throw MeetingRecordingError.noCapturedAudio
        }
        let destinationOffset = max(0, Int(((overlapStart - startOffset) * audioFileIO.sampleRate).rounded()))
        let count = min(sampleWindow.samples.count, output.count - destinationOffset)
        guard count > 0 else { continue }
        for index in 0..<count {
            let outputIndex = destinationOffset + index
            output[outputIndex] += sampleWindow.samples[index]
        }
    }

    for index in output.indices {
        output[index] = min(max(output[index], -1), 1)
    }
    return output
}

nonisolated private func consistentMasterScale(
    chunks: [MeetingAudioChunk],
    duration: TimeInterval,
    gains: [MeetingSourceKind: Float],
    audioFileIO: MeetingAudioFileIO
) throws -> Float {
    let headroom: Float = 0.8
    var peak: Float = 0
    var blockStart: TimeInterval = 0
    while blockStart < duration {
        let blockDuration = min(MeetingSourceLevelNormalizer.blockDuration, duration - blockStart)
        let samples = try masteredSamples(
            chunks: chunks,
            startOffset: blockStart,
            duration: blockDuration,
            gains: gains,
            audioFileIO: audioFileIO
        )
        peak = samples.reduce(peak) { max($0, abs($1)) }
        blockStart += blockDuration
    }

    let scaledPeak = peak * headroom
    return scaledPeak > 0.95 ? headroom * 0.95 / scaledPeak : headroom
}

nonisolated private func applyScale(_ scale: Float, to samples: inout [Float]) {
    for index in samples.indices {
        samples[index] *= scale
    }
}

nonisolated private func pcmBuffer(samples: [Float], format: AVAudioFormat) throws -> AVAudioPCMBuffer {
    guard
        let buffer = AVAudioPCMBuffer(
            pcmFormat: format,
            frameCapacity: AVAudioFrameCount(samples.count)
        ), let channel = buffer.floatChannelData?[0]
    else {
        throw MeetingRecordingError.captureFailed("Meeting master buffer is unavailable.")
    }
    buffer.frameLength = AVAudioFrameCount(samples.count)
    samples.withUnsafeBufferPointer { source in
        guard let baseAddress = source.baseAddress else { return }
        channel.update(from: baseAddress, count: samples.count)
    }
    return buffer
}

// The profile must stay fixed for the whole replay. A profile inferred from a prefix
// cannot be trusted until compared with the completed recording.
nonisolated struct IncrementalMeetingMixer {
    enum Failure: Error { case coverage, overflow, invalidAudio }

    private let gains: [MeetingSourceKind: Float]
    private let scale: Float
    private let capacity: Int
    private var reserve: Int
    private var watermarks: [MeetingSourceKind: Int]
    private var pending: [Float]
    private var system: [Float]
    private var leveler: MeetingStreamingLeveler?
    private(set) var committed = 0
    private(set) var highWaterMark = 0

    init(gains: [MeetingSourceKind: Float], scale: Float, capacity: Int = 32_000, leveler: MeetingStreamingLeveler? = nil, reserve: Int = 0) throws {
        self.reserve = reserve
        self.leveler = leveler
        guard !gains.isEmpty, gains.values.allSatisfy({ $0.isFinite && $0 > 0 }),
            scale.isFinite, scale > 0, capacity > reserve, reserve >= 0
        else { throw Failure.invalidAudio }
        self.gains = gains
        self.scale = scale
        self.capacity = capacity
        pending = Array(repeating: 0, count: capacity)
        system = Array(repeating: 0, count: capacity)
        watermarks = gains.mapValues { _ in 0 }
    }

    mutating func append(
        _ samples: [Float], source: MeetingSourceKind, at offset: Int,
        emit: ([Float]) throws -> Void
    ) throws {
        guard let gain = gains[source], watermarks[source] == offset else { throw Failure.coverage }
        guard samples.count <= capacity - (offset - committed) else { throw Failure.overflow }
        guard samples.allSatisfy(\.isFinite) else { throw Failure.invalidAudio }
        for (index, value) in samples.enumerated() {
            let slot = (offset + index) % capacity
            if source == .systemAudio { system[slot] = value * gain } else { pending[slot] = value * gain }
        }
        let end = offset + samples.count
        highWaterMark = max(highWaterMark, end - committed)
        watermarks[source] = end
        try drain(emit)
    }

    mutating func silence(
        _ range: Range<Int>, source: MeetingSourceKind, emit: ([Float]) throws -> Void
    ) throws {
        guard watermarks[source] == range.lowerBound else { throw Failure.coverage }
        guard range.upperBound - committed <= capacity else { throw Failure.overflow }
        highWaterMark = max(highWaterMark, range.upperBound - committed)
        watermarks[source] = range.upperBound
        try drain(emit)
    }

    func verifyCoverage(sampleCount: Int) throws {
        guard sampleCount > 0, committed == sampleCount, watermarks.values.allSatisfy({ $0 == sampleCount })
        else { throw Failure.coverage }
    }

    // Stop can fall inside the last callback. Only trim samples still held in the ring.
    mutating func finish(at count: Int, emit: ([Float]) throws -> Void) throws {
        guard count >= committed, watermarks.values.allSatisfy({ $0 >= count }) else { throw Failure.coverage }
        watermarks = watermarks.mapValues { _ in count }
        reserve = 0
        try drain(emit)
        try verifyCoverage(sampleCount: count)
    }

    private mutating func drain(_ emit: ([Float]) throws -> Void) throws {
        guard let common = watermarks.values.min() else { return }
        let limit = common - reserve
        while committed < limit {
            let count = min(limit - committed, 5_120)
            var microphone: [Float] = []
            var remote: [Float] = []
            microphone.reserveCapacity(count)
            remote.reserveCapacity(count)
            for index in committed..<(committed + count) {
                let slot = index % capacity
                microphone.append(pending[slot])
                remote.append(system[slot])
                pending[slot] = 0
                system[slot] = 0
            }
            let packet =
                leveler?.process(microphone: microphone, systemAudio: remote)
                ?? zip(microphone, remote).map { ($0 + $1) * scale }
            guard packet.count == count, packet.allSatisfy({ $0.isFinite && abs($0) <= 1 }) else { throw Failure.invalidAudio }
            try emit(packet)
            committed += count
        }
    }
}
