import Combine
import Foundation

@MainActor
final class AppSettingsStore: ObservableObject {
    @Published private(set) var agentAccessEnabled = false
    @Published private(set) var agentDictionaryWriteEnabled = false
    @Published private(set) var agentRecordingEnabled = false
    @Published private(set) var typingWordsPerMinute = 65
    @Published private(set) var transcriptionLanguage: String
    @Published private(set) var localDecodingProfile: LocalDecodingProfile
    @Published private(set) var selectedModelId: String
    private(set) var languageModelPreferences: [String: String] = [:]
    @Published private(set) var hotkeyPreference: HotkeyPreference
    @Published private(set) var audioInputSelection: AudioInputSelection
    @Published private(set) var boostDictationInputGain: Bool
    @Published private(set) var dictationDenoisingEnabled: Bool
    @Published private(set) var meetingVoiceLevelingEnabled: Bool
    @Published private(set) var saveDictationAudioEnabled: Bool
    @Published private(set) var saveMeetingAudioEnabled: Bool
    @Published private(set) var meetingDiarizationBackend: MeetingDiarizationBackend
    @Published private(set) var savedAudioStorageLimitGB: Int
    @Published private(set) var meetingTranscriptTimecodesEnabled: Bool
    @Published private(set) var meetingDiarizationEnabled: Bool
    @Published private(set) var meetingSystemAudioSourceMode: MeetingSystemAudioSourceMode
    @Published private(set) var meetingAudioAppSelections: [MeetingAudioAppSelection]
    @Published private(set) var appAppearanceMode: AppAppearanceMode
    @Published private(set) var openAtLogin: Bool
    @Published private(set) var developerModeOverride: DeveloperMode?
    @Published private(set) var hasAcknowledgedMeetingRecordingConsent: Bool

    private let databaseURL: URL
    private let fileManager: FileManager

    init(databaseURL: URL, fileManager: FileManager = .default) {
        self.databaseURL = databaseURL
        self.fileManager = fileManager
        self.transcriptionLanguage = VoicePenConfig.defaultLanguage
        self.localDecodingProfile = .standard
        self.selectedModelId = VoicePenConfig.modelId
        self.hotkeyPreference = .option
        self.audioInputSelection = .systemDefault
        self.boostDictationInputGain = true
        self.dictationDenoisingEnabled = false
        self.meetingVoiceLevelingEnabled = true
        self.saveDictationAudioEnabled = false
        self.saveMeetingAudioEnabled = false
        self.meetingDiarizationBackend = .nemotron
        self.savedAudioStorageLimitGB = VoicePenConfig.defaultSavedAudioStorageLimitGB
        self.meetingTranscriptTimecodesEnabled = true
        self.meetingDiarizationEnabled = false
        self.meetingSystemAudioSourceMode = .all
        self.meetingAudioAppSelections = []
        self.appAppearanceMode = .system
        self.openAtLogin = false
        self.developerModeOverride = nil
        self.hasAcknowledgedMeetingRecordingConsent = false
    }

    func load(defaultModelId: String) throws {
        let values = try withDatabase { database in
            try DatabaseMigrator.migrate(database)
            let language = try fetchValue(forKey: Self.languageKey, from: database) ?? VoicePenConfig.defaultLanguage
            let localDecodingProfile = try fetchValue(forKey: Self.localDecodingProfileKey, from: database)
            let modelId = try fetchValue(forKey: Self.selectedModelKey, from: database) ?? defaultModelId
            let languageModels = try fetchValue(forKey: Self.languageModelsKey, from: database)
            let hotkey = try fetchValue(forKey: Self.hotkeyPreferenceKey, from: database) ?? HotkeyPreference.option.rawValue
            let audioInputSelection = try fetchValue(forKey: Self.audioInputSelectionKey, from: database)
            let boostDictationInputGain =
                try fetchValue(forKey: Self.boostDictationInputGainKey, from: database)
                ?? "true"
            let dictationDenoisingEnabled =
                try fetchValue(forKey: Self.dictationDenoisingEnabledKey, from: database)
                ?? "false"
            let meetingVoiceLeveling =
                try fetchValue(forKey: Self.meetingVoiceLevelingEnabledKey, from: database)
                ?? "true"
            let saveDictationAudio =
                try fetchValue(forKey: Self.saveDictationAudioEnabledKey, from: database)
                ?? "false"
            let saveMeetingAudio =
                try fetchValue(forKey: Self.saveMeetingAudioEnabledKey, from: database)
                ?? "false"
            let savedAudioStorageLimitGB =
                try fetchValue(forKey: Self.savedAudioStorageLimitGBKey, from: database)
                ?? String(VoicePenConfig.defaultSavedAudioStorageLimitGB)
            let meetingTranscriptTimecodes =
                try fetchValue(forKey: Self.meetingTranscriptTimecodesEnabledKey, from: database)
                ?? "true"
            let meetingDiarizationBackend =
                try fetchValue(forKey: Self.meetingDiarizationBackendKey, from: database)
                ?? MeetingDiarizationBackend.nemotron.rawValue
            let meetingDiarization =
                try fetchValue(forKey: Self.meetingDiarizationEnabledKey, from: database)
                ?? "false"
            let meetingSystemAudioSourceMode =
                try fetchValue(forKey: Self.meetingSystemAudioSourceModeKey, from: database)
                ?? MeetingSystemAudioSourceMode.all.rawValue
            let meetingAudioAppSelections = try fetchValue(forKey: Self.meetingAudioAppSelectionsKey, from: database)
            let appAppearanceMode =
                try fetchValue(forKey: Self.appAppearanceModeKey, from: database)
                ?? AppAppearanceMode.system.rawValue
            let openAtLogin = try fetchValue(forKey: Self.openAtLoginKey, from: database) ?? "false"
            let developerModeOverride = try fetchValue(forKey: Self.developerModeOverrideKey, from: database)
            let meetingConsent = try fetchValue(forKey: Self.meetingConsentKey, from: database) ?? "false"
            return LoadedSettings(
                agentAccessEnabled: try fetchValue(forKey: Self.agentAccessEnabledKey, from: database) == "true",
                agentDictionaryWriteEnabled: try fetchValue(forKey: Self.agentDictionaryWriteEnabledKey, from: database) == "true",
                agentRecordingEnabled: try fetchValue(forKey: Self.agentRecordingEnabledKey, from: database) == "true",
                typingSpeed: try fetchValue(forKey: Self.typingSpeedKey, from: database),
                language: language,
                localDecodingProfile: localDecodingProfile,
                modelId: modelId,
                languageModels: languageModels,
                hotkey: hotkey,
                audioInputSelection: audioInputSelection,
                boostDictationInputGain: boostDictationInputGain,
                dictationDenoisingEnabled: dictationDenoisingEnabled,
                meetingVoiceLeveling: meetingVoiceLeveling,
                saveDictationAudio: saveDictationAudio,
                saveMeetingAudio: saveMeetingAudio,
                savedAudioStorageLimitGB: savedAudioStorageLimitGB,
                meetingTranscriptTimecodes: meetingTranscriptTimecodes,
                meetingDiarization: meetingDiarization,
                meetingDiarizationBackend: meetingDiarizationBackend,
                meetingSystemAudioSourceMode: meetingSystemAudioSourceMode,
                meetingAudioAppSelections: meetingAudioAppSelections,
                appAppearanceMode: appAppearanceMode,
                openAtLogin: openAtLogin,
                developerModeOverride: developerModeOverride,
                meetingConsent: meetingConsent
            )
        }
        agentAccessEnabled = values.agentAccessEnabled
        agentDictionaryWriteEnabled = values.agentDictionaryWriteEnabled
        agentRecordingEnabled = values.agentRecordingEnabled
        let speed = Int(values.typingSpeed ?? "") ?? 65
        typingWordsPerMinute = (1...250).contains(speed) ? speed : 65
        transcriptionLanguage = Self.normalizeLanguage(values.language)
        localDecodingProfile = Self.normalizeLocalDecodingProfile(values.localDecodingProfile)
        selectedModelId = Self.normalizeModelId(values.modelId, fallback: defaultModelId)
        languageModelPreferences =
            values.languageModels.flatMap { $0.data(using: .utf8) }
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        hotkeyPreference = Self.normalizeHotkeyPreference(values.hotkey)
        audioInputSelection = Self.normalizeAudioInputSelection(values.audioInputSelection)
        boostDictationInputGain = Self.normalizeBoolean(values.boostDictationInputGain)
        dictationDenoisingEnabled = Self.normalizeBoolean(values.dictationDenoisingEnabled)
        meetingVoiceLevelingEnabled = Self.normalizeBoolean(values.meetingVoiceLeveling)
        saveDictationAudioEnabled = Self.normalizeBoolean(values.saveDictationAudio)
        saveMeetingAudioEnabled = Self.normalizeBoolean(values.saveMeetingAudio)
        savedAudioStorageLimitGB = Self.normalizeSavedAudioStorageLimitGB(values.savedAudioStorageLimitGB)
        meetingTranscriptTimecodesEnabled = Self.normalizeBoolean(values.meetingTranscriptTimecodes)
        meetingDiarizationEnabled = Self.normalizeBoolean(values.meetingDiarization)
        meetingDiarizationBackend = Self.normalizeMeetingDiarizationBackend(values.meetingDiarizationBackend)
        meetingSystemAudioSourceMode = Self.normalizeMeetingSystemAudioSourceMode(values.meetingSystemAudioSourceMode)
        meetingAudioAppSelections = Self.normalizeMeetingAudioAppSelections(values.meetingAudioAppSelections)
        appAppearanceMode = Self.normalizeAppAppearanceMode(values.appAppearanceMode)
        openAtLogin = Self.normalizeBoolean(values.openAtLogin)
        developerModeOverride = Self.normalizeDeveloperModeOverride(values.developerModeOverride)
        hasAcknowledgedMeetingRecordingConsent = Self.normalizeBoolean(values.meetingConsent)
    }

    func updateAgentAccessEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(String(isEnabled), forKey: Self.agentAccessEnabledKey) {
            agentAccessEnabled = isEnabled
        }
    }

    func updateAgentDictionaryWriteEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(String(isEnabled), forKey: Self.agentDictionaryWriteEnabledKey) {
            agentDictionaryWriteEnabled = isEnabled
        }
    }

    func updateAgentRecordingEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(String(isEnabled), forKey: Self.agentRecordingEnabledKey) {
            agentRecordingEnabled = isEnabled
        }
    }

    func updateTranscriptionLanguage(_ language: String) throws {
        let normalizedLanguage = Self.normalizeLanguage(language)
        try persistAndApply(
            normalizedLanguage,
            forKey: Self.languageKey
        ) { transcriptionLanguage = normalizedLanguage }
    }

    var recognitionSelection: RecognitionSelection {
        RecognitionSelection(language: transcriptionLanguage, modelID: selectedModelId, rememberedModels: languageModelPreferences)
    }

    func updateRecognitionSelection(_ selection: RecognitionSelection) throws {
        let language = Self.normalizeLanguage(selection.language)
        let modelID = Self.normalizeModelId(selection.modelID, fallback: selectedModelId)
        let preferences = String(decoding: try JSONEncoder().encode(selection.rememberedModels), as: UTF8.self)
        try withDatabase { database in
            try DatabaseMigrator.migrate(database)
            try database.transaction {
                try setValue(language, forKey: Self.languageKey, in: database)
                try setValue(modelID, forKey: Self.selectedModelKey, in: database)
                try setValue(preferences, forKey: Self.languageModelsKey, in: database)
            }
        }
        languageModelPreferences = selection.rememberedModels
        transcriptionLanguage = language
        selectedModelId = modelID
    }

    func updateLocalDecodingProfile(_ profile: LocalDecodingProfile) throws {
        try persistAndApply(
            profile.rawValue,
            forKey: Self.localDecodingProfileKey
        ) { localDecodingProfile = profile }
    }

    func updateSelectedModelId(_ modelId: String) throws {
        let normalizedModelId = Self.normalizeModelId(modelId, fallback: selectedModelId)
        try persistAndApply(
            normalizedModelId,
            forKey: Self.selectedModelKey
        ) { selectedModelId = normalizedModelId }
    }

    func updateHotkeyPreference(_ preference: HotkeyPreference) throws {
        try persistAndApply(
            preference.rawValue,
            forKey: Self.hotkeyPreferenceKey
        ) { hotkeyPreference = preference }
    }

    func updateAudioInputSelection(_ selection: AudioInputSelection) throws {
        let normalizedSelection = Self.normalizeAudioInputSelection(selection)
        let encodedSelection = try Self.encodeAudioInputSelection(normalizedSelection)
        try persistAndApply(
            encodedSelection,
            forKey: Self.audioInputSelectionKey
        ) { audioInputSelection = normalizedSelection }
    }

    func updateBoostDictationInputGain(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.boostDictationInputGainKey
        ) { boostDictationInputGain = isEnabled }
    }

    func updateDictationDenoisingEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.dictationDenoisingEnabledKey
        ) { dictationDenoisingEnabled = isEnabled }
    }

    func updateMeetingVoiceLevelingEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.meetingVoiceLevelingEnabledKey
        ) { meetingVoiceLevelingEnabled = isEnabled }
    }

    func updateSaveDictationAudioEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.saveDictationAudioEnabledKey
        ) { saveDictationAudioEnabled = isEnabled }
    }

    func updateSaveMeetingAudioEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.saveMeetingAudioEnabledKey
        ) { saveMeetingAudioEnabled = isEnabled }
    }

    private static let typingSpeedKey = "activity.typingWordsPerMinute"

    func setTypingWordsPerMinute(_ value: Int) throws {
        guard (1...250).contains(value), value != typingWordsPerMinute else { return }
        try persistAndApply(String(value), forKey: Self.typingSpeedKey) {
            typingWordsPerMinute = value
        }
    }

    func updateSavedAudioStorageLimitGB(_ limit: Int) throws {
        let normalizedLimit = Self.normalizeSavedAudioStorageLimitGB(String(limit))
        try persistAndApply(
            String(normalizedLimit),
            forKey: Self.savedAudioStorageLimitGBKey
        ) { savedAudioStorageLimitGB = normalizedLimit }
    }

    func updateMeetingTranscriptTimecodesEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.meetingTranscriptTimecodesEnabledKey
        ) { meetingTranscriptTimecodesEnabled = isEnabled }
    }

    func updateMeetingDiarizationEnabled(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.meetingDiarizationEnabledKey
        ) { meetingDiarizationEnabled = isEnabled }
    }

    func updateMeetingSystemAudioSourceMode(_ mode: MeetingSystemAudioSourceMode) throws {
        try persistAndApply(
            mode.rawValue,
            forKey: Self.meetingSystemAudioSourceModeKey
        ) { meetingSystemAudioSourceMode = mode }
    }

    func updateMeetingAudioAppSelections(_ selections: [MeetingAudioAppSelection]) throws {
        let normalizedSelections = Self.normalizeMeetingAudioAppSelections(selections)
        let encodedSelections = try Self.encodeMeetingAudioAppSelections(normalizedSelections)
        try persistAndApply(
            encodedSelections,
            forKey: Self.meetingAudioAppSelectionsKey
        ) { meetingAudioAppSelections = normalizedSelections }
    }

    func updateOpenAtLogin(_ isEnabled: Bool) throws {
        try persistAndApply(
            String(isEnabled),
            forKey: Self.openAtLoginKey
        ) { openAtLogin = isEnabled }
    }

    func updateAppAppearanceMode(_ mode: AppAppearanceMode) throws {
        try persistAndApply(
            mode.rawValue,
            forKey: Self.appAppearanceModeKey
        ) { appAppearanceMode = mode }
    }

    func updateDeveloperModeOverride(_ mode: DeveloperMode) throws {
        try persistAndApply(
            mode.rawValue,
            forKey: Self.developerModeOverrideKey
        ) { developerModeOverride = mode }
    }

    func updateMeetingRecordingConsentAcknowledged(_ isAcknowledged: Bool) throws {
        try persistAndApply(
            String(isAcknowledged),
            forKey: Self.meetingConsentKey
        ) { hasAcknowledgedMeetingRecordingConsent = isAcknowledged }
    }

    private func withDatabase<T>(_ body: (SQLiteConnection) throws -> T) throws -> T {
        let database = try SQLiteConnection.open(
            at: databaseURL,
            fileManager: fileManager,
            makeError: AppSettingsStoreError.sqlite
        )
        return try body(database)
    }

    private func persistAndApply(_ value: String, forKey key: String, apply: () -> Void) throws {
        try withDatabase { database in
            try DatabaseMigrator.migrate(database)
            try setValue(value, forKey: key, in: database)
        }
        apply()
    }

    private func fetchValue(forKey key: String, from database: SQLiteConnection) throws -> String? {
        let statement = try database.prepare("SELECT value FROM app_settings WHERE key = ? LIMIT 1;")

        statement.bindText(key, at: 1)

        guard try statement.step() == .row else {
            return nil
        }

        return statement.optionalString(at: 0)
    }

    private func setValue(_ value: String, forKey key: String, in database: SQLiteConnection) throws {
        let statement = try database.prepare("INSERT OR REPLACE INTO app_settings (key, value) VALUES (?, ?);")

        statement.bindText(key, at: 1)
        statement.bindText(value, at: 2)
        try statement.stepDone()
    }

    private static func normalizeLanguage(_ language: String) -> String {
        let normalizedLanguage = language.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return supportedLanguages.contains(where: { $0.code == normalizedLanguage })
            ? normalizedLanguage
            : VoicePenConfig.defaultLanguage
    }

    private static func normalizeLocalDecodingProfile(_ value: String?) -> LocalDecodingProfile {
        guard let value else { return .standard }
        return LocalDecodingProfile(
            rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines)
        ) ?? .standard
    }

    private static func normalizeModelId(_ modelId: String, fallback: String) -> String {
        let normalizedModelId = modelId.trimmingCharacters(in: .whitespacesAndNewlines)
        return normalizedModelId.isEmpty ? fallback : normalizedModelId
    }

    private static func normalizeHotkeyPreference(_ preference: String) -> HotkeyPreference {
        HotkeyPreference(rawValue: preference.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .option
    }

    private static func normalizeAudioInputSelection(_ value: String?) -> AudioInputSelection {
        guard
            let value,
            let data = value.data(using: .utf8),
            let storedSelection = try? JSONDecoder().decode(StoredAudioInputSelection.self, from: data)
        else {
            return .systemDefault
        }

        switch storedSelection.mode {
        case .systemDefault:
            return .systemDefault
        case .device:
            guard
                let uid = storedSelection.uid?.trimmingCharacters(in: .whitespacesAndNewlines),
                let name = storedSelection.name?.trimmingCharacters(in: .whitespacesAndNewlines)
            else {
                return .systemDefault
            }
            return AudioInputSelection.device(uid: uid, name: name).normalized
        }
    }

    private static func normalizeAudioInputSelection(_ selection: AudioInputSelection) -> AudioInputSelection {
        selection.normalized
    }

    private static func encodeAudioInputSelection(_ selection: AudioInputSelection) throws -> String {
        let storedSelection: StoredAudioInputSelection
        switch selection {
        case .systemDefault:
            storedSelection = StoredAudioInputSelection(mode: .systemDefault, uid: nil, name: nil)
        case let .device(uid, name):
            storedSelection = StoredAudioInputSelection(mode: .device, uid: uid, name: name)
        }
        let data = try JSONEncoder().encode(storedSelection)
        return String(decoding: data, as: UTF8.self)
    }

    private static func normalizeBoolean(_ value: String) -> Bool {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes":
            return true
        default:
            return false
        }
    }

    private static func normalizeSavedAudioStorageLimitGB(_ value: String) -> Int {
        guard let limit = Int(value.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return VoicePenConfig.defaultSavedAudioStorageLimitGB
        }

        return min(
            max(limit, VoicePenConfig.minimumSavedAudioStorageLimitGB),
            VoicePenConfig.maximumSavedAudioStorageLimitGB
        )
    }

    private static func normalizeDeveloperModeOverride(_ value: String?) -> DeveloperMode? {
        guard let value else { return nil }
        return DeveloperMode(rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func normalizeMeetingSystemAudioSourceMode(_ value: String) -> MeetingSystemAudioSourceMode {
        MeetingSystemAudioSourceMode(rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .all
    }

    private static func normalizeAppAppearanceMode(_ value: String) -> AppAppearanceMode {
        AppAppearanceMode(rawValue: value.trimmingCharacters(in: .whitespacesAndNewlines)) ?? .system
    }

    private static func normalizeMeetingDiarizationBackend(_ value: String) -> MeetingDiarizationBackend {
        let normalized = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return MeetingDiarizationBackend(rawValue: normalized) ?? .nemotron
    }

    private static func normalizeMeetingAudioAppSelections(_ value: String?) -> [MeetingAudioAppSelection] {
        guard
            let value,
            let data = value.data(using: .utf8),
            let selections = try? JSONDecoder().decode([MeetingAudioAppSelection].self, from: data)
        else {
            return []
        }
        return normalizeMeetingAudioAppSelections(selections)
    }

    private static func normalizeMeetingAudioAppSelections(
        _ selections: [MeetingAudioAppSelection]
    ) -> [MeetingAudioAppSelection] {
        var seen = Set<String>()
        var normalizedSelections: [MeetingAudioAppSelection] = []
        for selection in selections {
            let normalizedSelection = MeetingAudioAppSelection(
                displayName: selection.displayName,
                bundleIdentifier: selection.bundleIdentifier
            )
            guard normalizedSelection.isValid, seen.insert(normalizedSelection.bundleIdentifier).inserted else {
                continue
            }
            normalizedSelections.append(normalizedSelection)
        }
        return normalizedSelections
    }

    private static func encodeMeetingAudioAppSelections(_ selections: [MeetingAudioAppSelection]) throws -> String {
        let data = try JSONEncoder().encode(selections)
        return String(decoding: data, as: UTF8.self)
    }

    static let supportedLanguages: [TranscriptionLanguage] = [
        TranscriptionLanguage(code: "auto", name: "Auto-detect"),
        TranscriptionLanguage(code: "system", name: "System language"),
        TranscriptionLanguage(code: "ru", name: "Russian"),
        TranscriptionLanguage(code: "en", name: "English")
    ]
    static let supportedLocalDecodingProfiles = LocalDecodingProfile.allCases

    private static let languageKey = "transcription.language"
    private static let localDecodingProfileKey = "transcription.decodingProfile"
    private static let selectedModelKey = "transcription.selectedModelId"
    private static let languageModelsKey = "transcription.languageModels"
    private static let audioInputSelectionKey = "audio.inputSelection"
    private static let boostDictationInputGainKey = "audio.boostDictationInputGain"
    private static let dictationDenoisingEnabledKey = "audio.dictationDenoisingEnabled"
    private static let meetingVoiceLevelingEnabledKey = "audio.meetingVoiceLevelingEnabled"
    private static let saveDictationAudioEnabledKey = "audio.saveDictationAudioEnabled"
    private static let saveMeetingAudioEnabledKey = "audio.saveMeetingAudioEnabled"
    private static let savedAudioStorageLimitGBKey = "audio.savedAudioStorageLimitGB"
    private static let meetingTranscriptTimecodesEnabledKey = "meeting.transcriptTimecodesEnabled"
    private static let meetingDiarizationBackendKey = "meeting.diarizationBackend"
    private static let meetingDiarizationEnabledKey = "meeting.diarizationEnabled"
    private static let meetingSystemAudioSourceModeKey = "meeting.systemAudioSourceMode"
    private static let meetingAudioAppSelectionsKey = "meeting.systemAudioAppSelections"
    private static let appAppearanceModeKey = "app.appearanceMode"
    private static let hotkeyPreferenceKey = "hotkey.preference"
    private static let openAtLoginKey = "app.openAtLogin"
    private static let developerModeOverrideKey = "developer.modeOverride"
    private static let agentAccessEnabledKey = "agents.accessEnabled"
    private static let agentDictionaryWriteEnabledKey = "agents.dictionaryWriteEnabled"
    private static let agentRecordingEnabledKey = "agents.recordingEnabled"
    private static let meetingConsentKey = "meeting.recordingConsentAcknowledged"
}

struct TranscriptionLanguage: Identifiable, Equatable {
    var id: String { code }
    let code: String
    let name: String

    var displayName: String {
        "\(name) (\(code))"
    }
}

private struct LoadedSettings {
    let agentAccessEnabled: Bool
    let agentDictionaryWriteEnabled: Bool
    let agentRecordingEnabled: Bool
    let typingSpeed: String?
    let language: String
    let localDecodingProfile: String?
    let modelId: String
    let languageModels: String?
    let hotkey: String
    let audioInputSelection: String?
    let boostDictationInputGain: String
    let dictationDenoisingEnabled: String
    let meetingVoiceLeveling: String
    let saveDictationAudio: String
    let saveMeetingAudio: String
    let savedAudioStorageLimitGB: String
    let meetingTranscriptTimecodes: String
    let meetingDiarization: String
    let meetingDiarizationBackend: String
    let meetingSystemAudioSourceMode: String
    let meetingAudioAppSelections: String?
    let appAppearanceMode: String
    let openAtLogin: String
    let developerModeOverride: String?
    let meetingConsent: String
}

private struct StoredAudioInputSelection: Codable {
    enum Mode: String, Codable {
        case systemDefault
        case device
    }

    let mode: Mode
    let uid: String?
    let name: String?
}

nonisolated enum AppAppearanceMode: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system:
            return "System"
        case .light:
            return "Light"
        case .dark:
            return "Dark"
        }
    }
}

private enum AppSettingsStoreError: LocalizedError {
    case sqlite(String)

    var errorDescription: String? {
        switch self {
        case let .sqlite(message):
            return "Settings database error: \(message)"
        }
    }
}
