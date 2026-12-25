import AppKit
import Combine
import CoreAudio
import Foundation
import UniformTypeIdentifiers

@MainActor
protocol UserPromptPresenter {
    func showAlert(
        messageText: String,
        informativeText: String,
        style: NSAlert.Style,
        buttons: [String],
        activateBeforeShowing: Bool
    ) -> NSApplication.ModalResponse
}

@MainActor
final class NSAlertUserPromptPresenter: UserPromptPresenter {
    func showAlert(
        messageText: String,
        informativeText: String,
        style: NSAlert.Style,
        buttons: [String],
        activateBeforeShowing: Bool = false
    ) -> NSApplication.ModalResponse {
        if activateBeforeShowing {
            NSApplication.shared.activate(ignoringOtherApps: true)
        }

        let alert = NSAlert()
        alert.messageText = messageText
        alert.informativeText = informativeText
        alert.alertStyle = style
        buttons.forEach { alert.addButton(withTitle: $0) }
        return alert.runModal()
    }

}

@MainActor
struct AppControllerStartTasks {
    let permissions: Task<Void, Never>?
    let modelWarmup: Task<Void, Never>?
    let meetingDiarizationModelWarmup: Task<Void, Never>?
    let retiredGigaAMCleanup: Task<Void, Never>?

    static let empty = AppControllerStartTasks(
        permissions: nil,
        modelWarmup: nil,
        meetingDiarizationModelWarmup: nil,
        retiredGigaAMCleanup: nil
    )
}

struct MainWindowNavigationRequest: Equatable {
    let id: UUID
    let destination: MainWindowDestination
    let entryID: UUID?

    var meetingID: UUID? { destination == .meetings ? entryID : nil }
    var dictationID: UUID? { destination == .history ? entryID : nil }

    init(id: UUID = UUID(), destination: MainWindowDestination, entryID: UUID? = nil) {
        self.id = id
        self.destination = destination
        self.entryID = entryID
    }
}

enum MainWindowDestination: Equatable {
    case settings
    case meetings
    case history
    case models
}

enum DictationRuntimeState: Equatable {
    case idle
    case starting
    case recording
    case transcribing
}

@MainActor
final class AppController: ObservableObject {
    @Published var appState: AppState = .starting
    @Published var lastRawText: String = ""
    @Published var lastFinalText: String = ""
    @Published var errorMessage: String?
    @Published var modelDownloadProgress: Double?
    @Published var meetingDiarizationModelDownloadProgress: Double?
    @Published var modelRuntimeState: ModelRuntimeState = .notLoaded
    @Published var meetingDiarizationModelRuntimeState: ModelRuntimeState = .notLoaded
    @Published var meetingElapsedTime: TimeInterval = 0
    @Published var meetingSourceStatus: MeetingSourceStatus = .idle
    @Published var meetingProcessingProgress: MeetingProcessingProgress?
    @Published private(set) var audioInputSelection: AudioInputSelection = .systemDefault
    @Published private(set) var audioInputDeviceOptions: [AudioInputDeviceOption] = []
    @Published private(set) var isSelectedAudioInputAvailable = false
    @Published private(set) var mainWindowNavigationRequest: MainWindowNavigationRequest?
    @Published private(set) var userConfigLoadResult = UserConfigLoadResult(config: UserConfig())
    @Published private(set) var modelManifest: ModelManifest
    @Published private(set) var dictationRuntimeState: DictationRuntimeState = .idle

    private let paths: AppPaths
    private let pipeline: DictationPipeline
    private let meetingPipeline: MeetingPipeline?
    private let hotkey: PushToTalkHotkeyClient
    private let permissions: PermissionsClient
    let dictionaryStore: DictionaryStore
    private let inserter: TextInsertionClient
    private let clipboard: TextPasteboard
    private let overlay: OverlayPresenter
    private let transcriptionCancellationKeyMonitor: TranscriptionCancellationKeyMonitor
    private let modelDownloader: ModelDownloadClient
    private let modelWarmupClient: ModelWarmupClient?
    let mediaTranscriber: TranscriptionClient?
    private let gigaAMDiagnosticsStore: NativeTranscriptionDiagnosticsStore?
    private let meetingDiarizationModelManager: MeetingDiarizationModelManaging?
    private let launchAtLogin: LaunchAtLoginClient
    private let userPrompts: UserPromptPresenter
    private let meetingRecordingReminderPresenter: MeetingRecordingReminderPresenter
    private let environmentSettingsStore: AppEnvironmentSettingsStore
    private let meetingRunningApplicationBundleIdentifiersProvider: () -> Set<String>
    private let modelDownloadTimeout: Duration
    private let modelWarmupTimeout: Duration
    private let meetingCaptureStartTimeout: Duration
    private let meetingMaximumRecordingDuration: TimeInterval
    private let meetingProcessingTimeout: Duration
    private let waitForMeetingProcessingTimeout: @Sendable (Duration) async throws -> Void
    private let audioInputDeviceProvider: AudioInputDeviceProviding
    private let audioInputSelectionCoordinator: AudioInputSelectionCoordinator
    private let appVersionProvider: () -> String
    private let retiredModelCleanup: () throws -> Void
    private let retiredModelCleanupFailureHandler: (Error) -> Void
    let historyStore: VoiceHistoryStore
    let meetingHistoryStore: MeetingHistoryStore?
    lazy var quickHistory = QuickHistoryController(controller: self)
    let settingsStore: AppSettingsStore

    private var didStart = false
    private var transcriptionTask: Task<Void, Never>?
    private var isShowingMissingModelPrompt = false
    private var recordingStartTask: Task<Void, Never>?
    private var activeRecordingStartID: UUID?
    private var pendingStopAfterRecordingStart: ContinuousClock.Instant?
    private var recordingPrepareTask: Task<Void, Never>?
    private var activeTranscriptionID: UUID?
    private var activeTranscriptionHistoryEntryID: VoiceHistoryEntry.ID?
    private var didHandleCurrentTranscriptionCancellation = false
    private var isWaitingForCustomShortcut = false
    private var accessibilityPermissionPollingTask: Task<Void, Never>?
    private var audioInputDeviceObservation: AudioInputDeviceObservation?
    private var displayedAudioInputs: AudioInputDeviceSnapshot?
    private var appActivationObserver: AnyCancellable?
    private var workspaceWakeObserver: AnyCancellable?
    private weak var meetingMicrophoneCapture: CoreAudioMicrophoneCapture?
    private lazy var modelRuntimeStore: AppModelRuntimeStore = {
        AppModelRuntimeStore(environment: modelRuntimeStoreEnvironment)
    }()

    private static let microphonePermissionRequiredMessage = "Microphone permission is required to record dictation audio locally."
    private static let accessibilityPermissionRequiredMessage = "Text insertion permission is required so VoicePen can paste text into the active app."

    private(set) lazy var meetingStore: MeetingRecordingStore = {
        let store = MeetingRecordingStore(
            environment: MeetingRecordingStore.Environment(
                meetingPipeline: meetingPipeline,
                meetingHistoryStore: meetingHistoryStore,
                permissions: permissions,
                settingsStore: settingsStore,
                userPrompts: userPrompts,
                recordingReminderPresenter: meetingRecordingReminderPresenter,
                captureStartTimeout: meetingCaptureStartTimeout,
                maximumRecordingDuration: meetingMaximumRecordingDuration,
                recordingReminderLeadTime: VoicePenConfig.meetingRecordingReminderLeadTime,
                processingTimeout: meetingProcessingTimeout,
                waitForProcessingTimeout: waitForMeetingProcessingTimeout,
                runningApplicationBundleIdentifiersProvider: meetingRunningApplicationBundleIdentifiersProvider,
                canStartMeetingRecording: { [weak self] in
                    self?.canStartMeetingRecording ?? false
                },
                getAppState: { [weak self] in
                    self?.appState ?? .starting
                },
                setAppState: { [weak self] state in
                    self?.appState = state
                },
                setErrorMessage: { [weak self] message in
                    self?.errorMessage = message
                },
                setElapsedTime: { [weak self] elapsedTime in
                    self?.meetingElapsedTime = elapsedTime
                },
                setSourceStatus: { [weak self] status in
                    self?.meetingSourceStatus = status
                },
                setProcessingProgress: { [weak self] progress in
                    self?.meetingProcessingProgress = progress
                },
                presentError: { [weak self] error in
                    self?.setError(error)
                },
                refreshBaseState: { [weak self] in
                    self?.updateStateAfterModelChange()
                }
            )
        )
        store.onPendingRecording = { [weak self] entry in
            self?.offerMeetingDownload(entry)
        }
        return store
    }()

    var recommendedModel: ModelManifestModel {
        modelManifest.recommendedModel
    }

    var selectedModel: ModelManifestModel {
        modelManifest.compatibleModels.first { $0.id == settingsStore.selectedModelId }
            ?? recommendedModel
    }

    var dictionaryURL: URL {
        paths.dictionaryURL
    }

    var historyURL: URL {
        paths.historyURL
    }

    func savedAudioUsage() async -> String? {
        let archive = SavedAudioArchive(paths: paths)
        return await Task.detached(priority: .utility) {
            try? archive.usageLabel()
        }.value
    }

    var savedAudioDirectory: URL {
        paths.savedAudioDirectory
    }

    var userConfigURL: URL {
        environmentSettingsStore.userConfigURL
    }

    var latestTranscriptionText: String {
        let candidates = [
            lastFinalText,
            lastRawText,
            historyStore.entries.first?.bestText ?? ""
        ]

        return
            candidates
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty } ?? ""
    }

    var hasLatestTranscriptionText: Bool {
        !latestTranscriptionText.isEmpty
    }

    var canStartMeetingRecording: Bool {
        (appState == .ready || appState == .missingModel || appState == .missingAccessibilityPermission)
            && dictationRuntimeState == .idle
    }

    var canStartDictation: Bool {
        (appState == .ready || appState == .meetingRecording || appState == .meetingProcessing)
            && dictationRuntimeState == .idle
            && !isDownloadingModel
    }

    var isDictationStarting: Bool {
        dictationRuntimeState == .starting
    }

    private(set) var insertionFeedbackID: UUID?

    func recordingLevel() -> Double { pipeline.recordingLevel() }

    var isDictationRecording: Bool {
        dictationRuntimeState == .recording
    }

    var isDictationTranscribing: Bool {
        dictationRuntimeState == .transcribing
    }

    var canCancelDictationTranscription: Bool {
        isDictationTranscribing
    }

    private var isMeetingCaptureActive: Bool {
        appState == .meetingRecording || appState == .meetingProcessing
    }

    var userModelsDirectory: URL {
        paths.userModelsDirectory
    }

    var userModelDirectory: URL {
        paths.userModelDirectory(for: selectedModel.id)
    }

    var isModelInstalled: Bool { isInstalledModel(selectedModel) }

    func isInstalledModel(_ model: ModelManifestModel) -> Bool {
        switch model.backendKind {
        case .whisperCpp, .gigaAM, .nemotron:
            model.isInstalled(paths: paths)
        case .unsupported:
            paths.existingModelDirectory(for: model.id) != nil
        }
    }

    var modelAccelerationStatus: ModelAccelerationStatus {
        ModelAccelerationStatus.inspect(model: selectedModel, paths: paths)
    }

    var recognitionCapabilities: RecognitionCapabilities { RecognitionCapabilities(model: selectedModel) }

    var modelDiagnosticsText: String {
        let status = modelAccelerationStatus
        var lines = [
            "VoicePen Model Diagnostics",
            "Model: \(selectedModel.displayName)",
            "Model ID: \(selectedModel.id)",
            "Languages: \(selectedModel.languageSupportLabel)",
            "Backend: \(selectedModel.sourceKind)",
            "Version: \(selectedModel.version)",
            "Size: \(selectedModel.sizeLabel)",
            "Meeting timecodes: \(RecognitionCapabilities(model: selectedModel).timestamps ? "Supported" : "Unsupported")",
            "Installed: \(isModelInstalled ? "yes" : "no")",
            "Acceleration: \(status.accelerationSummary)",
            "\(status.model.displayName): \(artifactDiagnostics(status.model))"
        ]

        lines += status.companionArtifacts.map { artifact in
            "\(artifact.displayName): \(artifactDiagnostics(artifact))"
        }
        lines += [
            "Saved language: \(settingsStore.transcriptionLanguage)",
            "Effective language: \(recognitionCapabilities.effectiveLanguage(settingsStore.transcriptionLanguage))",
            "Saved decoding: \(settingsStore.localDecodingProfile.rawValue)",
            "Effective decoding: \(recognitionCapabilities.effectiveDecoding(settingsStore.localDecodingProfile))"
        ]
        if selectedModel.backendKind == .nemotron {
            lines += [
                "Runtime package: \(selectedModel.runtimePackageID ?? "unknown")", "Required stages: host frontend, Metal encoder, host RNN-T",
                "Recognition: complete offline English input"
            ]
            if let actual = gigaAMDiagnosticsStore?.snapshot(modelID: selectedModel.id) {
                lines += ["Actual native backend: \(actual.nativeBackend)", "Input samples: \(actual.inputSampleCount)"]
            }
        }
        if selectedModel.backendKind == .gigaAM {
            lines += [
                "Package: \(selectedModel.runtimePackageID ?? "unaccepted")", "Required stages: host frontend, Metal encoder, host RNN-T",
                "Window policy: at most 25 seconds including about 2 seconds of context per side", "Output: text and token timestamps for Meeting timecodes"
            ]
            if let actual = gigaAMDiagnosticsStore?.snapshot(modelID: selectedModel.id) {
                lines += [
                    "Last execution package: \(actual.packageID)", "Actual native backend: \(actual.nativeBackend)", "Input samples: \(actual.inputSampleCount)",
                    "Native stages, ms: frontend=\(actual.frontendMilliseconds), encoder=\(actual.encoderMilliseconds), RNN-T=\(actual.decodingMilliseconds)"
                ]
            }
        }

        if let timings = historyStore.entries.first?.timings {
            lines.append("Latest session timings:")
            lines += timingDiagnostics(timings)
        }

        return lines.joined(separator: "\n")
    }

    var hasDownloadedModelFiles: Bool {
        FileManager.default.fileExists(atPath: userModelDirectory.path)
    }

    var microphonePermissionTitle: String {
        switch permissions.microphonePermissionStatus {
        case .authorized:
            return "Allowed"
        case .notDetermined:
            return "Not requested"
        case .denied:
            return "Denied"
        }
    }

    var accessibilityPermissionTitle: String {
        permissions.hasAccessibilityPermission ? "Allowed" : "Missing"
    }

    var systemAudioPermissionTitle: String {
        if appState == .missingSystemAudioPermission || !permissions.hasSystemAudioRecordingPermission {
            return "Missing"
        }

        return "Requested on start"
    }

    var runningBundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "Unknown"
    }

    var runningAppPath: String {
        Bundle.main.bundleURL.path
    }

    var menuBarSystemImage: String {
        switch appState {
        case .meetingRecording:
            "record.circle.fill"
        case .meetingProcessing, .downloadingModel, .preparingModel:
            "waveform"
        case .missingMicrophonePermission, .missingAccessibilityPermission, .missingSystemAudioPermission, .missingModel, .error:
            "exclamationmark.triangle.fill"
        default:
            "mic.fill"
        }
    }

    init(
        paths: AppPaths,
        pipeline: DictationPipeline,
        meetingPipeline: MeetingPipeline? = nil,
        hotkey: PushToTalkHotkeyClient,
        permissions: PermissionsClient,
        dictionaryStore: DictionaryStore,
        inserter: TextInsertionClient,
        clipboard: TextPasteboard = NSPasteboard.general,
        overlay: OverlayPresenter,
        transcriptionCancellationKeyMonitor: TranscriptionCancellationKeyMonitor,
        modelDownloader: ModelDownloadClient,
        modelWarmupClient: ModelWarmupClient? = nil,
        mediaTranscriber: TranscriptionClient? = nil,
        gigaAMDiagnosticsStore: NativeTranscriptionDiagnosticsStore? = nil,
        meetingDiarizationModelManager: MeetingDiarizationModelManaging? = nil,
        launchAtLogin: LaunchAtLoginClient? = nil,
        userPrompts: UserPromptPresenter,
        meetingRecordingReminderPresenter: MeetingRecordingReminderPresenter = NoOpMeetingRecordingReminderPresenter(),
        environmentSettingsStore: AppEnvironmentSettingsStore? = nil,
        meetingRunningApplicationBundleIdentifiersProvider: @escaping () -> Set<String> = {
            Set(NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier))
        },
        modelDownloadTimeout: Duration = VoicePenConfig.modelDownloadTimeout,
        modelWarmupTimeout: Duration = VoicePenConfig.modelWarmupTimeout,
        meetingCaptureStartTimeout: Duration = VoicePenConfig.meetingCaptureStartTimeout,
        meetingMaximumRecordingDuration: TimeInterval = VoicePenConfig.meetingMaximumRecordingDuration,
        meetingProcessingTimeout: Duration = VoicePenConfig.meetingProcessingTimeout,
        waitForMeetingProcessingTimeout: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        audioInputDeviceProvider: AudioInputDeviceProviding = CoreAudioInputDeviceProvider(),
        audioInputSelectionCoordinator: AudioInputSelectionCoordinator? = nil,
        appVersionProvider: @escaping () -> String = { VoicePenConfig.appVersion },
        retiredModelCleanup: (() throws -> Void)? = nil,
        retiredModelCleanupFailureHandler: @escaping (Error) -> Void = { error in
            AppLogger.error("Failed to remove retired transcription model: \(error.localizedDescription)")
        },
        historyStore: VoiceHistoryStore,
        meetingHistoryStore: MeetingHistoryStore? = nil,
        settingsStore: AppSettingsStore,
        modelManifest: ModelManifest
    ) {
        self.paths = paths
        self.pipeline = pipeline
        self.meetingPipeline = meetingPipeline
        self.hotkey = hotkey
        self.permissions = permissions
        self.dictionaryStore = dictionaryStore
        self.inserter = inserter
        self.clipboard = clipboard
        self.overlay = overlay
        self.transcriptionCancellationKeyMonitor = transcriptionCancellationKeyMonitor
        self.modelDownloader = modelDownloader
        self.modelWarmupClient = modelWarmupClient
        self.mediaTranscriber = mediaTranscriber
        self.gigaAMDiagnosticsStore = gigaAMDiagnosticsStore
        self.meetingDiarizationModelManager = meetingDiarizationModelManager
        self.launchAtLogin = launchAtLogin ?? NoOpLaunchAtLoginClient()
        self.userPrompts = userPrompts
        self.meetingRecordingReminderPresenter = meetingRecordingReminderPresenter
        self.environmentSettingsStore = environmentSettingsStore ?? AppEnvironmentSettingsStore()
        self.meetingRunningApplicationBundleIdentifiersProvider = meetingRunningApplicationBundleIdentifiersProvider
        self.modelDownloadTimeout = modelDownloadTimeout
        self.modelWarmupTimeout = modelWarmupTimeout
        self.meetingCaptureStartTimeout = meetingCaptureStartTimeout
        self.meetingMaximumRecordingDuration = meetingMaximumRecordingDuration
        self.meetingProcessingTimeout = meetingProcessingTimeout
        self.waitForMeetingProcessingTimeout = waitForMeetingProcessingTimeout
        self.audioInputDeviceProvider = audioInputDeviceProvider
        self.audioInputSelectionCoordinator =
            audioInputSelectionCoordinator
            ?? AudioInputSelectionCoordinator(
                provider: audioInputDeviceProvider,
                selection: settingsStore.audioInputSelection
            )
        self.appVersionProvider = appVersionProvider
        self.retiredModelCleanup =
            retiredModelCleanup
            ?? {
                try paths.removeUserModelDirectory(for: VoicePenConfig.retiredTranscriptionModelId)
            }
        self.retiredModelCleanupFailureHandler = retiredModelCleanupFailureHandler
        self.historyStore = historyStore
        self.meetingHistoryStore = meetingHistoryStore
        self.settingsStore = settingsStore
        self.modelManifest = modelManifest
        pipeline.setDictationInputGainEligibility { [weak self] in
            self?.appState != .meetingRecording
        }
        refreshAudioInputDevices()
        self.meetingPipeline?.setProcessingProgressHandler { [weak self] progress in
            self?.meetingProcessingProgress = progress
        }
    }

    private var modelRuntimeStoreEnvironment: AppModelRuntimeStore.Environment {
        let modelManifest = modelManifest
        let settingsStore = settingsStore
        let modelDownloader = modelDownloader
        let modelWarmupClient = modelWarmupClient
        let meetingDiarizationModelManager = meetingDiarizationModelManager
        let paths = paths
        let modelDownloadTimeout = modelDownloadTimeout
        let modelWarmupTimeout = modelWarmupTimeout

        return AppModelRuntimeStore.Environment(
            selectedModel: { [settingsStore, modelManifest] in
                modelManifest.compatibleModels.first { $0.id == settingsStore.selectedModelId }
                    ?? modelManifest.recommendedModel
            },
            transcriptionLanguage: { [settingsStore] in
                TranscriptionLanguageResolver.resolve(settingsStore.transcriptionLanguage)
            },
            modelDownloader: { modelDownloader },
            modelWarmupClient: { modelWarmupClient },
            meetingDiarizationModelManager: { meetingDiarizationModelManager },
            isModelInstalled: { [weak self] in self?.isModelInstalled ?? false },
            isMeetingDiarizationModelInstalled: { [weak self] in self?.isMeetingDiarizationModelInstalled ?? false },
            isMeetingDiarizationEnabled: { [weak self, settingsStore] in
                settingsStore.meetingDiarizationEnabled && self?.recognitionCapabilities.timestamps == true
            },
            canStartDictationRuntime: { [weak self] in self?.dictationRuntimeState == .idle },
            canScheduleLifecycleModelWarmup: { [weak self] in
                guard let self else { return false }
                let isDownloadingModelState: Bool
                switch appState {
                case .downloadingModel, .preparingModel:
                    isDownloadingModelState = true
                default:
                    isDownloadingModelState = false
                }
                return appState != .meetingRecording && appState != .meetingProcessing && dictationRuntimeState == .idle && !isDownloadingModelState
            },
            canDeleteModelFiles: { [weak self] in
                guard let self else { return false }
                let isDownloadingModelState: Bool
                switch appState {
                case .downloadingModel, .preparingModel:
                    isDownloadingModelState = true
                default:
                    isDownloadingModelState = false
                }
                return !isDownloadingModelState && appState != .meetingRecording && appState != .meetingProcessing && dictationRuntimeState == .idle
            },
            canDeleteMeetingDiarizationModelFiles: { [weak self] in
                guard let self else { return false }
                let isDownloadingModelState: Bool
                switch appState {
                case .downloadingModel, .preparingModel:
                    isDownloadingModelState = true
                default:
                    isDownloadingModelState = false
                }
                return !isDownloadingModelState && appState != .meetingRecording && appState != .meetingProcessing && dictationRuntimeState == .idle
            },
            userModelDirectory: { [weak self, paths] in
                self?.userModelDirectory ?? paths.userModelDirectory
            },
            meetingDiarizationModelDirectory: { [meetingDiarizationModelManager, paths] in
                meetingDiarizationModelManager?.modelDirectory ?? paths.diarizationModelsDirectory
            },
            modelDownloadTimeout: { modelDownloadTimeout },
            modelWarmupTimeout: { modelWarmupTimeout },
            lifecycleWarmupCooldown: { VoicePenConfig.modelWarmupLifecycleCooldown },
            setAppState: { [weak self] state in
                guard let self, !appState.showsMeetingRecordingPanel else { return }
                appState = state
            },
            setModelRuntimeState: { [weak self] in self?.modelRuntimeState = $0 },
            setMeetingDiarizationModelRuntimeState: { [weak self] in self?.meetingDiarizationModelRuntimeState = $0 },
            setModelDownloadProgress: { [weak self] in self?.modelDownloadProgress = $0 },
            setMeetingDiarizationModelDownloadProgress: { [weak self] in
                self?.meetingDiarizationModelDownloadProgress = $0
            },
            setErrorMessage: { [weak self] in self?.errorMessage = $0 },
            showOverlay: { [weak self] in self?.overlay.show($0) },
            hideOverlayAfter: { [weak self] in self?.overlay.hide(after: $0) },
            updateStateAfterModelChange: { [weak self] in
                guard let self, !appState.showsMeetingRecordingPanel else { return }
                updateStateAfterModelChange()
            },
            updateStateAfterIncompleteModelDownload: { [weak self] in
                guard let self, !appState.showsMeetingRecordingPanel else { return }
                updateStateAfterIncompleteModelDownload()
            },
            cleanupRetiredGigaAM: { [weak self] in await self?.cleanupRetiredGigaAM() },
            setError: { [weak self] in self?.setError($0) }
        )
    }

    deinit {
        recordingPrepareTask?.cancel()
        audioInputDeviceObservation?.cancel()
    }

    static func live(
        paths: AppPaths = AppPaths(), modelManifest: ModelManifest? = nil, userConfigStore: UserConfigStore? = nil,
        permissions: PermissionsClient = LivePermissionsClient(), userPrompts: UserPromptPresenter = NSAlertUserPromptPresenter(),
        dictationRecorder: AudioRecordingClient? = nil,
        meetingRecorder: MeetingRecordingClient? = nil, meetingTranscriber: TranscriptionClient? = nil,
        enableMeetingStreaming: Bool = true
    ) -> AppController {
        let modelManifest = modelManifest ?? LocalModelManifestStore().loadManifestOrDefault()
        let recommendedModel = modelManifest.recommendedModel
        let dictionaryStore = DictionaryStore(dictionaryURL: paths.dictionaryURL)
        let historyStore = VoiceHistoryStore(historyURL: paths.historyURL)
        let meetingHistoryStore = MeetingHistoryStore(databaseURL: paths.databaseURL)
        let settingsStore = AppSettingsStore(databaseURL: paths.databaseURL)
        let audioInputDeviceProvider = CoreAudioInputDeviceProvider()
        let audioInputSelectionCoordinator = AudioInputSelectionCoordinator(
            provider: audioInputDeviceProvider
        )
        let dictationMicrophoneCapture = CoreAudioMicrophoneCapture(
            inputDeviceResolver: audioInputSelectionCoordinator
        )
        let recorder =
            dictationRecorder
            ?? LiveAudioRecordingClient(
                tempDirectory: paths.tempAudioDirectory,
                microphoneCapture: dictationMicrophoneCapture
            )
        let overlay = BottomOverlayWindowController(recordingWaveformProvider: {
            recorder.currentWaveform()
        })
        let microphoneDenoiser = RNNoiseAudioDenoiser(
            modelURL: RNNoiseAudioDenoiser.bundledModelURL()
        )
        if microphoneDenoiser == nil {
            AppLogger.info("Microphone noise suppression is unavailable because the RNNoise model is missing.")
        }
        let denoiserProvider: @MainActor () -> (any MicrophoneDenoising)? = { [weak settingsStore] in
            settingsStore?.dictationDenoisingEnabled == true ? microphoneDenoiser : nil
        }
        let speechDetector = SileroSpeechDetector()
        let dictationAudioPreprocessor = LiveAudioPreprocessingClient(
            outputDirectory: paths.tempAudioDirectory,
            clarityProcessor: WhisperOptimalAudioProcessor(),
            detectSpeech: { speechDetector.containsSpeech($0) }
        )
        let meetingAudioPreprocessor = LiveAudioPreprocessingClient(
            outputDirectory: paths.tempAudioDirectory
        )
        let savedAudioArchive = SavedAudioArchive(paths: paths)
        let savedAudioScheduler = AsyncSavedAudioArchiveScheduler(archiver: savedAudioArchive) { owner, archivedURL in
            Task { @MainActor in
                do {
                    switch owner {
                    case let .voiceHistory(id):
                        try historyStore.appendArchivedAudioURL(archivedURL, for: id)
                    case let .meetingHistory(id):
                        try meetingHistoryStore.appendArchivedAudioURL(archivedURL, for: id)
                    }
                } catch {
                    AppLogger.error("Failed to link archived audio to history: \(error.localizedDescription)")
                }
            }
        }
        let whisperCppTranscriber = WhisperCppTranscriptionClient(paths: paths)
        let gigaAMDiagnosticsStore = NativeTranscriptionDiagnosticsStore()
        let nativeTranscriber = TranscribeTranscriptionClient(
            paths: paths, diagnosticsStore: gigaAMDiagnosticsStore, detectConfidentSpeech: { speechDetector.containsConfidentSpeech($0) })
        let inserter = PasteboardTextInsertionClient(restoreDelay: VoicePenConfig.clipboardRestoreDelay)
        let userConfigStore = userConfigStore ?? UserConfigStore()
        var automaticRouting: AutomaticDictationRouting?
        #if DEBUG
            if let directory = ProcessInfo.processInfo.environment["VOICEPEN_TINYLID_DIRECTORY"], directory.hasPrefix("/") {
                let detector = LocalTinyLID(directory: URL(fileURLWithPath: directory))
                automaticRouting = AutomaticDictationRouting(
                    selection: { settingsStore.recognitionSelection },
                    installed: { modelManifest.compatibleModels.filter { $0.isInstalled(paths: paths) } },
                    detect: { try await detector.detect($0) })
            }
        #endif
        let transcriber = RoutingTranscriptionClient(
            modelProvider: {
                modelManifest.compatibleModels.first { $0.id == settingsStore.selectedModelId }
                    ?? recommendedModel
            },
            decodingProfileProvider: { settingsStore.localDecodingProfile },
            whisperCppClient: whisperCppTranscriber,
            nativeClient: nativeTranscriber,
            automaticRouting: automaticRouting
        )
        let pipeline = DictationPipeline(
            recorder: recorder,
            microphoneDenoiserProvider: denoiserProvider,
            audioPreprocessor: dictationAudioPreprocessor,
            transcriber: transcriber,
            dictionaryStore: dictionaryStore,
            inserter: inserter,
            overlay: overlay,
            userConfigStore: userConfigStore,
            inputGainController: CoreAudioDefaultInputGainController(
                inputDeviceResolver: audioInputSelectionCoordinator
            ),
            savedAudioScheduler: savedAudioScheduler,
            languageProvider: { settingsStore.transcriptionLanguage },
            boostDictationInputGainProvider: { settingsStore.boostDictationInputGain },
            saveDictationAudioEnabledProvider: { settingsStore.saveDictationAudioEnabled },
            savedAudioStorageLimitGBProvider: { settingsStore.savedAudioStorageLimitGB },
            developerModesEnabledProvider: { VoicePenConfig.modesFeatureEnabled },
            llmIntentParserEnabledProvider: { VoicePenConfig.aiFeatureEnabled },
            developerModeOverrideProvider: { settingsStore.developerModeOverride },
            activeApplicationProvider: {
                guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
                return ActiveApplicationInfo(
                    bundleIdentifier: app.bundleIdentifier,
                    localizedName: app.localizedName
                )
            },
            minimumRecordingDuration: VoicePenConfig.minimumRecordingDuration
        )
        let meetingAudioFileIO = AVFoundationMeetingAudioFileIO()
        let meetingDiarizationClient = NemotronMeetingDiarizationClient(
            cacheDirectory: paths.diarizationModelsDirectory,
            selectedBackendProvider: { settingsStore.meetingDiarizationBackend },
            audioFileIO: meetingAudioFileIO
        )
        let meetingCapture = CoreAudioMicrophoneCapture(inputDeviceResolver: audioInputSelectionCoordinator)
        let streamCoordinator =
            enableMeetingStreaming
            ? MeetingStreamCoordinator(
                directory: paths.tempAudioDirectory,
                profile: {
                    let model = modelManifest.compatibleModels.first { $0.id == settingsStore.selectedModelId } ?? recommendedModel
                    guard model.backendKind == .gigaAM, model.isInstalled(paths: paths) else { return nil }
                    return MeetingStreamProfile(
                        model: model, language: settingsStore.transcriptionLanguage,
                        dictionary: dictionaryStore.entries, leveling: settingsStore.meetingVoiceLevelingEnabled,
                        denoising: settingsStore.dictationDenoisingEnabled, timecodes: settingsStore.meetingTranscriptTimecodesEnabled,
                        speakers: settingsStore.meetingDiarizationEnabled)
                },
                recognize: { model, packets in
                    try await nativeTranscriber.stream(model: model, packets: packets, preview: nil, meeting: true)
                }) : nil
        let meetingPipeline = MeetingPipeline(
            recorder: meetingRecorder
                ?? CompositeMeetingRecordingClient(
                    microphoneSource: CoreAudioMicrophoneMeetingAudioSource(
                        tempDirectory: paths.tempAudioDirectory,
                        audioFileIO: meetingAudioFileIO,
                        microphoneCapture: meetingCapture,
                        streamProvider: { streamCoordinator?.current },
                        denoiserProvider: denoiserProvider
                    ),
                    systemAudioSource: CoreAudioSystemOutputSource(
                        tempDirectory: paths.tempAudioDirectory,
                        settingsProvider: {
                            MeetingSystemAudioSourceSettings(
                                mode: settingsStore.meetingSystemAudioSourceMode,
                                selectedApps: settingsStore.meetingAudioAppSelections
                            )
                        },
                        streamProvider: { streamCoordinator?.current },
                        audioFileIO: meetingAudioFileIO
                    )
                ),
            microphoneDenoiserProvider: denoiserProvider,
            audioPreprocessor: meetingAudioPreprocessor,
            voiceLevelingProcessor: SystemVoiceLevelingProcessor(outputDirectory: paths.tempAudioDirectory),
            chunker: AVFoundationMeetingAudioChunker(
                outputDirectory: paths.tempAudioDirectory,
                audioFileIO: meetingAudioFileIO
            ),
            savedAudioChunker: AVFoundationMeetingAudioChunker(
                outputDirectory: paths.tempAudioDirectory,
                audioFileIO: meetingAudioFileIO,
                mode: .rawMix
            ),
            audioFileIO: meetingAudioFileIO,
            transcriber: meetingTranscriber ?? transcriber,
            dictionaryStore: dictionaryStore,
            diarizer: meetingDiarizationClient,
            historyStore: meetingHistoryStore,
            streamCoordinator: streamCoordinator,
            missingModel: {
                let model = modelManifest.compatibleModels.first { $0.id == settingsStore.selectedModelId } ?? recommendedModel
                return model.isInstalled(paths: paths) ? nil : PendingMeetingModel(id: model.id, name: model.displayName)
            },
            recoveryAudioStore: MeetingRecoveryAudioStore(directory: paths.meetingRecoveryDirectory),
            savedAudioScheduler: savedAudioScheduler,
            languageProvider: { settingsStore.transcriptionLanguage },
            meetingVoiceLevelingEnabledProvider: { settingsStore.meetingVoiceLevelingEnabled },
            saveMeetingAudioEnabledProvider: { settingsStore.saveMeetingAudioEnabled },
            savedAudioStorageLimitGBProvider: { settingsStore.savedAudioStorageLimitGB },
            meetingTranscriptTimecodesEnabledProvider: {
                settingsStore.meetingTranscriptTimecodesEnabled
            },
            meetingDiarizationEnabledProvider: {
                settingsStore.meetingDiarizationEnabled
            },
            meetingDiarizationBackendProvider: {
                settingsStore.meetingDiarizationBackend
            }
        )

        let controller = AppController(
            paths: paths,
            pipeline: pipeline,
            meetingPipeline: meetingPipeline,
            hotkey: LivePushToTalkHotkeyClient(settingsStore: settingsStore),
            permissions: permissions,
            dictionaryStore: dictionaryStore,
            inserter: inserter,
            overlay: overlay,
            transcriptionCancellationKeyMonitor: LiveTranscriptionCancellationKeyMonitor(),
            modelDownloader: RoutingModelDownloadClient(
                whisperCppDownloader: WhisperCppModelDownloadClient(
                    paths: paths,
                    proxyProvider: {
                        ModelDownloadProxyConfiguration.fromEnvironment()
                    }
                ),
                nativeDownloader: TranscribeModelDownloadClient(paths: paths)
            ),
            modelWarmupClient: transcriber,
            mediaTranscriber: transcriber,
            gigaAMDiagnosticsStore: gigaAMDiagnosticsStore,
            meetingDiarizationModelManager: meetingDiarizationClient,
            launchAtLogin: LiveLaunchAtLoginClient(),
            userPrompts: userPrompts,
            meetingRecordingReminderPresenter: UserNotificationMeetingRecordingReminderPresenter.shared,
            environmentSettingsStore: userConfigStore,
            audioInputDeviceProvider: audioInputDeviceProvider,
            audioInputSelectionCoordinator: audioInputSelectionCoordinator,
            historyStore: historyStore,
            meetingHistoryStore: meetingHistoryStore,
            settingsStore: settingsStore,
            modelManifest: modelManifest
        )
        controller.meetingStore.enableIndicator()
        controller.meetingMicrophoneCapture = meetingCapture
        overlay.onCancelTranscription = { [weak controller] in
            controller?.cancelTranscription()
        }
        return controller
    }

    var isDownloadingModel: Bool {
        switch appState {
        case .downloadingModel:
            return true
        case .preparingModel:
            return modelRuntimeStore.isDownloadingModel
        default:
            return false
        }
    }

    var isDownloadingMeetingDiarizationModel: Bool {
        modelRuntimeStore.isDownloadingMeetingDiarizationModel
    }

    var isMeetingDiarizationModelInstalled: Bool {
        meetingDiarizationModelManager?.isModelInstalled ?? false
    }

    var meetingDiarizationModelDirectory: URL {
        meetingDiarizationModelManager?.modelDirectory ?? paths.diarizationModelsDirectory
    }

    var meetingDiarizationModelStatusTitle: String {
        if isDownloadingMeetingDiarizationModel {
            return "Downloading"
        }
        switch meetingDiarizationModelRuntimeState {
        case .warming:
            return "Warming up"
        case .failed:
            return "Failed"
        case .ready, .notLoaded:
            break
        }
        if isMeetingDiarizationModelInstalled {
            return "Installed"
        }
        return "Missing"
    }

    @discardableResult
    func start() -> AppControllerStartTasks {
        guard !didStart else { return .empty }
        didStart = true

        let modelWarmup: Task<Void, Never>?
        do {
            try paths.createRequiredDirectories()
            cleanupRetiredModel()
            try paths.cleanOldTemporaryAudioFiles()
            reloadUserConfig()
            try dictionaryStore.load()
            try historyStore.load()
            try meetingHistoryStore?.load()
            try meetingHistoryStore?.cleanupExpiredRecoveryAudio()
            try settingsStore.load(defaultModelId: recommendedModel.id)
            try reconcileSelectedModel()
            audioInputSelectionCoordinator.updateSelection(settingsStore.audioInputSelection)
            applyAppAppearanceMode(settingsStore.appAppearanceMode)
            try syncOpenAtLoginState()
            refreshAudioInputDevices()
            startAudioInputDeviceObservation()
            modelWarmup = modelRuntimeStore.scheduleModelWarmupIfInstalled()
        } catch {
            setError(error)
            return .empty
        }

        let permissions = Task {
            await requestStartupPermissions()
        }
        let retiredGigaAMCleanup = Task { await cleanupRetiredGigaAM() }

        appActivationObserver = NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification, object: nil)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let controller = self else { return }
                Task { @MainActor [controller] in
                    controller.refreshPermissionState()
                    controller.refreshOpenAtLoginState()
                    controller.scheduleLifecycleModelWarmupIfPossible()
                    controller.schedulePrepareRecordingIfPossible()
                }
            }

        workspaceWakeObserver = NSWorkspace.shared.notificationCenter.publisher(for: NSWorkspace.didWakeNotification, object: nil)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let controller = self else { return }
                Task { @MainActor [controller] in
                    controller.refreshAudioInputDevices()
                    controller.scheduleLifecycleModelWarmupIfPossible()
                    controller.meetingMicrophoneCapture?.invalidatePreparedState()
                    controller.invalidatePreparedRecordingAndPrepareIfPossible()
                }
            }

        return AppControllerStartTasks(
            permissions: permissions,
            modelWarmup: modelWarmup,
            meetingDiarizationModelWarmup: nil,
            retiredGigaAMCleanup: retiredGigaAMCleanup
        )
    }

    private func cleanupRetiredModel() {
        do {
            try retiredModelCleanup()
        } catch {
            retiredModelCleanupFailureHandler(error)
        }
    }

    private func reconcileSelectedModel() throws {
        let models = modelManifest.compatibleModels
        var selection = settingsStore.recognitionSelection
        if let replacement = models.first(where: { $0.id == VoicePenConfig.gigaAMModelId && $0.backendKind == .gigaAM }) {
            selection = selection.migratingLegacyGigaAM(to: replacement)
        }
        let model = models.first { $0.id == selection.modelID } ?? recommendedModel
        try settingsStore.updateRecognitionSelection(selection.selectingModel(model, models: models))
    }

    private func cleanupRetiredGigaAM() async {
        guard let replacement = modelManifest.compatibleModels.first(where: { $0.id == VoicePenConfig.gigaAMModelId && $0.backendKind == .gigaAM }),
            replacement.isInstalled(paths: paths),
            await modelWarmupClient?.releaseResourcesForDeletion(modelID: VoicePenConfig.retiredGigaAMModelId) ?? true,
            replacement.isInstalled(paths: paths)
        else { return }
        do {
            try await Task.detached(priority: .utility) { [paths] in
                try paths.removeRetiredGigaAMArtifacts(afterVerifying: replacement)
            }.value
        } catch {
            retiredModelCleanupFailureHandler(error)
        }
    }

    func refreshAudioInputDevices() {
        applyAudioInputDevices(audioInputDeviceProvider.snapshot())
    }

    @discardableResult
    private func applyAudioInputDevices(_ snapshot: AudioInputDeviceSnapshot) -> Bool {
        let selection = audioInputSelectionCoordinator.currentSelection()
        guard snapshot != displayedAudioInputs || selection != audioInputSelection else { return false }
        displayedAudioInputs = snapshot

        if case let .device(uid, lastKnownName) = selection,
            let availableDevice = snapshot.devices.first(where: { $0.uid == uid }),
            availableDevice.displayName != lastKnownName
        {
            do {
                let renamedSelection = AudioInputSelection.device(
                    uid: uid,
                    name: availableDevice.displayName
                )
                try settingsStore.updateAudioInputSelection(renamedSelection)
                audioInputSelectionCoordinator.updateSelection(renamedSelection)
            } catch {
                setError(error)
            }
        }

        audioInputSelection = audioInputSelectionCoordinator.currentSelection()
        audioInputDeviceOptions = audioInputSelectionCoordinator.options(snapshot: snapshot)
        switch audioInputSelection {
        case .systemDefault:
            isSelectedAudioInputAvailable = snapshot.defaultDevice.id != kAudioObjectUnknown
        case let .device(uid, _):
            isSelectedAudioInputAvailable = snapshot.devices.contains { $0.uid == uid }
        }
        return true
    }

    private func startAudioInputDeviceObservation() {
        audioInputDeviceObservation?.cancel()
        audioInputDeviceObservation = audioInputDeviceProvider.observeChanges { [weak self] snapshot in
            guard let self, self.applyAudioInputDevices(snapshot) else { return }
            self.invalidatePreparedRecordingAndPrepareIfPossible()
        }
    }

    private func schedulePrepareRecordingIfPossible() {
        guard permissions.microphonePermissionStatus == .authorized,
            appState != .meetingRecording,
            appState != .meetingProcessing,
            dictationRuntimeState == .idle
        else {
            return
        }

        let pipeline = pipeline
        recordingPrepareTask?.cancel()
        recordingPrepareTask = Task { [pipeline, weak self] in
            await pipeline.prepareForRecording()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self?.recordingPrepareTask = nil
            }
        }
    }

    private func invalidatePreparedRecordingAndPrepareIfPossible() {
        let pipeline = pipeline
        recordingPrepareTask?.cancel()
        recordingPrepareTask = Task { [pipeline, weak self] in
            await pipeline.invalidatePreparedRecording()
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                self.recordingPrepareTask = nil
                self.schedulePrepareRecordingIfPossible()
            }
        }
    }

    private func scheduleLifecycleModelWarmupIfPossible() {
        modelRuntimeStore.scheduleLifecycleModelWarmupIfPossible()
    }

    private func requestStartupPermissions() async {
        var microphoneGranted = permissions.microphonePermissionStatus == .authorized
        if !microphoneGranted {
            microphoneGranted = await permissions.requestMicrophonePermission()
            refreshAudioInputDevices()
            if !microphoneGranted {
                appState = .missingMicrophonePermission
                errorMessage = Self.microphonePermissionRequiredMessage
            }
            showMicrophoneDeniedNoticeIfNeeded(granted: microphoneGranted)
        }

        if !permissions.hasAccessibilityPermission {
            permissions.requestAccessibilityPermission()
            startAccessibilityPermissionPolling()
        }

        guard microphoneGranted else {
            appState = .missingMicrophonePermission
            return
        }

        guard permissions.hasAccessibilityPermission else {
            appState = .missingAccessibilityPermission
            errorMessage = Self.accessibilityPermissionRequiredMessage
            startAccessibilityPermissionPolling()
            return
        }

        installHotkey()
        appState = isModelInstalled ? .ready : .missingModel
        schedulePrepareRecordingIfPossible()
    }

    private func showMicrophoneDeniedNoticeIfNeeded(granted: Bool) {
        guard !granted else { return }

        _ = userPrompts.showAlert(
            messageText: "Microphone permission is needed",
            informativeText: """
                VoicePen records only while you hold the hotkey, and transcription happens locally on this Mac.

                You can enable Microphone permission later in System Settings > Privacy & Security > Microphone.
                """,
            style: .warning,
            buttons: ["OK"],
            activateBeforeShowing: true
        )
    }

    @discardableResult
    func startRecording() -> Task<Void, Never>? {
        if appState == .missingModel {
            return promptForMissingDictationModel()
        }
        guard canStartDictation else { return nil }

        cancelModelWarmup()
        let startID = UUID()
        activeRecordingStartID = startID
        transcriptionCancellationKeyMonitor.install { [weak self] in
            guard let self else { return }
            if self.activeRecordingStartID == startID {
                self.discardDictation()
            } else if self.activeTranscriptionID == startID {
                self.cancelTranscription()
            }
        }
        pipeline.setCaptureFailureHandler { [weak self] in
            guard let self, self.activeRecordingStartID == startID, self.dictationRuntimeState == .recording else { return }
            self.stopRecordingAndProcess()
        }
        pendingStopAfterRecordingStart = nil
        dictationRuntimeState = .starting
        errorMessage = nil

        let task = Task { [weak self] in
            guard let self, activeRecordingStartID == startID else { return }
            do {
                try await pipeline.start()
                guard activeRecordingStartID == startID else { return }
                dictationRuntimeState = .recording
                recordingStartTask = nil

                if let releasedAt = pendingStopAfterRecordingStart {
                    pendingStopAfterRecordingStart = nil
                    stopRecordingAndProcess(releasedAt: releasedAt)
                }
            } catch {
                guard activeRecordingStartID == startID else { return }
                recordingStartTask = nil
                activeRecordingStartID = nil
                pendingStopAfterRecordingStart = nil
                dictationRuntimeState = .idle
                transcriptionCancellationKeyMonitor.uninstall()
                if error is CancellationError {
                    overlay.cancelFeedback()
                    schedulePrepareRecordingIfPossible()
                } else {
                    presentDictationErrorPreservingMeetingState(error)
                }
            }
        }
        recordingStartTask = task
        return task
    }

    private func discardDictation() {
        activeRecordingStartID = nil
        pendingStopAfterRecordingStart = nil
        transcriptionCancellationKeyMonitor.uninstall()
        let starting = recordingStartTask
        starting?.cancel()
        pipeline.endPreview()
        overlay.cancelFeedback()
        recordingStartTask = Task { [self] in
            await starting?.value
            await pipeline.discardRecording()
            recordingStartTask = nil
            dictationRuntimeState = .idle
            schedulePrepareRecordingIfPossible()
        }
    }

    @discardableResult
    func stopRecordingAndProcess(releasedAt: ContinuousClock.Instant = .now) -> Task<Void, Never>? {
        guard let startID = activeRecordingStartID else { return recordingStartTask }
        pipeline.endPreview()
        if dictationRuntimeState == .starting, let recordingStartTask {
            pendingStopAfterRecordingStart = pendingStopAfterRecordingStart ?? releasedAt
            recordingStartTask.cancel()
            return Task { @MainActor [weak self] in
                await recordingStartTask.value
                await self?.transcriptionTask?.value
            }
        }

        guard dictationRuntimeState == .recording, transcriptionTask == nil else { return nil }
        if let recordingStartTask {
            pendingStopAfterRecordingStart = pendingStopAfterRecordingStart ?? releasedAt
            return Task { @MainActor [weak self] in
                await recordingStartTask.value
                await self?.transcriptionTask?.value
            }
        }

        activeRecordingStartID = nil
        return beginStopRecordingAndProcess(releasedAt: releasedAt, transcriptionID: startID)
    }

    @discardableResult
    private func beginStopRecordingAndProcess(releasedAt: ContinuousClock.Instant, transcriptionID: UUID) -> Task<Void, Never>? {
        didHandleCurrentTranscriptionCancellation = false
        let historyEntryID = UUID()
        activeTranscriptionID = transcriptionID
        activeTranscriptionHistoryEntryID = historyEntryID
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                finishTranscriptionProcessing(id: transcriptionID)
                schedulePrepareRecordingIfPossible()
            }

            do {
                dictationRuntimeState = .transcribing
                let result = try await pipeline.stopAndProcess(
                    archiveOwner: .voiceHistory(historyEntryID), releasedAt: releasedAt
                )
                try Task.checkCancellation()
                guard activeTranscriptionID == transcriptionID else { return }
                lastRawText = result.rawText
                lastFinalText = result.finalText
                recordHistory(for: result, id: historyEntryID)
                if !isMeetingCaptureActive {
                    updateStateAfterModelChange()
                }
            } catch is CancellationError {
                guard activeTranscriptionID == transcriptionID else { return }
                handleTranscriptionCancellation()
            } catch let error as TranscriptionError {
                guard activeTranscriptionID == transcriptionID else { return }
                handleTranscriptionError(error, historyEntryID: historyEntryID)
            } catch {
                guard activeTranscriptionID == transcriptionID else { return }
                presentDictationErrorPreservingMeetingState(error)
            }
        }
        transcriptionTask = task
        return task
    }

    func cancelTranscription() {
        guard dictationRuntimeState == .transcribing else { return }
        transcriptionTask?.cancel()
        finishTranscriptionProcessing(id: activeTranscriptionID)
        handleTranscriptionCancellation()
    }

    func insertTestText() {
        inserter.insert("VoicePen test text")
    }

    func showRecordingOverlay() {
        overlay.show(.recording)
    }

    func showTranscribingOverlay() {
        overlay.show(.transcribing(stage: .transcribing, progress: nil))
    }

    func showDoneOverlay() {
        overlay.show(.done(message: "Inserted"))
        overlay.hide(after: 0.7)
    }

    func showErrorOverlay() {
        overlay.show(.error(message: "Test error"))
        overlay.hide(after: 1.2)
    }

    func openDictionaryFile() {
        NSWorkspace.shared.activateFileViewerSelecting([paths.dictionaryURL])
    }

    func openUserConfigFile() {
        do {
            try environmentSettingsStore.ensureUserConfigFileExists()
            NSWorkspace.shared.open(environmentSettingsStore.userConfigURL)
        } catch {
            setError(error)
        }
    }

    var openMeetingWindow: (@MainActor () -> Void)?

    func setMeetingRecordingReminderClickAction(_ action: @escaping @MainActor () -> Void) {
        meetingRecordingReminderPresenter.setReminderClickAction(action)
    }

    func requestMainWindowNavigation(_ destination: MainWindowDestination, entryID: UUID? = nil) {
        mainWindowNavigationRequest = MainWindowNavigationRequest(destination: destination, entryID: entryID)
    }

    @discardableResult
    func reloadUserConfig() -> UserConfigLoadResult {
        let result = environmentSettingsStore.loadConfig()
        applyEnvironment(result.config.env)
        userConfigLoadResult = result
        return result
    }

    func updateDeveloperIntentParserSettings(_ update: (inout DeveloperIntentParserConfig) -> Void) throws {
        var config = userConfigLoadResult.config
        update(&config.developer.intentParser)
        try saveLLMAndIntentParserSettings(config)
    }

    private func saveLLMAndIntentParserSettings(_ config: UserConfig) throws {
        let result = try environmentSettingsStore.saveLLMAndIntentParserSettings(
            llm: config.llm,
            intentParser: config.developer.intentParser
        )
        applyEnvironment(result.config.env)
        userConfigLoadResult = result
    }

    func copyToClipboard(_ text: String) {
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        clipboard.clearContents()
        _ = clipboard.setString(trimmedText, forType: .string)
    }

    private func applyEnvironment(_ environment: [String: String]) {
        for (key, value) in environment {
            setenv(key, value, 1)
        }
    }

    func copyLastTranscription() {
        copyToClipboard(latestTranscriptionText)
    }

    func copyModelDiagnostics() {
        copyToClipboard(modelDiagnosticsText)
    }

    func copyDictionaryReviewPrompt(
        preset: DictionaryReviewPromptPreset,
        historyLimit: HistoryReviewLimit
    ) {
        let prompt = DictionaryReviewPromptBuilder().build(
            preset: preset,
            dictionaryEntries: dictionaryStore.entries,
            historyEntries: historyStore.entries,
            historyLimit: historyLimit
        )
        copyToClipboard(prompt)
    }

    func prepareDictionaryImportPreview(
        csvText: String,
        historyLimit: HistoryReviewLimit
    ) throws -> DictionaryImportPreview {
        let entries = try DictionaryCSVImporter.parse(csvText)
        return try dictionaryStore.makeImportPreviewBuilder().build(
            currentEntries: dictionaryStore.entries,
            pendingEntries: entries,
            historyEntries: historyStore.entries,
            limit: historyLimit.rawValue
        )
    }

    func prepareDictionaryImportPreview(
        fileURL: URL,
        historyLimit: HistoryReviewLimit
    ) throws -> DictionaryImportPreview {
        let entries = try DictionaryCSVImporter.parse(fileURL: fileURL)
        return try dictionaryStore.makeImportPreviewBuilder().build(
            currentEntries: dictionaryStore.entries,
            pendingEntries: entries,
            historyEntries: historyStore.entries,
            limit: historyLimit.rawValue
        )
    }

    func prepareDictionaryImportPreviewFromClipboard(
        historyLimit: HistoryReviewLimit
    ) throws -> DictionaryImportPreview {
        guard let text = clipboard.string(forType: .string)?.trimmed, !text.isEmpty else {
            throw AppControllerDictionaryImportError.invalidClipboard
        }
        guard Self.isPlausibleDictionaryCSV(text) else {
            throw AppControllerDictionaryImportError.invalidClipboard
        }

        do {
            return try prepareDictionaryImportPreview(
                csvText: text,
                historyLimit: historyLimit
            )
        } catch is DictionaryCSVImporterError {
            throw AppControllerDictionaryImportError.invalidClipboard
        } catch {
            throw error
        }
    }

    func confirmDictionaryImportPreview(_ preview: DictionaryImportPreview) throws {
        let expectedPostImportEntries = try DictionaryMerger.mergedEntries(
            existingEntries: dictionaryStore.entries,
            importedEntries: preview.importedEntries
        )
        guard expectedPostImportEntries == preview.postImportEntries else {
            throw AppControllerDictionaryImportError.stalePreview
        }

        try dictionaryStore.importEntries(preview.importedEntries)
    }

    private static func isPlausibleDictionaryCSV(_ text: String) -> Bool {
        let maximumClipboardBytes = 512 * 1024
        guard text.utf8.prefix(maximumClipboardBytes + 1).count <= maximumClipboardBytes else {
            return false
        }

        let sample = text.prefix(16 * 1024)
        var checkedRows = 0
        for rawLine in sample.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }

            let fields = line.split(separator: ",", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
            if checkedRows == 0, Self.isDictionaryCSVHeader(fields) {
                checkedRows += 1
                continue
            }

            checkedRows += 1
            guard fields.count >= 2 else {
                if checkedRows >= 10 { break }
                continue
            }

            let canonical = fields.first ?? ""
            let variants = fields.dropFirst().joined(separator: ",").trimmed
            if !canonical.isEmpty, !variants.isEmpty {
                return true
            }

            if checkedRows >= 10 {
                break
            }
        }

        return false
    }

    private static func isDictionaryCSVHeader(_ fields: [String]) -> Bool {
        guard let first = fields.first?.lowercased() else {
            return false
        }
        return ["canonical", "term", "каноническая форма", "термин"].contains(first)
    }

    func insertText(_ text: String) {
        let trimmedText = TextOutputNormalizer.normalize(text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }
        inserter.insert(trimmedText)
    }

    func retryInsertLastTranscription() {
        insertText(latestTranscriptionText)
    }

    private func promptForMissingDictationModel() -> Task<Void, Never>? {
        guard dictationRuntimeState == .idle, !isDownloadingModel, !isShowingMissingModelPrompt else { return nil }

        isShowingMissingModelPrompt = true
        defer { isShowingMissingModelPrompt = false }
        let model = selectedModel
        let response = userPrompts.showAlert(
            messageText: "Download a model to start dictating",
            informativeText: """
                Recording didn’t start because \(model.displayName) isn’t installed.

                Download it now, then hold your dictation shortcut again when the download finishes.
                """,
            style: .informational,
            buttons: ["Download", "Cancel"],
            activateBeforeShowing: true
        )

        guard response == .alertFirstButtonReturn, appState == .missingModel, selectedModel.id == model.id else { return nil }
        return downloadModel()
    }

    func openModelFolder() {
        do {
            try paths.createRequiredDirectories()
            NSWorkspace.shared.open(paths.userModelsDirectory)
        } catch {
            setError(error)
        }
    }

    func openSavedRecordingsFolder() {
        do {
            try paths.createRequiredDirectories()
            NSWorkspace.shared.open(paths.savedAudioDirectory)
        } catch {
            setError(error)
        }
    }

    func requestMicrophonePermission() {
        Task {
            let granted = await permissions.requestMicrophonePermission()
            refreshAudioInputDevices()
            guard granted else {
                appState = .missingMicrophonePermission
                return
            }

            updateReadyStateFromAccessibilityPermission()
        }
    }

    func requestAccessibilityPermission() {
        openAccessibilitySettings()
        refreshPermissionState()
        startAccessibilityPermissionPolling()
    }

    func requestSystemAudioRecordingPermission() {
        permissions.requestSystemAudioRecordingPermission()
        openSystemAudioRecordingSettings()
        refreshPermissionState()
    }

    func openSystemAudioRecordingSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    func openAccessibilitySettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") else {
            return
        }

        NSWorkspace.shared.open(url)
    }

    func refreshPermissionState() {
        refreshAudioInputDevices()
        guard dictationRuntimeState == .idle,
            appState != .meetingRecording,
            appState != .meetingProcessing,
            !isDownloadingModel
        else { return }

        guard permissions.microphonePermissionStatus == .authorized else {
            appState = .missingMicrophonePermission
            errorMessage = Self.microphonePermissionRequiredMessage
            return
        }

        updateReadyStateFromAccessibilityPermission()
    }

    private func startAccessibilityPermissionPolling() {
        accessibilityPermissionPollingTask?.cancel()

        accessibilityPermissionPollingTask = Task { @MainActor [weak self] in
            for _ in 0..<30 {
                guard let self, !Task.isCancelled else { return }

                if self.permissions.hasAccessibilityPermission {
                    self.refreshPermissionState()
                    return
                }

                try? await Task.sleep(for: VoicePenConfig.accessibilityPermissionPollInterval)
            }
        }
    }

    private func installHotkey() {
        do {
            try hotkey.install(
                onKeyDown: { [weak self] in
                    Task { @MainActor in
                        self?.startRecording()
                    }
                },
                onKeyUp: { [weak self] in
                    let releasedAt = ContinuousClock.now
                    Task { @MainActor in
                        self?.stopRecordingAndProcess(releasedAt: releasedAt)
                    }
                }
            )
            isWaitingForCustomShortcut = false
            errorMessage = nil
        } catch HotkeyError.shortcutMissing where settingsStore.hotkeyPreference == .custom {
            isWaitingForCustomShortcut = true
            errorMessage = HotkeyError.shortcutMissing.localizedDescription
        } catch {
            isWaitingForCustomShortcut = false
            setError(error)
        }
    }

    private func reinstallHotkeyIfReady() {
        guard appState == .ready || appState == .missingModel else { return }
        installHotkey()
    }

    @discardableResult
    func downloadModel() -> Task<Void, Never>? {
        modelRuntimeStore.downloadModel()
    }

    @discardableResult
    func cancelModelDownload() -> Task<Void, Never>? {
        modelRuntimeStore.cancelModelDownload()
    }

    @discardableResult
    func downloadMeetingDiarizationModel() -> Task<Void, Never>? {
        modelRuntimeStore.downloadMeetingDiarizationModel()
    }

    @discardableResult
    func warmUpMeetingDiarizationModel() -> Task<Void, Never>? {
        modelRuntimeStore.warmUpMeetingDiarizationModel()
    }

    @discardableResult
    func cancelMeetingDiarizationModelDownload() -> Task<Void, Never>? {
        modelRuntimeStore.cancelMeetingDiarizationModelDownload()
    }

    func deleteMeetingDiarizationModelFiles() {
        modelRuntimeStore.deleteMeetingDiarizationModelFiles()
    }

    @discardableResult
    func deleteDownloadedModelFiles() -> Task<Void, Never>? {
        modelRuntimeStore.deleteDownloadedModelFiles()
    }

    func reloadDictionary() throws {
        try dictionaryStore.load()
    }

    func clearHistory() {
        do {
            try historyStore.clear()
        } catch {
            setError(error)
        }
    }

    @discardableResult
    func startMeetingRecording(fromMenu: Bool = false) -> Task<Void, Never>? {
        guard let start = meetingStore.start() else { return nil }
        guard fromMenu else { return start }
        return Task { [weak self] in
            await start.value
            guard let self, appState == .meetingRecording, !isModelInstalled, dictationRuntimeState == .idle else { return }
            overlay.show(.done(message: "Recording · Download \(selectedModel.displayName) later to transcribe."))
            overlay.hide(after: 5)
        }
    }

    @discardableResult
    func stopMeetingRecording() -> Task<Void, Never>? {
        meetingStore.stop()
    }

    @discardableResult
    func cancelMeetingRecording() -> Task<Void, Never>? {
        meetingStore.cancel()
    }

    @discardableResult
    func cancelMeetingProcessing() -> Task<Void, Never>? {
        meetingStore.cancelProcessing()
    }

    func copyMeetingTranscript(_ entry: MeetingHistoryEntry) {
        do {
            let resolvedEntry = try meetingHistoryStore?.loadEntry(id: entry.id) ?? entry
            copyToClipboard(resolvedEntry.transcriptText)
        } catch {
            setError(error)
        }
    }

    func cleanupExpiredMeetingRecoveryAudio() {
        do {
            try meetingHistoryStore?.cleanupExpiredRecoveryAudio()
        } catch {
            setError(error)
        }
    }

    @discardableResult
    func retryMeetingProcessing(_ entry: MeetingHistoryEntry) -> Task<Void, Never>? {
        do {
            guard let resolvedEntry = try meetingHistoryStore?.loadEntry(id: entry.id) else { return nil }
            guard resolvedEntry.recoveryAudio?.isAvailableForRetry() == true else {
                throw MeetingRecordingError.recoveryAudioUnavailable
            }
            if !isModelInstalled {
                return offerMeetingDownload(resolvedEntry)
            }
            return meetingStore.retry(resolvedEntry)
        } catch {
            setError(error)
            return nil
        }
    }

    @discardableResult
    private func offerMeetingDownload(_ entry: MeetingHistoryEntry) -> Task<Void, Never>? {
        guard let audio = entry.recoveryAudio, audio.isAvailableForRetry() else { return nil }
        let model = selectedModel
        let action = isModelInstalled ? "Transcribe" : "Download & Transcribe"
        let response = userPrompts.showAlert(
            messageText: "Recording saved",
            informativeText:
                "Audio available until \(audio.expiresAt.formatted(date: .abbreviated, time: .shortened)). Transcribe this meeting with \(model.displayName) (\(model.sizeLabel))?",
            style: .informational, buttons: [action, "Later", "Open Meeting"], activateBeforeShowing: true)
        if response == .alertThirdButtonReturn {
            requestMainWindowNavigation(.meetings, entryID: entry.id)
            openMeetingWindow?()
        }
        guard response == .alertFirstButtonReturn, selectedModel.id == model.id,
            let stored = try? meetingHistoryStore?.loadEntry(id: entry.id),
            stored.recoveryAudio?.isAvailableForRetry() == true
        else {
            meetingStore.invalidateContinuation()
            return nil
        }
        if isModelInstalled { return meetingStore.retry(stored) }
        guard !appState.showsMeetingRecordingPanel else { return nil }
        let download = modelRuntimeStore.isDownloadingModel ? modelRuntimeStore.state.modelDownloadTask : downloadModel()
        guard let download, modelRuntimeStore.downloadingModelID == model.id else { return nil }
        meetingStore.waitForDownload(entryID: entry.id)
        modelRuntimeStore.onDownloadFinished = { [weak self] verified in
            guard let self else { return nil }
            let eligible =
                verified && selectedModel.id == model.id && isModelInstalled
                && dictationRuntimeState == .idle && !appState.showsMeetingRecordingPanel
            return meetingStore.finishDownload(eligible: eligible)
        }
        return download
    }

    func deleteMeetingEntry(id: MeetingHistoryEntry.ID) {
        meetingStore.deleteEntry(id: id)
    }

    func deleteHistoryEntry(id: VoiceHistoryEntry.ID) {
        do {
            try historyStore.delete(id: id)
        } catch {
            setError(error)
        }
    }

    func existingArchivedAudioURLs(for entry: VoiceHistoryEntry) -> [URL] {
        existingArchivedAudioURLs(in: entry.archivedAudioURLs)
    }

    func existingArchivedAudioURLs(for entry: MeetingHistoryEntry) -> [URL] {
        existingArchivedAudioURLs(in: entry.archivedAudioURLs)
    }

    func revealArchivedAudio(for entry: VoiceHistoryEntry) {
        revealArchivedAudio(entry.archivedAudioURLs)
    }

    func revealArchivedAudio(for entry: MeetingHistoryEntry) {
        revealArchivedAudio(entry.archivedAudioURLs)
    }

    private func revealArchivedAudio(_ urls: [URL]) {
        let existingURLs = existingArchivedAudioURLs(in: urls)
        guard !existingURLs.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(existingURLs)
    }

    private func existingArchivedAudioURLs(in urls: [URL]) -> [URL] {
        urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    @discardableResult
    func updateTranscriptionLanguage(_ language: String) -> Task<Void, Never>? {
        do {
            guard dictationRuntimeState == .idle,
                AppSettingsStore.supportedLanguages.contains(where: { $0.code == language })
            else { return nil }
            let models = modelManifest.compatibleModels
            guard
                let selection = settingsStore.recognitionSelection.selectingLanguage(
                    language, models: models, recommendedID: recommendedModel.id,
                    installedIDs: Set(models.filter { $0.isInstalled(paths: paths) }.map(\.id)))
            else {
                throw TranscriptionError.modelLoadFailed("No available local model supports \(language).")
            }
            meetingStore.invalidateContinuation()
            try settingsStore.updateRecognitionSelection(selection)
            refreshPermissionState()
            return modelRuntimeStore.scheduleModelWarmupIfInstalled()
        } catch {
            setError(error)
            return nil
        }
    }

    func updateLocalDecodingProfile(_ profile: LocalDecodingProfile) {
        guard recognitionCapabilities.configurableDecoding else { return }
        do {
            try settingsStore.updateLocalDecodingProfile(profile)
        } catch {
            setError(error)
        }
    }

    @discardableResult
    func updateSelectedModelId(_ modelId: String) -> Task<Void, Never>? {
        do {
            guard dictationRuntimeState == .idle else { return nil }

            guard let model = modelManifest.compatibleModels.first(where: { $0.id == modelId }) else {
                throw TranscriptionError.unsupportedModel(modelId)
            }
            meetingStore.invalidateContinuation()
            try settingsStore.updateRecognitionSelection(
                settingsStore.recognitionSelection.selectingModel(model, models: modelManifest.compatibleModels))
            refreshPermissionState()
            return modelRuntimeStore.scheduleModelWarmupIfInstalled()
        } catch {
            setError(error)
            return nil
        }
    }

    @discardableResult
    private func scheduleModelWarmupIfInstalled() -> Task<Void, Never>? {
        modelRuntimeStore.scheduleModelWarmupIfInstalled()
    }

    private func cancelModelWarmup() {
        modelRuntimeStore.cancelModelWarmup()
    }

    func updateAudioInputSelection(_ selection: AudioInputSelection) {
        do {
            try settingsStore.updateAudioInputSelection(selection)
            audioInputSelectionCoordinator.updateSelection(settingsStore.audioInputSelection)
            refreshAudioInputDevices()
            invalidatePreparedRecordingAndPrepareIfPossible()
        } catch {
            setError(error)
        }
    }

    func updateBoostDictationInputGain(_ isEnabled: Bool) {
        do {
            try settingsStore.updateBoostDictationInputGain(isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateDictationDenoisingEnabled(_ isEnabled: Bool) {
        do {
            try settingsStore.updateDictationDenoisingEnabled(isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateMeetingVoiceLevelingEnabled(_ isEnabled: Bool) {
        do {
            try settingsStore.updateMeetingVoiceLevelingEnabled(isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateSaveDictationAudioEnabled(_ isEnabled: Bool) {
        do {
            try settingsStore.updateSaveDictationAudioEnabled(isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateSaveMeetingAudioEnabled(_ isEnabled: Bool) {
        do {
            try settingsStore.updateSaveMeetingAudioEnabled(isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateSavedAudioStorageLimitGB(_ limit: Int) {
        do {
            try settingsStore.updateSavedAudioStorageLimitGB(limit)
        } catch {
            setError(error)
        }
    }

    func updateMeetingTranscriptTimecodesEnabled(_ isEnabled: Bool) {
        do {
            try settingsStore.updateMeetingTranscriptTimecodesEnabled(isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateMeetingSystemAudioSourceMode(_ mode: MeetingSystemAudioSourceMode) {
        do {
            try settingsStore.updateMeetingSystemAudioSourceMode(mode)
        } catch {
            setError(error)
        }
    }

    @discardableResult
    func updateMeetingDiarizationEnabled(_ isEnabled: Bool) -> Task<Void, Never>? {
        do {
            try settingsStore.updateMeetingDiarizationEnabled(isEnabled)
            if !isEnabled {
                modelRuntimeStore.cancelMeetingDiarizationModelWarmup()
                meetingDiarizationModelRuntimeState = .notLoaded
            }
        } catch {
            setError(error)
        }
        return nil
    }

    func chooseMeetingSystemAudioApp() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.applicationBundle]
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.message = "Choose apps to include or exclude from Meeting system audio."
        guard panel.runModal() == .OK else { return }
        addMeetingSystemAudioApps(at: panel.urls)
    }

    func addMeetingSystemAudioApp(at appURL: URL) {
        addMeetingSystemAudioApps(at: [appURL])
    }

    func addMeetingSystemAudioApps(at appURLs: [URL]) {
        let selections = appURLs.compactMap(meetingAudioAppSelection)
        guard !selections.isEmpty else {
            errorMessage = "Choose a valid macOS app with a bundle identifier."
            return
        }
        addMeetingSystemAudioApps(selections)
    }

    func addMeetingSystemAudioApp(_ selection: MeetingAudioAppSelection) {
        addMeetingSystemAudioApps([selection])
    }

    func addMeetingSystemAudioApps(_ selections: [MeetingAudioAppSelection]) {
        do {
            try settingsStore.updateMeetingAudioAppSelections(settingsStore.meetingAudioAppSelections + selections)
        } catch {
            setError(error)
        }
    }

    func removeMeetingSystemAudioApp(bundleIdentifier: String) {
        do {
            try settingsStore.updateMeetingAudioAppSelections(
                settingsStore.meetingAudioAppSelections.filter { $0.bundleIdentifier != bundleIdentifier }
            )
        } catch {
            setError(error)
        }
    }

    private func meetingAudioAppSelection(at appURL: URL) -> MeetingAudioAppSelection? {
        guard let bundle = Bundle(url: appURL), let bundleIdentifier = bundle.bundleIdentifier else {
            return nil
        }
        let displayName =
            bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? bundle.object(forInfoDictionaryKey: "CFBundleName") as? String
            ?? appURL.deletingPathExtension().lastPathComponent
        let selection = MeetingAudioAppSelection(displayName: displayName, bundleIdentifier: bundleIdentifier)
        return selection.isValid ? selection : nil
    }

    func updateHotkeyPreference(_ preference: HotkeyPreference) {
        do {
            try settingsStore.updateHotkeyPreference(preference)
            reinstallHotkeyIfReady()
        } catch {
            setError(error)
        }
    }

    func customHotkeyDidChange() {
        guard settingsStore.hotkeyPreference == .custom else { return }
        guard permissions.hasAccessibilityPermission else { return }
        guard appState == .ready || appState == .missingModel || isWaitingForCustomShortcut else { return }
        installHotkey()
    }

    func updateDeveloperModeOverride(_ mode: DeveloperMode) {
        do {
            try settingsStore.updateDeveloperModeOverride(mode)
        } catch {
            setError(error)
        }
    }

    func updateOpenAtLogin(_ isEnabled: Bool) {
        do {
            try launchAtLogin.setEnabled(isEnabled)
            try settingsStore.updateOpenAtLogin(launchAtLogin.isEnabled)
        } catch {
            setError(error)
        }
    }

    func updateAppAppearanceMode(_ mode: AppAppearanceMode) {
        do {
            try settingsStore.updateAppAppearanceMode(mode)
            applyAppAppearanceMode(mode)
        } catch {
            setError(error)
        }
    }

    func refreshOpenAtLoginState() {
        do {
            try syncOpenAtLoginState()
        } catch {
            setError(error)
        }
    }

    private func syncOpenAtLoginState() throws {
        let systemIsEnabled = launchAtLogin.isEnabled
        guard settingsStore.openAtLogin != systemIsEnabled else { return }
        try settingsStore.updateOpenAtLogin(systemIsEnabled)
    }

    private func applyAppAppearanceMode(_ mode: AppAppearanceMode) {
        switch mode {
        case .system:
            NSApplication.shared.appearance = nil
        case .light:
            NSApplication.shared.appearance = NSAppearance(named: .aqua)
        case .dark:
            NSApplication.shared.appearance = NSAppearance(named: .darkAqua)
        }
    }

    private func handleTranscriptionError(
        _ error: TranscriptionError,
        historyEntryID: VoiceHistoryEntry.ID = UUID()
    ) {
        switch error {
        case .modelMissing:
            if !isMeetingCaptureActive {
                appState = .missingModel
            }
            errorMessage = error.localizedDescription
            overlay.show(.error(message: error.shortMessage))
            overlay.hide(after: 2.0)
        default:
            presentDictationErrorPreservingMeetingState(error)
        }
        recordHistory(
            rawText: "",
            finalText: "",
            status: .failed,
            errorMessage: error.localizedDescription,
            recording: nil,
            timings: nil,
            id: historyEntryID
        )
    }

    private func handleTranscriptionCancellation() {
        guard !didHandleCurrentTranscriptionCancellation else { return }

        didHandleCurrentTranscriptionCancellation = true
        overlay.cancelFeedback()
        if !isMeetingCaptureActive {
            updateStateAfterModelChange()
        }
        dictationRuntimeState = .idle
    }

    private func finishTranscriptionProcessing(id: UUID?) {
        guard activeTranscriptionID == id else { return }

        transcriptionCancellationKeyMonitor.uninstall()
        transcriptionTask = nil
        activeTranscriptionID = nil
        activeTranscriptionHistoryEntryID = nil
        dictationRuntimeState = .idle
    }

    private func presentDictationErrorPreservingMeetingState(_ error: Error) {
        let overlayMessage = (error as? TranscriptionError)?.shortMessage ?? error.localizedDescription
        if isMeetingCaptureActive || error is RecordingError || error is CoreAudioMicrophoneCaptureError {
            errorMessage = error.localizedDescription
            overlay.show(.error(message: overlayMessage))
            overlay.hide(after: 2.0)
            return
        }

        if let transcriptionError = error as? TranscriptionError {
            appState = .error(transcriptionError.localizedDescription)
            errorMessage = transcriptionError.localizedDescription
            overlay.show(.error(message: transcriptionError.shortMessage))
            overlay.hide(after: 2.0)
            return
        }

        setError(error)
    }

    private func setError(_ error: Error) {
        appState = .error(error.localizedDescription)
        errorMessage = error.localizedDescription
        overlay.show(.error(message: error.localizedDescription))
        overlay.hide(after: 2.0)
    }

    private func recordHistory(for result: DictationPipelineResult, id: VoiceHistoryEntry.ID = UUID()) {
        let status: VoiceHistoryStatus
        if result.didAttemptInsertion {
            insertionFeedbackID = id
            status = .insertAttempted
        } else {
            status = .empty
        }

        recordHistory(
            rawText: result.rawText,
            finalText: result.finalText,
            status: status,
            errorMessage: nil,
            recording: result.recording,
            timings: result.timings,
            modelMetadata: result.modelMetadata,
            diagnosticNotes: result.diagnosticNotes,
            reviewHints: result.reviewHints,
            id: id
        )
    }

    private func recordHistory(
        rawText: String,
        finalText: String,
        status: VoiceHistoryStatus,
        errorMessage: String?,
        recording: RecordingResult?,
        timings: VoicePipelineTimings?,
        modelMetadata: VoiceTranscriptionModelMetadata? = nil,
        diagnosticNotes: [String] = [],
        reviewHints: [WordConfidence] = [],
        id: VoiceHistoryEntry.ID = UUID()
    ) {
        let trimmedRawText = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedFinalText = finalText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasUsefulContent = !trimmedRawText.isEmpty || !trimmedFinalText.isEmpty || errorMessage != nil
        guard hasUsefulContent else { return }

        let entry = VoiceHistoryEntry(
            id: id,
            createdAt: recording?.endedAt ?? Date(),
            duration: recording?.duration,
            rawText: rawText,
            finalText: finalText,
            status: status,
            errorMessage: errorMessage,
            timings: timings,
            modelMetadata: (modelMetadata ?? VoiceTranscriptionModelMetadata(model: selectedModel))
                .withAppVersion(appVersionProvider()),
            diagnosticNotes: diagnosticNotes,
            reviewHints: reviewHints.isEmpty ? nil : reviewHints
        )

        do {
            try historyStore.append(entry)
        } catch {
            AppLogger.error("Failed to save voice history: \(error.localizedDescription)")
        }
    }

    private func updateReadyStateFromAccessibilityPermission() {
        guard permissions.hasAccessibilityPermission else {
            appState = .missingAccessibilityPermission
            errorMessage = Self.accessibilityPermissionRequiredMessage
            return
        }

        accessibilityPermissionPollingTask?.cancel()
        accessibilityPermissionPollingTask = nil
        errorMessage = nil
        installHotkey()
        appState = isModelInstalled ? .ready : .missingModel
        schedulePrepareRecordingIfPossible()
    }

    private func artifactDiagnostics(_ artifact: ModelArtifactStatus) -> String {
        let state = artifact.isPresent ? "OK" : "missing"
        guard let expectedURL = artifact.expectedURL else {
            return state
        }
        return "\(state) at \(expectedURL.path)"
    }

    private func timingDiagnostics(_ timings: VoicePipelineTimings) -> [String] {
        [
            ("Recording", timings.recording),
            ("Preprocessing", timings.preprocessing),
            ("Transcription", timings.transcription),
            ("Normalization", timings.normalization),
            ("Insertion", timings.insertion)
        ]
        .compactMap { row in
            guard let duration = row.1 else { return nil }
            return "\(row.0): \(String(format: "%.3f", duration))s"
        }
    }

    private func updateStateAfterModelChange() {
        guard permissions.microphonePermissionStatus == .authorized else {
            appState = .missingMicrophonePermission
            errorMessage = Self.microphonePermissionRequiredMessage
            return
        }

        guard permissions.hasAccessibilityPermission else {
            appState = .missingAccessibilityPermission
            errorMessage = Self.accessibilityPermissionRequiredMessage
            return
        }

        errorMessage = nil
        appState = isModelInstalled ? .ready : .missingModel
    }

    private func updateStateAfterIncompleteModelDownload() {
        guard permissions.microphonePermissionStatus == .authorized else {
            appState = .missingMicrophonePermission
            errorMessage = Self.microphonePermissionRequiredMessage
            return
        }

        guard permissions.hasAccessibilityPermission else {
            appState = .missingAccessibilityPermission
            errorMessage = Self.accessibilityPermissionRequiredMessage
            return
        }

        errorMessage = nil
        appState = .missingModel
    }
}

nonisolated enum AppControllerDictionaryImportError: LocalizedError, Equatable, Sendable {
    case invalidClipboard
    case stalePreview

    var errorDescription: String? {
        switch self {
        case .invalidClipboard:
            return "Clipboard does not contain valid dictionary CSV."
        case .stalePreview:
            return "The dictionary changed after the import preview was created. Preview the import again before applying it."
        }
    }
}
