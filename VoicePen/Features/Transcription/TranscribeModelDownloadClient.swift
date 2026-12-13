import Foundation

final class TranscribeModelDownloadClient: ModelDownloadClient {
    private let paths: AppPaths
    private let downloader: ModelAssetDownloading

    init(
        paths: AppPaths, assetDownloader: ModelAssetDownloading? = nil,
        proxyProvider: @escaping @Sendable () -> ModelDownloadProxyConfiguration? = { ModelDownloadProxyConfiguration.fromEnvironment() }
    ) {
        self.paths = paths
        downloader = assetDownloader ?? VerifiedModelAssetDownloader(proxyProvider: proxyProvider)
    }

    func downloadModel(_ model: ModelManifestModel, events: @escaping @Sendable (ModelDownloadEvent) -> Void) async throws -> URL {
        guard model.backendKind == .gigaAM || model.backendKind == .nemotron else { throw ModelDownloadError.unsupportedBackend(model.backend) }
        guard let asset = model.remoteFile else { throw ModelDownloadError.missingDownloadURL(model.id) }
        let fileManager = FileManager.default
        let directory = paths.userModelDirectory(for: model.id)
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        guard try paths.isManagedModelDirectory(for: model.id) else { throw TranscribeError.incompatibleModel }
        if try TranscribeInstallationTransaction.recover(in: directory, expectedFileName: model.localArtifactFileName, includingCurrentProcess: true),
            model.backendKind == .nemotron
        {
            LegacyNemotronAssets.removeManagedFiles(in: directory)
        }
        let marker = paths.userModelCompletionMarker(for: model.id)
        let target = paths.userModelFile(for: model.id, fileName: model.localArtifactFileName)
        let staging = directory.appendingPathComponent(".install-\(UUID().uuidString)")
        let backup = directory.appendingPathComponent(".previous-\(UUID().uuidString)")
        let partial = target.appendingPathExtension("partial")
        let stagingPartial = staging.appendingPathExtension("partial")
        if (try? fileManager.attributesOfItem(atPath: partial.path)[.type]) as? FileAttributeType == .typeRegular {
            try fileManager.moveItem(at: partial, to: stagingPartial)
        }
        defer {
            try? fileManager.removeItem(at: staging)
            if fileManager.fileExists(atPath: stagingPartial.path) { try? fileManager.moveItem(at: stagingPartial, to: partial) }
        }
        try await downloader.download(asset, to: staging, label: model.id) {
            events(.downloadingArtifact(name: model.localArtifactFileName, progress: $0))
        }
        try Task.checkCancellation()
        events(.validating)
        try VerifiedModelAssetDownloader().verify(asset, at: staging)
        try Task.checkCancellation()
        let hadTarget = fileManager.fileExists(atPath: target.path)
        let transaction = TranscribeInstallationTransaction(
            targetName: target.lastPathComponent, backupName: backup.lastPathComponent,
            previousMarker: try? Data(contentsOf: marker), hadTarget: hadTarget)
        try transaction.begin(in: directory)
        do {
            if hadTarget {
                guard (try fileManager.attributesOfItem(atPath: target.path)[.type]) as? FileAttributeType == .typeRegular else {
                    throw TranscribeError.incompatibleModel
                }
                _ = try fileManager.replaceItemAt(target, withItemAt: staging, backupItemName: backup.lastPathComponent, options: .withoutDeletingBackupItem)
            } else {
                try fileManager.moveItem(at: staging, to: target)
            }
            try JSONEncoder().encode(TranscribeInstallationIdentity(model: model)).write(to: marker, options: .atomic)
            try transaction.commit(in: directory)
        } catch {
            _ = try? TranscribeInstallationTransaction.recover(in: directory, expectedFileName: model.localArtifactFileName, includingCurrentProcess: true)
            throw error
        }
        if model.backendKind == .nemotron { LegacyNemotronAssets.removeManagedFiles(in: directory) }
        events(.completed)
        return paths.userModelDirectory(for: model.id)
    }
}

nonisolated struct TranscribeInstallationIdentity: Codable, Equatable {
    let modelID: String
    let version: String
    let sha256: String?
    let byteSize: Int64?
    let runtimePackageID: String?

    init(model: ModelManifestModel) {
        modelID = model.id
        version = model.version
        sha256 = model.sha256
        byteSize = model.byteSize
        runtimePackageID = model.runtimePackageID
    }

    func isInstalled(paths: AppPaths, model: ModelManifestModel) -> Bool {
        let directory = paths.userModelDirectory(for: model.id)
        guard (try? paths.isManagedModelDirectory(for: model.id)) == true else { return false }
        do {
            if try TranscribeInstallationTransaction.recover(in: directory, expectedFileName: model.localArtifactFileName), model.backendKind == .nemotron {
                LegacyNemotronAssets.removeManagedFiles(in: directory)
            }
        } catch { return false }
        let marker = paths.userModelCompletionMarker(for: model.id)
        guard !FileManager.default.fileExists(atPath: paths.userModelDirectory(for: model.id).appendingPathComponent(TranscribeInstallationTransaction.journalName).path),
            (try? paths.isManagedModelDirectory(for: model.id)) == true,
            let markerAttributes = try? FileManager.default.attributesOfItem(atPath: marker.path),
            markerAttributes[.type] as? FileAttributeType == .typeRegular,
            let data = try? Data(contentsOf: marker),
            let identity = try? JSONDecoder().decode(Self.self, from: data), identity == self,
            let attributes = try? FileManager.default.attributesOfItem(atPath: paths.userModelFile(for: model.id, fileName: model.localArtifactFileName).path),
            attributes[.type] as? FileAttributeType == .typeRegular,
            let size = attributes[.size] as? NSNumber
        else { return false }
        return size.int64Value > 0 && (byteSize == nil || size.int64Value == byteSize)
    }
}
