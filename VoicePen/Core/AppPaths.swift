import Foundation

nonisolated struct AppPaths: @unchecked Sendable {
    private let fileManager: FileManager
    private let customApplicationSupportDirectory: URL?
    private let customTemporaryDirectory: URL?

    init(
        fileManager: FileManager = .default,
        applicationSupportDirectory: URL? = nil,
        temporaryDirectory: URL? = nil
    ) {
        self.fileManager = fileManager
        self.customApplicationSupportDirectory = applicationSupportDirectory
        self.customTemporaryDirectory = temporaryDirectory
    }

    var applicationSupportDirectory: URL {
        if let customApplicationSupportDirectory {
            return customApplicationSupportDirectory
        }

        return fileManager.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(VoicePenConfig.appSupportFolderName, isDirectory: true)
    }

    var dictionaryURL: URL {
        databaseURL
    }

    var historyURL: URL {
        databaseURL
    }

    var databaseURL: URL {
        applicationSupportDirectory.appendingPathComponent("VoicePen.sqlite")
    }

    var userModelsDirectory: URL {
        applicationSupportDirectory.appendingPathComponent("Models", isDirectory: true)
    }

    var userModelDirectory: URL {
        userModelDirectory(for: VoicePenConfig.modelId)
    }

    var bundledModelDirectory: URL? {
        bundledModelDirectory(for: VoicePenConfig.modelId)
    }

    func userModelDirectory(for modelId: String) -> URL {
        userModelsDirectory.appendingPathComponent(modelId, isDirectory: true)
    }

    func userModelFile(for modelId: String, fileName: String) -> URL {
        userModelDirectory(for: modelId).appendingPathComponent(fileName)
    }

    func userModelArtifact(for modelId: String, localPath: String) -> URL {
        userModelDirectory(for: modelId).appendingPathComponent(localPath)
    }

    func userModelCompletionMarker(for modelId: String) -> URL {
        userModelDirectory(for: modelId).appendingPathComponent(".voicepen-download-complete")
    }

    func bundledModelDirectory(for modelId: String) -> URL? {
        Bundle.main.resourceURL?
            .appendingPathComponent("Models", isDirectory: true)
            .appendingPathComponent(modelId, isDirectory: true)
    }

    func bundledModelFile(for modelId: String, fileName: String) -> URL? {
        bundledModelDirectory(for: modelId)?.appendingPathComponent(fileName)
    }

    func bundledModelArtifact(for modelId: String, localPath: String) -> URL? {
        bundledModelDirectory(for: modelId)?.appendingPathComponent(localPath)
    }

    var tempAudioDirectory: URL {
        (customTemporaryDirectory ?? fileManager.temporaryDirectory)
            .appendingPathComponent(VoicePenConfig.appSupportFolderName, isDirectory: true)
    }

    var meetingRecoveryDirectory: URL {
        applicationSupportDirectory.appendingPathComponent("MeetingRecovery", isDirectory: true)
    }

    var savedAudioDirectory: URL {
        applicationSupportDirectory.appendingPathComponent("Saved Recordings", isDirectory: true)
    }

    var savedDictationAudioDirectory: URL {
        savedAudioDirectory.appendingPathComponent("Dictation", isDirectory: true)
    }

    var savedMeetingAudioDirectory: URL {
        savedAudioDirectory.appendingPathComponent("Meetings", isDirectory: true)
    }

    var diarizationModelsDirectory: URL {
        applicationSupportDirectory.appendingPathComponent("DiarizationModels", isDirectory: true)
    }

    var expectedModelDirectories: [URL] {
        [bundledModelDirectory, userModelDirectory].compactMap { $0 }
    }

    func expectedModelDirectories(for modelId: String) -> [URL] {
        [bundledModelDirectory(for: modelId), userModelDirectory(for: modelId)].compactMap { $0 }
    }

    func expectedModelFiles(for modelId: String, fileName: String) -> [URL] {
        [bundledModelFile(for: modelId, fileName: fileName), userModelFile(for: modelId, fileName: fileName)].compactMap { $0 }
    }

    func expectedModelArtifacts(for modelId: String, localPath: String) -> [URL] {
        [bundledModelArtifact(for: modelId, localPath: localPath), userModelArtifact(for: modelId, localPath: localPath)].compactMap { $0 }
    }

    func createRequiredDirectories() throws {
        try fileManager.createDirectory(at: applicationSupportDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: userModelsDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: tempAudioDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: meetingRecoveryDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: savedDictationAudioDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: savedMeetingAudioDirectory, withIntermediateDirectories: true)
        try fileManager.createDirectory(at: diarizationModelsDirectory, withIntermediateDirectories: true)
    }

    func existingModelDirectory() -> URL? {
        expectedModelDirectories.first { fileManager.fileExists(atPath: $0.path) }
    }

    func existingModelDirectory(for modelId: String) -> URL? {
        expectedModelDirectories(for: modelId).first { fileManager.fileExists(atPath: $0.path) }
    }

    func existingModelFile(for modelId: String, fileName: String) -> URL? {
        if let bundledURL = bundledModelFile(for: modelId, fileName: fileName),
            ModelArtifactPresence.exists(at: bundledURL, fileManager: fileManager)
        {
            return bundledURL
        }

        let weightsMarker = userModelDirectory(for: modelId).appendingPathComponent(".voicepen-artifacts/model.complete")
        guard hasCompletedUserModelDownload(for: modelId) || ModelArtifactPresence.exists(at: weightsMarker, fileManager: fileManager) else { return nil }
        let userURL = userModelFile(for: modelId, fileName: fileName)
        return ModelArtifactPresence.exists(at: userURL, fileManager: fileManager) ? userURL : nil
    }

    func existingModelArtifact(for modelId: String, localPath: String) -> URL? {
        if let bundledURL = bundledModelArtifact(for: modelId, localPath: localPath),
            ModelArtifactPresence.exists(at: bundledURL, fileManager: fileManager)
        {
            return bundledURL
        }

        guard hasCompletedUserModelDownload(for: modelId) else { return nil }
        let userURL = userModelArtifact(for: modelId, localPath: localPath)
        return ModelArtifactPresence.exists(at: userURL, fileManager: fileManager) ? userURL : nil
    }

    func hasCompletedUserModelDownload(for modelId: String) -> Bool {
        ModelArtifactPresence.exists(at: userModelCompletionMarker(for: modelId), fileManager: fileManager)
    }

    func removeUserModelDirectory(for modelId: String) throws {
        let directory = userModelDirectory(for: modelId)
        guard fileManager.fileExists(atPath: directory.path) else { return }
        try fileManager.removeItem(at: directory)
    }

    func removeRetiredGigaAMArtifacts(afterVerifying replacement: ModelManifestModel) throws {
        let legacyID = VoicePenConfig.retiredGigaAMModelId
        guard try isManagedModelDirectory(for: legacyID) else { return }

        let weights = userModelFile(for: legacyID, fileName: "gigaam-600m-F16.gguf")
        let artifacts = [weights, weights.appendingPathExtension("partial"), userModelCompletionMarker(for: legacyID)]
        guard try artifacts.contains(where: { try itemType(at: $0) == .typeRegular }),
            replacement.id == VoicePenConfig.gigaAMModelId, let asset = replacement.remoteFile,
            replacement.isInstalled(paths: self)
        else { return }
        let current = userModelFile(for: replacement.id, fileName: replacement.localArtifactFileName)
        try VerifiedModelAssetDownloader().verify(asset, at: current)
        for artifact in artifacts {
            if try itemType(at: artifact) == .typeRegular {
                try fileManager.removeItem(at: artifact)
            }
        }
    }

    func isManagedModelDirectory(for modelId: String) throws -> Bool {
        for directory in [applicationSupportDirectory, userModelsDirectory, userModelDirectory(for: modelId)] {
            guard try itemType(at: directory) == .typeDirectory else { return false }
        }
        return true
    }

    private func itemType(at url: URL) throws -> FileAttributeType? {
        do {
            return try fileManager.attributesOfItem(atPath: url.path)[.type] as? FileAttributeType
        } catch let error as CocoaError where error.code == .fileNoSuchFile || error.code == .fileReadNoSuchFile {
            return nil
        }
    }

    func cleanOldTemporaryAudioFiles(olderThan maxAge: TimeInterval = 24 * 60 * 60) throws {
        guard fileManager.fileExists(atPath: tempAudioDirectory.path) else { return }

        let now = Date()
        let urls = try fileManager.contentsOfDirectory(
            at: tempAudioDirectory,
            includingPropertiesForKeys: [.contentModificationDateKey],
            options: [.skipsHiddenFiles]
        )

        for url in urls where isVoicePenTemporaryAudioFile(url) {
            let values = try url.resourceValues(forKeys: [.contentModificationDateKey])
            let modifiedAt = values.contentModificationDate ?? .distantPast
            guard now.timeIntervalSince(modifiedAt) > maxAge else { continue }
            try fileManager.removeItem(at: url)
        }
    }

    private func isVoicePenTemporaryAudioFile(_ url: URL) -> Bool {
        guard url.lastPathComponent.hasPrefix("voicepen-") else { return false }
        return Self.temporaryAudioFileExtensions.contains(url.pathExtension.lowercased())
    }

    private static let temporaryAudioFileExtensions: Set<String> = ["wav", "caf"]
}
