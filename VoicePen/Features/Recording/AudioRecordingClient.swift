import Foundation

nonisolated protocol AudioRecordingClient: AnyObject, Sendable {
    func prepareForRecording() async
    func invalidatePreparedRecording() async
    func setCaptureFailureHandler(_ callback: @escaping @Sendable () -> Void) async
    func configureDenoising(_ denoiser: (any MicrophoneDenoising)?) async
    func startRecording(stream: DictationStream?) async throws
    func startRecording() async throws
    func stopRecording() async throws -> RecordingResult?
    func discardRecording() async
    func currentLevel() -> Double?
    func currentWaveform() -> SIMD4<Double>
}

extension AudioRecordingClient {
    func discardRecording() async {
        _ = try? await stopRecording()
    }

    func startRecording(stream: DictationStream?) async throws {
        stream?.cancel()
        try await startRecording()
    }

    func setCaptureFailureHandler(_ callback: @escaping @Sendable () -> Void) async {}
    func configureDenoising(_ denoiser: (any MicrophoneDenoising)?) async {}

    func prepareForRecording() async {}

    func invalidatePreparedRecording() async {}

    nonisolated func currentWaveform() -> SIMD4<Double> { .zero }

    func currentLevel() -> Double? {
        nil
    }
}
