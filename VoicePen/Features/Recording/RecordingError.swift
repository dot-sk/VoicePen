import Foundation

enum RecordingError: LocalizedError, Equatable {
    case alreadyRecording
    case notRecording
    case couldNotStart
    case missingOutputFile
    case microphoneStalled
    case audioWriteFailed

    var errorDescription: String? {
        switch self {
        case .alreadyRecording:
            "VoicePen is already recording."
        case .notRecording:
            "VoicePen is not recording."
        case .couldNotStart:
            "VoicePen could not start recording."
        case .missingOutputFile:
            "VoicePen could not find the recorded audio file."
        case .microphoneStalled:
            "The microphone stopped delivering audio. Check the input device and try again."
        case .audioWriteFailed:
            "VoicePen could not write recorded audio."
        }
    }
}
