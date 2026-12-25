import Foundation

nonisolated struct ModelManifest: Codable, Equatable {
    var schemaVersion: Int
    var recommendedModel: ModelManifestModel
    var compatibleModels: [ModelManifestModel]

    var pickerModels: [ModelManifestModel] {
        func rank(_ model: ModelManifestModel) -> Int {
            switch model.backendKind {
            case .gigaAM: 0
            case .nemotron: 1
            default: 2
            }
        }
        return compatibleModels.sorted { rank($0) < rank($1) }
    }

    static let fallback = ModelManifest(
        schemaVersion: 2,
        recommendedModel: .fallback,
        compatibleModels: [.fallback]
    )
}

nonisolated struct ModelManifestModel: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var displayName: String
    var version: String
    var sizeLabel: String
    var sourceRepo: String
    var sourceKind: String
    var backend: String
    var isQuantized: Bool
    var supportedLanguageCodes: [String]
    var description: String
    var downloadURL: String?
    var artifactFileName: String?
    var byteSize: Int64?
    var sha256: String?
    var capabilities: ModelManifestModelCapabilities?
    var companionArtifacts: [ModelManifestArtifact]?
    var runtimePackageID: String?

    var backendKind: ModelBackend {
        ModelBackend(rawValue: backend) ?? .unsupported
    }

    var supportsTimestamps: Bool {
        switch backendKind {
        case .whisperCpp:
            return true
        case .nemotron:
            return false
        case .gigaAM, .unsupported:
            return capabilities?.timestamps ?? false
        }
    }

    func supports(language: String) -> Bool {
        supportedLanguageCodes.contains("multilingual")
            || supportedLanguageCodes.contains(language)
            || language == "auto"
    }

    var languageSupportLabel: String {
        let normalizedCodes = Set(supportedLanguageCodes.map { $0.lowercased() })
        if normalizedCodes.contains("multilingual") {
            return "Multilingual"
        }
        if normalizedCodes == ["en"] {
            return "English only"
        }
        return supportedLanguageCodes.map { $0.uppercased() }.sorted().joined(separator: ", ")
    }

    var localArtifactFileName: String {
        artifactFileName ?? "\(id).bin"
    }

    var requiredCompanionArtifacts: [ModelManifestArtifact] {
        (companionArtifacts ?? []).filter { backendKind != .whisperCpp || $0.id != "coreml-encoder" }
    }

    var remoteFile: ModelAssetRemoteFile? {
        guard let downloadURL, let byteSize, let sha256 else {
            return nil
        }
        return ModelAssetRemoteFile(
            downloadURL: downloadURL,
            byteSize: byteSize,
            sha256: sha256
        )
    }

    func requiredUserArtifactURLs(paths: AppPaths) -> [URL] {
        let mainArtifactURL = paths.userModelFile(for: id, fileName: localArtifactFileName)
        let companionURLs = requiredCompanionArtifacts.map { artifact in
            paths.userModelArtifact(for: id, localPath: artifact.localPath)
        }
        return [mainArtifactURL] + companionURLs
    }

    func expectedArtifactURLs(paths: AppPaths) -> [URL] {
        paths.expectedModelFiles(for: id, fileName: localArtifactFileName)
            + requiredCompanionArtifacts.flatMap { artifact in
                paths.expectedModelArtifacts(for: id, localPath: artifact.localPath)
            }
    }

    func missingArtifactURLs(paths: AppPaths) -> [URL] {
        let mainModelMissing = paths.existingModelFile(for: id, fileName: localArtifactFileName) == nil
        let missingMainModelURLs =
            mainModelMissing
            ? paths.expectedModelFiles(for: id, fileName: localArtifactFileName)
            : []

        let missingCompanionURLs = requiredCompanionArtifacts.flatMap { artifact -> [URL] in
            guard paths.existingModelArtifact(for: id, localPath: artifact.localPath) == nil else {
                return []
            }
            return paths.expectedModelArtifacts(for: id, localPath: artifact.localPath)
        }

        return missingMainModelURLs + missingCompanionURLs
    }

    func isInstalled(paths: AppPaths) -> Bool {
        if backendKind == .gigaAM || backendKind == .nemotron {
            return TranscribeInstallationIdentity(model: self).isInstalled(paths: paths, model: self)
        }
        return paths.existingModelFile(for: id, fileName: localArtifactFileName) != nil
            && requiredCompanionArtifacts.allSatisfy { artifact in
                paths.existingModelArtifact(for: id, localPath: artifact.localPath) != nil
            }
    }

    static let fallback = ModelManifestModel(
        id: VoicePenConfig.modelId,
        displayName: VoicePenConfig.modelDisplayName,
        version: VoicePenConfig.modelVersion,
        sizeLabel: VoicePenConfig.modelSizeLabel,
        sourceRepo: VoicePenConfig.modelSourceRepo,
        sourceKind: "whisper.cpp GGML",
        backend: "whisperCpp",
        isQuantized: true,
        supportedLanguageCodes: ["multilingual"],
        description: "Pinned fallback model used when the bundled manifest cannot be loaded.",
        downloadURL: "https://github.com/dot-sk/VoicePen/releases/download/model-assets-v1/ggml-large-v3-turbo-q5_0.bin",
        artifactFileName: "ggml-large-v3-turbo-q5_0.bin",
        byteSize: 574_041_195,
        sha256: "394221709cd5ad1f40c46e6031ca61bce88931e6e088c188294c6d5a55ffa7e2",
        capabilities: ModelManifestModelCapabilities(timestamps: true),
        companionArtifacts: []
    )
}

nonisolated struct ModelManifestModelCapabilities: Codable, Equatable, Sendable {
    var timestamps: Bool
}

nonisolated struct ModelManifestArtifact: Codable, Equatable, Identifiable, Sendable {
    var id: String
    var displayName: String
    var downloadURL: String
    var fileName: String
    var localPath: String
    var archiveKind: ModelArtifactArchiveKind
    var byteSize: Int64?
    var sha256: String?
    var archiveRoot: String?
    var requiredPaths: [String]?

    var remoteFile: ModelAssetRemoteFile? {
        guard let byteSize, let sha256 else {
            return nil
        }
        return ModelAssetRemoteFile(
            downloadURL: downloadURL,
            byteSize: byteSize,
            sha256: sha256
        )
    }

    var resolvedArchiveRoot: String {
        archiveRoot ?? localPath
    }

    var resolvedRequiredPaths: [String] {
        requiredPaths ?? []
    }
}

nonisolated enum ModelArtifactArchiveKind: String, Codable, Equatable, Sendable {
    case none
    case zip
}

nonisolated enum ModelBackend: String, Equatable, Sendable {
    case whisperCpp
    case gigaAM
    case nemotron
    case unsupported
}
