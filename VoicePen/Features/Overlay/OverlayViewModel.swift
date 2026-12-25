import Combine
import Foundation

typealias RecordingWaveformProvider = @Sendable () -> SIMD4<Double>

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
    case noSpeech(microphone: String?)
    case done(String)
    case error(String)
}

@MainActor
final class OverlayViewModel: ObservableObject {
    @Published private(set) var draft = DictationCaption()
    @Published private(set) var captureStart: ContinuousClock.Instant?
    @Published private(set) var collapsing = false
    private(set) var hideToken = UUID()
    @Published var state: OverlayState = .hidden
    let recordingWaveformProvider: RecordingWaveformProvider
    var onCancelTranscription: (() -> Void)?

    var bubble: OverlayBubble? {
        switch state {
        case .hidden, .recordingStarting: nil
        case .recording: draft.isEmpty ? nil : .caption(draft)
        case let .transcribing(stage, progress): .processing(stage, progress)
        case let .noSpeech(microphone): .noSpeech(microphone: microphone)
        case let .done(message): .done(message)
        case let .error(message): .error(message)
        }
    }

    init(recordingWaveformProvider: @escaping RecordingWaveformProvider = { .zero }) {
        self.recordingWaveformProvider = recordingWaveformProvider
    }

    static func elapsedLabel(since start: ContinuousClock.Instant, at now: ContinuousClock.Instant) -> String? {
        let elapsed = start.duration(to: now).components.seconds
        guard elapsed >= 30 else { return nil }
        return String(format: "%02lld:%02lld", elapsed / 60, elapsed % 60)
    }

    func endCaptureClock() {
        captureStart = nil
    }

    func apply(_ state: OverlayState, at now: ContinuousClock.Instant = .now) {
        if collapsing { collapsing = false }
        if state == .recording {
            if captureStart == nil { captureStart = now }
        } else if captureStart != nil {
            endCaptureClock()
        }
        hideToken = UUID()
        if state != .recording || self.state != .recording, !draft.isEmpty { draft = DictationCaption() }
        self.state = state
    }

    func updatePreview(_ provisional: String, confirmed: String = "") {
        guard state == .recording, captureStart != nil else { return }
        let next = DictationCaption(confirmed: confirmed, provisional: provisional)
        if draft != next { draft = next }
    }

    func beginHide(cancelling: Bool = false, reduceMotion: Bool = false) -> UUID {
        hideToken = UUID()
        if !draft.isEmpty { draft = DictationCaption() }
        endCaptureClock()
        collapsing = cancelling && !reduceMotion
        return hideToken
    }

    func completeHide(_ token: UUID) -> Bool {
        guard hideToken == token else { return false }
        apply(.hidden)
        return true
    }
}
