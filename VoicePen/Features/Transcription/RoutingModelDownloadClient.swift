import Foundation

final class RoutingModelDownloadClient: ModelDownloadClient {
    private let whisperCppDownloader: ModelDownloadClient
    private let nativeDownloader: ModelDownloadClient?

    init(whisperCppDownloader: ModelDownloadClient, nativeDownloader: ModelDownloadClient? = nil) {
        self.whisperCppDownloader = whisperCppDownloader
        self.nativeDownloader = nativeDownloader
    }

    func downloadModel(
        _ model: ModelManifestModel,
        events: @escaping @Sendable (ModelDownloadEvent) -> Void
    ) async throws -> URL {
        switch model.backendKind {
        case .whisperCpp:
            return try await whisperCppDownloader.downloadModel(model, events: events)
        case .gigaAM, .nemotron:
            guard let nativeDownloader else { throw ModelDownloadError.unsupportedBackend(model.backend) }
            return try await nativeDownloader.downloadModel(model, events: events)
        case .unsupported:
            throw ModelDownloadError.unsupportedBackend(model.backend)
        }
    }
}
