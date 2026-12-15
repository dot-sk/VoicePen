import Foundation

nonisolated protocol AudioRecordingClient: AnyObject, Sendable {
    func prepareForRecording() async
    func invalidatePreparedRecording() async
    func setCaptureFailureHandler(_ callback: @escaping @Sendable () -> Void) async
    func configureDenoising(_ denoiser: (any MicrophoneDenoising)?) async
    func startRecording(stream: DictationStream?) async throws
    func startRecording() async throws
    func stopRecording() async throws -> RecordingResult?
    func currentLevel() -> Double?
}

extension AudioRecordingClient {
    func startRecording(stream: DictationStream?) async throws {
        stream?.cancel()
        try await startRecording()
    }

    func setCaptureFailureHandler(_ callback: @escaping @Sendable () -> Void) async {}
    func configureDenoising(_ denoiser: (any MicrophoneDenoising)?) async {}

    func prepareForRecording() async {}

    func invalidatePreparedRecording() async {}

    func currentLevel() -> Double? {
        nil
    }
}
