@preconcurrency import AVFoundation
import CoreMedia
import Foundation

@MainActor
final class AgentMedia {
    private let availability: () -> String?
    private let language: () -> String
    private let prepare: () async throws -> PreparedTranscription
    private var running = false

    convenience init(controller: AppController) {
        self.init(
            availability: {
                guard controller.settingsStore.agentAccessEnabled else { return "access_denied" }
                guard controller.dictationRuntimeState == .idle else { return "busy" }
                switch controller.appState {
                case .starting, .preparingModel, .downloadingModel, .meetingRecording, .meetingProcessing: return "busy"
                default: return controller.isModelInstalled ? nil : "model_missing"
                }
            },
            language: { TranscriptionLanguageResolver.resolve(controller.settingsStore.transcriptionLanguage) },
            prepare: {
                guard let transcriber = controller.mediaTranscriber else { throw AgentMediaError("unavailable") }
                return try await transcriber.prepareTranscription()
            })
    }

    init(
        availability: @escaping () -> String?,
        language: @escaping () -> String,
        prepare: @escaping () async throws -> PreparedTranscription
    ) {
        self.availability = availability
        self.language = language
        self.prepare = prepare
    }

    func handle(_ request: AgentRequest) async -> AgentResponse {
        let arguments = request.arguments
        guard request.operation == "transcribe", arguments.keys.allSatisfy({ ["path", "timestamps"].contains($0) }),
            let path = arguments["path"], path.hasPrefix("/"), !path.utf8.contains(0),
            let timestamps = Bool(arguments["timestamps"] ?? "false")
        else { return .failure("invalid_request") }
        guard !running else { return .failure("busy") }
        if let error = availability() { return .failure(error) }
        running = true
        defer { running = false }
        do {
            let input = AgentMediaInput()
            try await input.open(URL(fileURLWithPath: path))
            if let error = availability() { return .failure(error) }
            let selectedLanguage = language()
            let prepared = try await prepare()
            guard !timestamps || prepared.capabilities.timestamps else { return .failure("timestamps_unavailable") }

            var parts = [String]()
            var segments = [Segment]()
            while let chunk = try await input.next() {
                defer { try? FileManager.default.removeItem(at: chunk.url) }
                if let error = availability() { return .failure(error) }
                let result: TranscriptionClientResult
                do {
                    result = try await prepared.transcribe(
                        TranscriptionRequest(
                            audioURL: chunk.url, glossaryPrompt: "", language: selectedLanguage,
                            options: timestamps ? [.timestamps] : []))
                } catch TranscriptionError.emptyResult {
                    continue
                }
                guard !result.text.trimmed.isEmpty else { continue }
                parts.append(result.text.trimmed)
                if timestamps {
                    guard !result.segments.isEmpty else { return .failure("timestamps_unavailable") }
                    segments += result.segments.map {
                        Segment(text: $0.text, startTime: chunk.offset + $0.startTime, endTime: chunk.offset + $0.endTime)
                    }
                }
            }
            if let error = availability() { return .failure(error) }
            guard !parts.isEmpty else { return .failure("text_unavailable") }
            return .success(Transcript(text: parts.joined(separator: " "), segments: timestamps ? segments : nil))
        } catch let error as AgentMediaError {
            return .failure(error.code)
        } catch is CancellationError {
            return .failure("cancelled")
        } catch TranscriptionError.modelMissing {
            return .failure("model_missing")
        } catch {
            return .failure("transcription_failed")
        }
    }

    private nonisolated struct Transcript: Encodable {
        let text: String
        let segments: [Segment]?
    }

    private nonisolated struct Segment: Encodable {
        let text: String
        let startTime: Double
        let endTime: Double
    }
}

private nonisolated struct AgentMediaError: Error {
    let code: String
    init(_ code: String) { self.code = code }
}

private actor AgentMediaInput {
    private let rate = 16_000
    private var reader: AVAssetReader?
    private var output: AVAssetReaderAudioMixOutput?
    private var frames = 0

    func open(_ url: URL) async throws {
        let invalid = AgentMediaError("unsupported_media")
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .volumeIsLocalKey]) else {
            throw AgentMediaError("not_found")
        }
        guard values.isRegularFile == true, values.volumeIsLocal == true, let size = values.fileSize, size > 0 else { throw invalid }
        guard size <= 4 * 1024 * 1024 * 1024 else { throw AgentMediaError("media_too_large") }
        let asset = AVURLAsset(url: url, options: [AVURLAssetReferenceRestrictionsKey: AVAssetReferenceRestrictions.forbidAll.rawValue])
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
            let duration = try? await asset.load(.duration).seconds, duration.isFinite, duration > 0,
            let reader = try? AVAssetReader(asset: asset)
        else { throw invalid }
        guard duration <= VoicePenConfig.meetingMaximumRecordingDuration else { throw AgentMediaError("media_too_large") }
        let output = AVAssetReaderAudioMixOutput(
            audioTracks: [track],
            audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false
            ])
        guard reader.canAdd(output) else { throw invalid }
        reader.add(output)
        guard reader.startReading() else { throw invalid }
        self.reader = reader
        self.output = output
    }

    // Keep at most one short PCM window on disk and yield to foreground work between calls.
    func next() throws -> (url: URL, offset: Double)? {
        let invalid = AgentMediaError("unsupported_media")
        guard let reader, let output else { throw invalid }
        var samples = [Float]()
        while samples.count < 30 * rate {
            try Task.checkCancellation()
            guard let sample = output.copyNextSampleBuffer() else {
                guard reader.status == .completed else { throw invalid }
                break
            }
            guard let buffer = CMSampleBufferGetDataBuffer(sample) else { throw invalid }
            let bytes = CMBlockBufferGetDataLength(buffer)
            guard bytes > 0, bytes <= rate * 4 * 30, bytes.isMultiple(of: 4) else { throw invalid }
            let start = samples.count
            samples.append(contentsOf: repeatElement(0, count: bytes / 4))
            let status = samples.withUnsafeMutableBufferPointer {
                CMBlockBufferCopyDataBytes(buffer, atOffset: 0, dataLength: bytes, destination: $0.baseAddress!.advanced(by: start))
            }
            guard status == noErr else { throw invalid }
        }
        guard !samples.isEmpty else {
            if frames == 0 { throw invalid }
            return nil
        }
        let offset = Double(frames) / Double(rate)
        frames += samples.count
        guard Double(frames) / Double(rate) <= VoicePenConfig.meetingMaximumRecordingDuration else {
            throw AgentMediaError("media_too_large")
        }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("agent-\(UUID().uuidString).wav")
        do {
            try MonoPCM(samples: samples, sampleRate: Double(rate)).write(to: url)
            return (url, offset)
        } catch {
            try? FileManager.default.removeItem(at: url)
            throw AgentMediaError("unavailable")
        }
    }
}
