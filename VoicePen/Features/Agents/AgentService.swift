import Combine
import Foundation

@MainActor
final class AgentService {
    private let controller: AppController
    private let history: AgentHistory
    private let actions: AgentActions
    private let media: AgentMedia
    private var accessObservation: AnyCancellable?
    private var accessGeneration = 0

    init(controller: AppController) {
        self.controller = controller
        history = AgentHistory(controller: controller)
        actions = AgentActions(controller: controller)
        media = AgentMedia(controller: controller)
        accessObservation = controller.settingsStore.$agentAccessEnabled.removeDuplicates().sink { [weak self] enabled in
            guard let self, !enabled else { return }
            accessGeneration += 1
            history.resetEvents()
        }
    }

    func handle(_ request: AgentRequest) async -> AgentResponse {
        let settings = controller.settingsStore
        guard settings.agentAccessEnabled else { return .failure("access_denied") }
        let generation = accessGeneration
        let response: AgentResponse
        switch request.operation {
        case "status":
            guard request.arguments.isEmpty else { return .failure("invalid_request") }
            response = .success(
                Status(
                    state: controller.appState.agentState, model: settings.selectedModelId,
                    dictionaryWrite: settings.agentDictionaryWriteEnabled, recordingControl: settings.agentRecordingEnabled))
        case "meetings.list", "meetings.get", "dictations.list", "dictations.get", "search", "events":
            response = await history.handle(request)
        case "dictionary.import", "dictionary.list", "dictionary.preview":
            guard request.operation != "dictionary.import" || settings.agentDictionaryWriteEnabled else { return .failure("access_denied") }
            response = await actions.handle(request)
        case "recording.start", "recording.stop":
            guard settings.agentRecordingEnabled else { return .failure("access_denied") }
            response = await actions.handle(request)
        case "transcribe":
            response = await media.handle(request)
        default:
            return .failure("invalid_request")
        }
        // A slow read may outlive a disable/enable cycle.
        guard generation == accessGeneration, settings.agentAccessEnabled else { return .failure("access_denied") }
        return response
    }

    private nonisolated struct Status: Encodable {
        let state: String
        let model: String
        let dictionaryWrite: Bool
        let recordingControl: Bool
    }
}

private extension AppState {
    var agentState: String {
        switch self {
        case .starting: "starting"
        case .ready: "ready"
        case .meetingRecording: "meeting_recording"
        case .meetingProcessing: "meeting_processing"
        case .downloadingModel: "downloading_model"
        case .preparingModel: "preparing_model"
        case .missingMicrophonePermission: "missing_microphone_permission"
        case .missingAccessibilityPermission: "missing_accessibility_permission"
        case .missingSystemAudioPermission: "missing_system_audio_permission"
        case .missingModel: "missing_model"
        case .error: "error"
        }
    }
}
