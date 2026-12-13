import Foundation

nonisolated enum MeetingRecordingStatus: String, CaseIterable, Codable, Equatable, Sendable {
    case completed
    case partial
    case failed

    var title: String {
        switch self {
        case .completed:
            return "Completed"
        case .partial:
            return "Partial Transcript"
        case .failed:
            return "Failed"
        }
    }
}

nonisolated struct MeetingSourceFlags: Codable, Equatable, Sendable {
    var microphoneCaptured: Bool
    var systemAudioCaptured: Bool
    var partial: Bool

    init(
        microphoneCaptured: Bool = false,
        systemAudioCaptured: Bool = false,
        partial: Bool = false
    ) {
        self.microphoneCaptured = microphoneCaptured
        self.systemAudioCaptured = systemAudioCaptured
        self.partial = partial
    }
}

nonisolated struct MeetingPipelineTimings: Codable, Equatable, Sendable {
    var recording: TimeInterval?
    var preprocessing: TimeInterval?
    var transcription: TimeInterval?
    var diarization: TimeInterval?

    init(
        recording: TimeInterval? = nil,
        preprocessing: TimeInterval? = nil,
        transcription: TimeInterval? = nil,
        diarization: TimeInterval? = nil
    ) {
        self.recording = recording
        self.preprocessing = preprocessing
        self.transcription = transcription
        self.diarization = diarization
    }
}

nonisolated enum MeetingProcessingStage: Equatable, Sendable {
    case transcribing
    case labelingSpeakers
    case finishing
}

nonisolated struct MeetingProcessingProgress: Equatable, Sendable {
    var completedChunks: Int
    var totalChunks: Int
    var stage: MeetingProcessingStage
    private var aggregateFraction: Double?

    init(
        completedChunks: Int,
        totalChunks: Int,
        stage: MeetingProcessingStage = .transcribing,
        fraction: Double? = nil
    ) {
        self.totalChunks = max(0, totalChunks)
        self.completedChunks = min(max(0, completedChunks), self.totalChunks)
        self.stage = stage
        aggregateFraction = fraction.map(Self.clampedFraction)
    }

    var fraction: Double {
        if let aggregateFraction {
            return aggregateFraction
        }
        guard totalChunks > 0 else { return 0 }
        return Double(completedChunks) / Double(totalChunks)
    }

    var percent: Int {
        Int((fraction * 100).rounded())
    }

    static func == (lhs: MeetingProcessingProgress, rhs: MeetingProcessingProgress) -> Bool {
        lhs.completedChunks == rhs.completedChunks
            && lhs.totalChunks == rhs.totalChunks
            && lhs.stage == rhs.stage
            && abs(lhs.fraction - rhs.fraction) < 0.000_001
    }

    private static func clampedFraction(_ fraction: Double) -> Double {
        guard fraction.isFinite else { return 0 }
        return min(1, max(0, fraction))
    }
}

nonisolated struct MeetingRecoveryAudioManifest: Codable, Equatable, Sendable {
    var createdAt: Date
    var expiresAt: Date
    var duration: TimeInterval
    var sourceFlags: MeetingSourceFlags
    var chunks: [MeetingAudioChunk]

    init(
        createdAt: Date,
        expiresAt: Date,
        duration: TimeInterval,
        sourceFlags: MeetingSourceFlags,
        chunks: [MeetingAudioChunk]
    ) {
        self.createdAt = createdAt
        self.expiresAt = expiresAt
        self.duration = duration
        self.sourceFlags = sourceFlags
        self.chunks = chunks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        expiresAt = try container.decode(Date.self, forKey: .expiresAt)
        duration = try container.decode(TimeInterval.self, forKey: .duration)
        sourceFlags = try container.decode(MeetingSourceFlags.self, forKey: .sourceFlags)
        chunks = try container.decode([MeetingAudioChunk].self, forKey: .chunks)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(expiresAt, forKey: .expiresAt)
        try container.encode(duration, forKey: .duration)
        try container.encode(sourceFlags, forKey: .sourceFlags)
        try container.encode(chunks, forKey: .chunks)
    }

    private enum CodingKeys: String, CodingKey {
        case createdAt
        case expiresAt
        case duration
        case sourceFlags
        case chunks
    }

    func isExpired(at date: Date) -> Bool {
        date >= expiresAt
    }

    func hasAvailableAudio(fileManager: FileManager = .default) -> Bool {
        !chunks.isEmpty && chunks.allSatisfy { fileManager.fileExists(atPath: $0.url.path) }
    }

    func isAvailableForRetry(at date: Date = Date(), fileManager: FileManager = .default) -> Bool {
        !isExpired(at: date) && hasAvailableAudio(fileManager: fileManager)
    }

    func refreshingRetention(createdAt: Date, retentionDuration: TimeInterval) -> MeetingRecoveryAudioManifest {
        MeetingRecoveryAudioManifest(
            createdAt: createdAt,
            expiresAt: createdAt.addingTimeInterval(retentionDuration),
            duration: duration,
            sourceFlags: sourceFlags,
            chunks: chunks
        )
    }
}

nonisolated struct MeetingHistoryEntry: Codable, Identifiable, Equatable, Sendable {
    var id: UUID
    var createdAt: Date
    var duration: TimeInterval
    var transcriptText: String
    var status: MeetingRecordingStatus
    var sourceFlags: MeetingSourceFlags
    var errorMessage: String?
    var timings: MeetingPipelineTimings?
    var modelMetadata: VoiceTranscriptionModelMetadata?
    var recognizedWordCount: Int?
    var speakerCount: Int?
    var recoveryAudio: MeetingRecoveryAudioManifest?
    var isTextPayloadEvicted: Bool = false
    var archivedAudioURLs: [URL] = []

    init(
        id: UUID,
        createdAt: Date,
        duration: TimeInterval,
        transcriptText: String,
        status: MeetingRecordingStatus,
        sourceFlags: MeetingSourceFlags,
        errorMessage: String?,
        timings: MeetingPipelineTimings?,
        modelMetadata: VoiceTranscriptionModelMetadata?,
        recognizedWordCount: Int? = nil,
        speakerCount: Int? = nil,
        recoveryAudio: MeetingRecoveryAudioManifest? = nil,
        isTextPayloadEvicted: Bool = false,
        archivedAudioURLs: [URL] = []
    ) {
        self.id = id
        self.createdAt = createdAt
        self.duration = duration
        self.transcriptText = transcriptText
        self.status = status
        self.sourceFlags = sourceFlags
        self.errorMessage = errorMessage
        self.timings = timings
        self.modelMetadata = modelMetadata
        self.recognizedWordCount = recognizedWordCount
        self.speakerCount = speakerCount
        self.recoveryAudio = recoveryAudio
        self.isTextPayloadEvicted = isTextPayloadEvicted
        self.archivedAudioURLs = archivedAudioURLs
    }

    var previewText: String {
        let trimmed = transcriptText.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty, isTextPayloadEvicted {
            return "Transcript removed from local cache"
        }

        guard !trimmed.isEmpty else {
            return errorMessage ?? status.title
        }
        let preview = String(trimmed.prefix(Self.previewCharacterLimit))
        let cleaned = preview.replacingOccurrences(
            of: Self.leadingTimecodePattern,
            with: "",
            options: .regularExpression
        )
        .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? trimmed : cleaned
    }

    var usageWordCount: Int {
        recognizedWordCount ?? VoiceHistoryEntry.wordCount(in: transcriptText)
    }

    private static let previewCharacterLimit = 300
    private static let leadingTimecodePattern = #"(?m)^\s*\[\d{2}:\d{2}:\d{2}\s*-\s*\d{2}:\d{2}:\d{2}\]\s*"#
}

nonisolated enum MeetingSourceKind: String, Codable, Equatable, Hashable, Sendable {
    case microphone
    case systemAudio
}

nonisolated enum MeetingSourceHealth: String, Codable, Equatable, Sendable {
    case unavailable
    case capturing
    case failed

    var title: String {
        switch self {
        case .unavailable:
            return "Unavailable"
        case .capturing:
            return "Capturing"
        case .failed:
            return "Failed"
        }
    }
}

nonisolated struct MeetingSourceStatus: Codable, Equatable, Sendable {
    var microphone: MeetingSourceHealth
    var systemAudio: MeetingSourceHealth
    var microphoneLevel: Double?
    var systemAudioLevel: Double?

    static let idle = MeetingSourceStatus(
        microphone: .unavailable,
        systemAudio: .unavailable,
        microphoneLevel: nil,
        systemAudioLevel: nil
    )

    var hasFailedSource: Bool {
        microphone == .failed || systemAudio == .failed
    }
}

nonisolated struct MeetingAudioChunk: Codable, Equatable, Sendable {
    var url: URL
    var source: MeetingSourceKind
    var startOffset: TimeInterval
    var duration: TimeInterval
}

nonisolated struct MeetingRecordingResult: Equatable, Sendable {
    var startedAt: Date
    var endedAt: Date
    var chunks: [MeetingAudioChunk]
    var duration: TimeInterval
    var sourceFlags: MeetingSourceFlags
    var errorMessage: String?
    var transcriptionChunks: [MeetingAudioChunk]?

    init(
        startedAt: Date,
        endedAt: Date,
        chunks: [MeetingAudioChunk],
        sourceFlags: MeetingSourceFlags,
        errorMessage: String?,
        duration: TimeInterval? = nil,
        transcriptionChunks: [MeetingAudioChunk]? = nil
    ) {
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.chunks = chunks
        self.transcriptionChunks = transcriptionChunks
        self.duration = max(0, duration ?? endedAt.timeIntervalSince(startedAt))
        self.sourceFlags = sourceFlags
        self.errorMessage = errorMessage
    }

    var temporaryAudioURLs: [URL] {
        Array(Set((chunks + (transcriptionChunks ?? [])).map(\.url))).sorted { $0.path < $1.path }
    }
}

enum MeetingRecordingError: LocalizedError, Equatable {
    case alreadyRecording
    case notRecording
    case noCapturedAudio
    case durationLimitExceeded
    case systemAudioPermissionDenied
    case captureTimedOut
    case processingCanceled
    case captureFailed(String)
    case recoveryAudioUnavailable
    case recoveryAudioExpired

    var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            return "A meeting recording is already running."
        case .notRecording:
            return "No meeting recording is running."
        case .noCapturedAudio:
            return "No meeting audio was captured."
        case .durationLimitExceeded:
            let minutes = Int((VoicePenConfig.meetingMaximumRecordingDuration / 60).rounded())
            return "Meeting recording reached the \(minutes) minute limit."
        case .systemAudioPermissionDenied:
            return "System Audio permission is required to capture meeting audio."
        case .captureTimedOut:
            return "Meeting audio capture did not start in time."
        case .processingCanceled:
            return "Meeting processing was canceled."
        case let .captureFailed(message):
            return "Meeting audio capture failed: \(message)"
        case .recoveryAudioUnavailable:
            return "Meeting audio is no longer available for retry."
        case .recoveryAudioExpired:
            return "Meeting audio retry window has expired."
        }
    }
}

enum MeetingProcessingCancellationReason: Equatable, Sendable {
    case userCancelled
    case timedOut
}

enum MeetingPipelineNoSpeechError: LocalizedError, Equatable {
    case noSpeechDetected

    var errorDescription: String? {
        "VoicePen did not detect speech in the recording."
    }
}
