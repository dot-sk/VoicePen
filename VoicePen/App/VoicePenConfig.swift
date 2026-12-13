import Foundation

nonisolated enum VoicePenConfig {
    static let modelDisplayName = "Fast Multilingual (Whisper Q5_0)"
    static let modelId = "ggml-large-v3-turbo-q5_0"
    static let retiredTranscriptionModelId = "ggml-large-v3-turbo-q5_1"
    static let retiredGigaAMModelId = "gigaam-multilingual-600m-f16"
    static let gigaAMModelId = "gigaam-v4-e2e-rnnt-q8_0"
    static let modelVersion = "large-v3-turbo-q5_0"
    static let modelSizeLabel = "574 MB"
    static let modelSourceRepo = "ggerganov/whisper.cpp"
    static let defaultLanguage = "auto"
    static let minimumRecordingDuration: TimeInterval = 0.4
    static let clipboardRestoreDelay: TimeInterval = 0.7
    static let glossaryLimit = 40
    static let accessibilityPermissionPollInterval: Duration = .seconds(1)
    static let historyCopyFeedbackDuration: Duration = .milliseconds(1_400)
    static let recordingMeterAnalysisWindowSampleCount = 1024
    static let recordingAudioTapBufferSize: UInt32 = 256
    static let modelWarmupLifecycleCooldown: TimeInterval = 5 * 60
    static let dictationProcessingTimeout: Duration = .seconds(30)
    static let modelDownloadTimeout: Duration = .seconds(3_600)
    static let modelWarmupTimeout: Duration = .seconds(30)
    static let meetingCaptureStartTimeout: Duration = .seconds(10)
    static let meetingMaximumRecordingDuration: TimeInterval = 120 * 60
    static let meetingRecordingReminderLeadTime: TimeInterval = 5 * 60
    static let meetingProcessingTimeout: Duration = .seconds(14_400)
    static let meetingRecoveryAudioTTL: TimeInterval = 7 * 24 * 60 * 60
    static let meetingCompletedRecoveryAudioTTL: TimeInterval = 24 * 60 * 60
    static let defaultSavedAudioStorageLimitGB = 5
    static let minimumSavedAudioStorageLimitGB = 1
    static let maximumSavedAudioStorageLimitGB = 50
    static var modesFeatureEnabled: Bool {
        featureFlag(
            environmentKey: "VOICEPEN_ENABLE_MODES",
            infoDictionaryKey: "VPEnableModes"
        )
    }
    static var aiFeatureEnabled: Bool {
        featureFlag(
            environmentKey: "VOICEPEN_ENABLE_AI",
            infoDictionaryKey: "VPEnableAI"
        )
    }
    static var appSupportFolderName: String {
        let configuredName = Bundle.main.object(forInfoDictionaryKey: "VPApplicationSupportFolderName") as? String
        let trimmedName = configuredName?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmedName, !trimmedName.isEmpty else {
            return "VoicePen"
        }
        return trimmedName
    }
    static var appVersion: String {
        let shortVersion = trimmedBundleString("CFBundleShortVersionString")
        let buildVersion = trimmedBundleString("CFBundleVersion")

        switch (shortVersion, buildVersion) {
        case let (shortVersion?, buildVersion?) where shortVersion != buildVersion:
            return "\(shortVersion) (\(buildVersion))"
        case let (shortVersion?, _):
            return shortVersion
        case let (_, buildVersion?):
            return buildVersion
        case (nil, nil):
            return "Unknown"
        }
    }
    static let minimumSpeechSignalDuration: TimeInterval = 0.16

    static func featureFlag(
        environmentKey: String,
        infoDictionaryKey: String,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        infoDictionaryValue: Any? = nil
    ) -> Bool {
        if let rawValue = environment[environmentKey] {
            return booleanFeatureFlagValue(rawValue)
        }

        if let boolean = infoDictionaryValue as? Bool {
            return boolean
        }

        if let string = infoDictionaryValue as? String {
            return booleanFeatureFlagValue(string)
        }

        if infoDictionaryValue == nil,
            let bundleValue = Bundle.main.object(forInfoDictionaryKey: infoDictionaryKey)
        {
            return featureFlag(
                environmentKey: environmentKey,
                infoDictionaryKey: infoDictionaryKey,
                environment: environment,
                infoDictionaryValue: bundleValue
            )
        }

        return false
    }

    private static func booleanFeatureFlagValue(_ rawValue: String) -> Bool {
        switch rawValue.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "1", "true", "yes", "y", "on", "enabled":
            return true
        default:
            return false
        }
    }

    private static func trimmedBundleString(_ key: String) -> String? {
        let value = Bundle.main.object(forInfoDictionaryKey: key) as? String
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let trimmed, !trimmed.isEmpty else { return nil }
        return trimmed
    }
}
