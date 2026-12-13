import Foundation

nonisolated enum TranscribeModelProfile: Sendable {
    case gigaAM
    case nemotron

    static let packageID = "voicepen-gigaam-v4-1"
    static let nemotronModelID = "nemotron-speech-english-0.6b"
    static let nemotronVersion = "gguf-q8_0-7df420cc-v1"
    static let nemotronFileName = "nemotron-speech-streaming-en-0.6b-Q8_0.gguf"
    static let nemotronSHA256 = "90d8c89714cd31efc88be62a40c6b2bea57e0cc2063af1ffe2c28f1a228ca110"
    static let nemotronByteSize: Int64 = 729_650_176

    init(model: ModelManifestModel) throws {
        switch model.backendKind {
        case .gigaAM: self = .gigaAM
        case .nemotron: self = .nemotron
        default: throw TranscribeError.incompatibleModel
        }
        guard model.runtimePackageID == Self.packageID,
            Set(model.supportedLanguageCodes) == Set(languages), model.capabilities?.timestamps == capabilities.timestamps,
            model.requiredCompanionArtifacts.isEmpty
        else { throw TranscribeError.incompatibleModel }
    }

    var capabilities: RecognitionCapabilities { self == .gigaAM ? .gigaAM : .nemotron }
    var language: String { self == .gigaAM ? "auto" : "en" }
    var languages: [String] { self == .gigaAM ? ["ru", "en"] : ["en"] }
    var variant: String { self == .gigaAM ? "gigaam-v4-e2e-rnnt" : "nemotron-speech-streaming-en-0.6b" }
    var architecture: String { self == .gigaAM ? "gigaam" : "parakeet" }

    func validate(_ request: TranscriptionRequest) throws {
        let allowed: TranscriptionOptions = self == .gigaAM ? [.timestamps] : []
        guard request.language == language || (self == .nemotron && request.language == "auto"),
            request.glossaryPrompt.isEmpty, request.options.subtracting(allowed).isEmpty
        else { throw TranscribeError.unsupportedOptions }
    }

    func validateIdentity(_ model: ModelManifestModel) throws {
        switch self {
        case .gigaAM:
            guard model.id == VoicePenConfig.gigaAMModelId else { throw TranscribeError.incompatibleModel }
        case .nemotron:
            guard model.id == Self.nemotronModelID, model.version == Self.nemotronVersion,
                model.localArtifactFileName == Self.nemotronFileName,
                model.sha256 == Self.nemotronSHA256, model.byteSize == Self.nemotronByteSize
            else { throw TranscribeError.incompatibleModel }
        }
    }
}
