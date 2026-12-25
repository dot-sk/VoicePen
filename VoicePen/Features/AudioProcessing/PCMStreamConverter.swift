@preconcurrency import AVFoundation
import Foundation

nonisolated enum PCMStreamConverterError: LocalizedError {
    case conversionFailed

    var errorDescription: String? {
        "PCM conversion failed."
    }
}

/// Keeps one AVAudioConverter alive for an entire capture stream so resampler
/// state is preserved across Core Audio callback boundaries.
nonisolated final class PCMStreamConverter: @unchecked Sendable {
    let inputFormat: AVAudioFormat
    let outputFormat: AVAudioFormat

    private let converter: AVAudioConverter?
    private var inputBuffer: AVAudioPCMBuffer?
    private var inputFrameOffset: AVAudioFrameCount = 0
    private var scratchBuffer: AVAudioPCMBuffer?
    private var inputCopyFailed = false
    private var isFinished = false
    private var inputFrameCount: UInt64 = 0
    private var outputFrameCount: UInt64 = 0

    init(inputFormat: AVAudioFormat, outputFormat: AVAudioFormat) throws {
        let converter = inputFormat.matches(outputFormat) ? nil : AVAudioConverter(from: inputFormat, to: outputFormat)
        guard inputFormat.matches(outputFormat) || converter != nil else {
            throw PCMStreamConverterError.conversionFailed
        }
        converter?.primeMethod = .none
        self.inputFormat = inputFormat
        self.outputFormat = outputFormat
        self.converter = converter
    }

    func convert(_ buffer: AVAudioPCMBuffer) throws -> AVAudioPCMBuffer {
        guard !isFinished else { throw PCMStreamConverterError.conversionFailed }
        if buffer.format.matches(outputFormat), let copy = buffer.copyPCMFrames() {
            inputFrameCount += UInt64(buffer.frameLength)
            outputFrameCount += UInt64(copy.frameLength)
            return copy
        }
        guard let converter,
            buffer.format.matches(inputFormat),
            let outputBuffer = AVAudioPCMBuffer(
                pcmFormat: outputFormat,
                frameCapacity: outputFrameCapacity(for: buffer.frameLength)
            )
        else {
            throw PCMStreamConverterError.conversionFailed
        }

        inputBuffer = buffer
        inputFrameOffset = 0
        inputCopyFailed = false
        defer { inputBuffer = nil }

        var conversionError: NSError?
        let status = converter.convert(to: outputBuffer, error: &conversionError) { [self] packetCount, inputStatus in
            nextInputBuffer(packetCount: packetCount, inputStatus: inputStatus)
        }

        guard !inputCopyFailed, conversionError == nil,
            status == .haveData || status == .inputRanDry
        else {
            throw PCMStreamConverterError.conversionFailed
        }
        inputFrameCount += UInt64(inputFrameOffset)
        outputFrameCount += UInt64(outputBuffer.frameLength)
        return outputBuffer
    }

    func finish() throws -> AVAudioPCMBuffer? {
        guard !isFinished else { return nil }
        isFinished = true
        guard let converter else { return nil }
        let expectedFrames = UInt64((Double(inputFrameCount) * outputFormat.sampleRate / inputFormat.sampleRate).rounded())
        guard expectedFrames > outputFrameCount else { return nil }
        let remainingFrames = expectedFrames - outputFrameCount

        var buffers: [AVAudioPCMBuffer] = []
        var frameCount: AVAudioFrameCount = 0
        while true {
            guard let buffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: 4_096) else {
                throw PCMStreamConverterError.conversionFailed
            }
            var error: NSError?
            let status = converter.convert(to: buffer, error: &error) { _, inputStatus in
                inputStatus.pointee = .endOfStream
                return nil
            }
            guard error == nil, status != .error else {
                throw PCMStreamConverterError.conversionFailed
            }
            buffer.frameLength = AVAudioFrameCount(min(UInt64(buffer.frameLength), remainingFrames - UInt64(frameCount)))
            if buffer.frameLength > 0 {
                buffers.append(buffer)
                frameCount += buffer.frameLength
            }
            if status == .endOfStream || buffer.frameLength == 0 || UInt64(frameCount) == remainingFrames { break }
        }
        guard frameCount > 0 else { return nil }
        guard let result = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: frameCount) else {
            throw PCMStreamConverterError.conversionFailed
        }
        result.frameLength = frameCount
        outputFrameCount += UInt64(frameCount)
        let destination = UnsafeMutableAudioBufferListPointer(result.mutableAudioBufferList)
        let bytesPerFrame = Int(outputFormat.streamDescription.pointee.mBytesPerFrame)
        var offset = 0
        for buffer in buffers {
            let source = UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList)
            guard destination.count == source.count else {
                throw PCMStreamConverterError.conversionFailed
            }
            let byteCount = Int(buffer.frameLength) * bytesPerFrame
            for index in source.indices {
                guard let sourceData = source[index].mData, let destinationData = destination[index].mData else {
                    throw PCMStreamConverterError.conversionFailed
                }
                memcpy(destinationData.advanced(by: offset), sourceData, byteCount)
            }
            offset += byteCount
        }
        return result
    }

    private func outputFrameCapacity(for inputFrameCount: AVAudioFrameCount) -> AVAudioFrameCount {
        let ratio = outputFormat.sampleRate / inputFormat.sampleRate
        return max(1, AVAudioFrameCount((Double(inputFrameCount) * ratio).rounded(.up)) + 32)
    }

    private func nextInputBuffer(
        packetCount: AVAudioPacketCount,
        inputStatus: UnsafeMutablePointer<AVAudioConverterInputStatus>
    ) -> AVAudioBuffer? {
        guard let inputBuffer, inputFrameOffset < inputBuffer.frameLength else {
            inputStatus.pointee = .noDataNow
            return nil
        }

        let framesPerPacket = max(1, inputFormat.streamDescription.pointee.mFramesPerPacket)
        let requestedFrames = max(1, AVAudioFrameCount(packetCount) * framesPerPacket)
        let frameCount = min(requestedFrames, inputBuffer.frameLength - inputFrameOffset)
        if (scratchBuffer?.frameCapacity ?? 0) < frameCount {
            scratchBuffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: frameCount)
        }
        guard let scratchBuffer, copyFrames(from: inputBuffer, count: frameCount, into: scratchBuffer) else {
            inputCopyFailed = true
            inputStatus.pointee = .noDataNow
            return nil
        }

        inputFrameOffset += frameCount
        inputStatus.pointee = .haveData
        return scratchBuffer
    }

    private func copyFrames(
        from source: AVAudioPCMBuffer,
        count: AVAudioFrameCount,
        into destination: AVAudioPCMBuffer
    ) -> Bool {
        destination.frameLength = count
        let bytesPerFrame = Int(inputFormat.streamDescription.pointee.mBytesPerFrame)
        let byteOffset = Int(inputFrameOffset) * bytesPerFrame
        let byteCount = Int(count) * bytesPerFrame
        let sourceBuffers = UnsafeMutableAudioBufferListPointer(source.mutableAudioBufferList)
        let destinationBuffers = UnsafeMutableAudioBufferListPointer(destination.mutableAudioBufferList)
        guard bytesPerFrame > 0, sourceBuffers.count == destinationBuffers.count else { return false }

        for index in sourceBuffers.indices {
            guard let sourceData = sourceBuffers[index].mData,
                let destinationData = destinationBuffers[index].mData,
                byteOffset + byteCount <= Int(sourceBuffers[index].mDataByteSize),
                byteCount <= Int(destinationBuffers[index].mDataByteSize)
            else {
                return false
            }
            memcpy(destinationData, sourceData.advanced(by: byteOffset), byteCount)
        }
        return true
    }
}

extension AVAudioPCMBuffer {
    nonisolated func copyPCMFrames() -> AVAudioPCMBuffer? {
        guard let copy = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameLength) else { return nil }
        copy.frameLength = frameLength
        let sourceBuffers = UnsafeMutableAudioBufferListPointer(mutableAudioBufferList)
        let destinationBuffers = UnsafeMutableAudioBufferListPointer(copy.mutableAudioBufferList)
        guard sourceBuffers.count == destinationBuffers.count else { return nil }
        for index in sourceBuffers.indices {
            guard let sourceData = sourceBuffers[index].mData,
                let destinationData = destinationBuffers[index].mData
            else { return nil }
            let byteCount = Int(sourceBuffers[index].mDataByteSize)
            guard byteCount <= Int(destinationBuffers[index].mDataByteSize) else { return nil }
            memcpy(destinationData, sourceData, byteCount)
            destinationBuffers[index].mDataByteSize = sourceBuffers[index].mDataByteSize
        }
        return copy
    }
}
