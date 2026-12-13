import Foundation

protocol AudioPreprocessingClient: AnyObject {
    func preprocess(audioURL: URL) async throws -> URL
    func preprocess(audioURL: URL, processedSamples: [Float]?) async throws -> URL
}

extension AudioPreprocessingClient {
    func preprocess(audioURL: URL, processedSamples: [Float]?) async throws -> URL {
        try await preprocess(audioURL: audioURL)
    }
}

final class PassthroughAudioPreprocessingClient: AudioPreprocessingClient {
    func preprocess(audioURL: URL) async throws -> URL {
        audioURL
    }
}
