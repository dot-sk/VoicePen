import Combine
import Foundation

struct DictationCaption: Equatable {
    let confirmed: String
    let provisional: String
    var isEmpty: Bool { confirmed.isEmpty && provisional.isEmpty }

    init(confirmed: String = "", provisional: String = "") {
        let ending = String(provisional.suffix(DictationPreview.characterLimit))
        let prefix = String(confirmed.suffix(DictationPreview.characterLimit - ending.count))
        let empty = (prefix + ending).allSatisfy(\.isWhitespace)
        self.confirmed = empty ? "" : prefix
        self.provisional = empty ? "" : ending
    }
}

enum OverlayBubble: Equatable {
    case caption(DictationCaption)
    case processing(TranscriptionStage, Double?)
    case done(String)
    case error(String)
}

@MainActor
final class OverlayViewModel: ObservableObject {
    @Published private(set) var draft = DictationCaption()
    private(set) var hideToken = UUID()
    @Published var state: OverlayState = .hidden
    let recordingLevelProvider: @Sendable () -> Double?
    var onCancelTranscription: (() -> Void)?

    var bubble: OverlayBubble? {
        switch state {
        case .hidden, .recordingStarting: nil
        case .recording: draft.isEmpty ? nil : .caption(draft)
        case let .transcribing(stage, progress): .processing(stage, progress)
        case let .done(message): .done(message)
        case let .error(message): .error(message)
        }
    }

    init(recordingLevelProvider: @escaping @Sendable () -> Double? = { nil }) {
        self.recordingLevelProvider = recordingLevelProvider
    }

    func apply(_ state: OverlayState) {
        hideToken = UUID()
        if state != .recording || self.state != .recording, !draft.isEmpty { draft = DictationCaption() }
        self.state = state
    }

    func updatePreview(_ provisional: String, confirmed: String = "") {
        guard state == .recording else { return }
        let next = DictationCaption(confirmed: confirmed, provisional: provisional)
        if draft != next { draft = next }
    }

    func beginHide() -> UUID {
        hideToken = UUID()
        updatePreview("")
        return hideToken
    }

    func completeHide(_ token: UUID) -> Bool {
        guard hideToken == token else { return false }
        apply(.hidden)
        return true
    }
}
