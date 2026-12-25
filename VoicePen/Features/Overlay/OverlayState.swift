import Foundation

enum OverlayState: Equatable {
    case hidden
    case recordingStarting
    case recording
    case transcribing(stage: TranscriptionStage, progress: Double?)
    case noSpeech(microphone: String?)
    case error(message: String)
    case done(message: String)
}

enum TranscriptionStage: String, Equatable {
    case preparingAudio = "Preparing"
    case loadingModel = "Loading model"
    case transcribing = "Transcribing"
    case normalizing = "Normalizing"
    case pasting = "Pasting"
}

extension OverlayState {
    var isRecording: Bool { self == .recordingStarting || self == .recording }

    static let panelSize = CGSize(width: 424, height: 152)

    var isInteractive: Bool {
        if case .transcribing = self {
            return true
        }
        return false
    }
}
