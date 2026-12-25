import AppKit
import Foundation

struct MeetingQuietPrompt: Equatable {
    enum Action { case keepRecording, stop }

    let id: UUID
    let reason: MeetingQuietReason
    let elapsed: Int
}

struct MeetingCaptureSnapshot: Equatable {
    let id: UUID
    let elapsed: Int
    let limitMinutes: Int
    let microphone: MeetingSourceHealth
    let systemAudio: MeetingSourceHealth
    let prompt: MeetingQuietPrompt?

    var actionID: UUID { prompt?.id ?? id }
}

@MainActor
final class MeetingRecordingStore {
    private(set) lazy var indicator = MeetingQuietPanelController()
    var onIndicator: (MeetingCaptureSnapshot?) -> Void = { _ in }
    private var captureID: UUID?
    private var lastIndicator: MeetingCaptureSnapshot?

    func enableIndicator() {
        indicator.onAction = { [weak self] id, action in
            self?.respondToIndicator(id: id, action: action)
        }
        onIndicator = { [weak self] in self?.indicator.show($0) }
        indicator.show(lastIndicator)
    }

    @discardableResult
    func respondToIndicator(id: UUID, action: MeetingQuietPrompt.Action) -> Task<Void, Never>? {
        guard lastIndicator?.actionID == id else { return nil }
        if quietPrompt != nil { return respond(to: id, action: action) }
        return action == .stop ? stop() : nil
    }

    private func refreshIndicator() {
        let snapshot = captureID.map {
            MeetingCaptureSnapshot(
                id: $0, elapsed: Int(max(0, state.elapsedTime)),
                limitMinutes: Int((environment.maximumRecordingDuration / 60).rounded()),
                microphone: state.sourceStatus.microphone, systemAudio: state.sourceStatus.systemAudio,
                prompt: quietPrompt)
        }
        guard snapshot != lastIndicator else { return }
        lastIndicator = snapshot
        onIndicator(snapshot)
    }

    var onQuietPrompt: (MeetingQuietPrompt?) -> Void = { _ in }
    private var quietPolicy = MeetingQuietPolicy()
    private var suppressedUntil: TimeInterval?
    private var lastObservation: TimeInterval?
    private var finalWarningDue = false
    private(set) var quietPrompt: MeetingQuietPrompt? {
        didSet {
            if quietPrompt != oldValue {
                onQuietPrompt(quietPrompt)
                refreshIndicator()
            }
        }
    }

    private func resetQuietReminder() {
        captureID = nil
        quietPolicy = MeetingQuietPolicy()
        lastObservation = nil
        suppressedUntil = nil
        finalWarningDue = false
        quietPrompt = nil
        refreshIndicator()
    }

    func updateQuietPrompt(status: MeetingSourceStatus, elapsed: TimeInterval, now: TimeInterval) {
        let warning = environment.maximumRecordingDuration - environment.recordingReminderLeadTime
        if warning > 0, elapsed >= warning { finalWarningDue = true }
        guard !finalWarningDue, !status.hasFailedSource, environment.getAppState() == .meetingRecording else {
            quietPrompt = nil
            return
        }
        // Uptime can pause during sleep while the capture deadline continues to advance.
        if let lastObservation, elapsed - lastObservation > 2 || elapsed < lastObservation {
            quietPolicy = MeetingQuietPolicy()
        }
        lastObservation = elapsed
        guard let reason = quietPolicy.update(status: status, now: now), now >= (suppressedUntil ?? 0) else {
            quietPrompt = nil
            return
        }
        quietPrompt = MeetingQuietPrompt(id: quietPrompt?.id ?? UUID(), reason: reason, elapsed: Int(max(0, elapsed)))
    }

    @discardableResult
    func respond(
        to id: UUID, action: MeetingQuietPrompt.Action,
        now: TimeInterval = ProcessInfo.processInfo.systemUptime
    ) -> Task<Void, Never>? {
        guard quietPrompt?.id == id, environment.getAppState() == .meetingRecording else { return nil }
        quietPrompt = nil
        switch action {
        case .keepRecording:
            suppressedUntil = now + 30 * 60
            return nil
        case .stop:
            return stop()
        }
    }

    private(set) var waitingEntryID: UUID?
    private(set) var retryEntryID: UUID?
    var onPendingRecording: (MeetingHistoryEntry) -> Void = { _ in }

    func invalidateContinuation() {
        waitingEntryID = nil
    }

    func waitForDownload(entryID: UUID) {
        waitingEntryID = entryID
    }

    func finishDownload(eligible: Bool) -> Task<Void, Never>? {
        guard let id = waitingEntryID else { return nil }
        waitingEntryID = nil
        guard eligible, !state.isProcessing else { return nil }
        do {
            guard let entry = try environment.meetingHistoryStore?.loadEntry(id: id),
                entry.recoveryAudio?.isAvailableForRetry() == true
            else { return nil }
            return retry(entry)
        } catch {
            environment.presentError(error)
            return nil
        }
    }

    struct State {
        var elapsedTime: TimeInterval = 0
        var sourceStatus: MeetingSourceStatus = .idle
        var startedAt: Date?
        var activeProcessingID: UUID?
        var statusTask: Task<Void, Never>?
        var recordingLimitTask: Task<Void, Never>?
        var recordingReminderTask: Task<Void, Never>?
        var processingTask: Task<Void, Never>?
        var processingTimeoutTask: Task<Void, Never>?

        var isProcessing: Bool {
            processingTask != nil
        }
    }

    enum Action {
        case startRequested(Date)
        case startSucceeded
        case startFailed(Error)
        case stopRequested(UUID)
        case stopSucceeded(UUID, MeetingHistoryEntry)
        case stopDiscardedNoSpeech(UUID)
        case stopFailed(UUID, Error)
        case cancelSucceeded
        case cancelFailed(Error)
        case retryRequested(UUID)
        case retrySucceeded(UUID, MeetingHistoryEntry)
        case retryFailed(UUID, Error)
        case statusTick(elapsedTime: TimeInterval?, sourceStatus: MeetingSourceStatus)
        case processingCancelRequested(UUID)
        case processingTimedOut(UUID)
        case processingFinished(UUID)
    }

    struct Environment {
        let meetingPipeline: MeetingPipeline?
        let meetingHistoryStore: MeetingHistoryStore?
        let permissions: PermissionsClient
        let settingsStore: AppSettingsStore
        let userPrompts: UserPromptPresenter
        let recordingReminderPresenter: MeetingRecordingReminderPresenter
        let captureStartTimeout: Duration
        let maximumRecordingDuration: TimeInterval
        let recordingReminderLeadTime: TimeInterval
        let processingTimeout: Duration
        let waitForProcessingTimeout: @Sendable (Duration) async throws -> Void
        let runningApplicationBundleIdentifiersProvider: () -> Set<String>
        let canStartMeetingRecording: () -> Bool
        let getAppState: () -> AppState
        let setAppState: (AppState) -> Void
        let setErrorMessage: (String?) -> Void
        let setElapsedTime: (TimeInterval) -> Void
        let setSourceStatus: (MeetingSourceStatus) -> Void
        let setProcessingProgress: (MeetingProcessingProgress?) -> Void
        let presentError: (Error) -> Void
        let refreshBaseState: () -> Void

        init(
            meetingPipeline: MeetingPipeline?,
            meetingHistoryStore: MeetingHistoryStore?,
            permissions: PermissionsClient,
            settingsStore: AppSettingsStore,
            userPrompts: UserPromptPresenter,
            recordingReminderPresenter: MeetingRecordingReminderPresenter,
            captureStartTimeout: Duration,
            maximumRecordingDuration: TimeInterval,
            recordingReminderLeadTime: TimeInterval,
            processingTimeout: Duration,
            waitForProcessingTimeout: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
            runningApplicationBundleIdentifiersProvider: @escaping () -> Set<String>,
            canStartMeetingRecording: @escaping () -> Bool = { true },
            getAppState: @escaping () -> AppState,
            setAppState: @escaping (AppState) -> Void,
            setErrorMessage: @escaping (String?) -> Void,
            setElapsedTime: @escaping (TimeInterval) -> Void,
            setSourceStatus: @escaping (MeetingSourceStatus) -> Void,
            setProcessingProgress: @escaping (MeetingProcessingProgress?) -> Void,
            presentError: @escaping (Error) -> Void,
            refreshBaseState: @escaping () -> Void
        ) {
            self.meetingPipeline = meetingPipeline
            self.meetingHistoryStore = meetingHistoryStore
            self.permissions = permissions
            self.settingsStore = settingsStore
            self.userPrompts = userPrompts
            self.recordingReminderPresenter = recordingReminderPresenter
            self.captureStartTimeout = captureStartTimeout
            self.maximumRecordingDuration = maximumRecordingDuration
            self.recordingReminderLeadTime = recordingReminderLeadTime
            self.processingTimeout = processingTimeout
            self.waitForProcessingTimeout = waitForProcessingTimeout
            self.runningApplicationBundleIdentifiersProvider = runningApplicationBundleIdentifiersProvider
            self.canStartMeetingRecording = canStartMeetingRecording
            self.getAppState = getAppState
            self.setAppState = setAppState
            self.setErrorMessage = setErrorMessage
            self.setElapsedTime = setElapsedTime
            self.setSourceStatus = setSourceStatus
            self.setProcessingProgress = setProcessingProgress
            self.presentError = presentError
            self.refreshBaseState = refreshBaseState
        }
    }

    private static let microphonePermissionRequiredMessage = "Microphone permission is required to record dictation audio locally."
    private static let systemAudioPermissionRequiredMessage = "System Audio permission is required to capture meeting audio locally."
    private static let noSpeechDetectedAlertTitle = "No speech detected"
    private static let noSpeechDetectedAlertMessage = "VoicePen recorded silence, so this meeting was not saved."

    private(set) var state: State
    private let environment: Environment

    init(state: State = State(), environment: Environment) {
        self.state = state
        self.environment = environment
    }

    @discardableResult
    func start(stillAuthorized: @escaping @MainActor () -> Bool = { true }) -> Task<Void, Never>? {
        guard let meetingPipeline = environment.meetingPipeline else { return nil }
        guard environment.canStartMeetingRecording() else { return nil }
        guard acknowledgeMeetingRecordingConsentIfNeeded(), stillAuthorized() else { return nil }

        guard environment.permissions.microphonePermissionStatus == .authorized else {
            environment.setAppState(.missingMicrophonePermission)
            environment.setErrorMessage(Self.microphonePermissionRequiredMessage)
            return nil
        }

        let preflightWarning = preflightSystemAudioSource()
        let timeout = environment.captureStartTimeout
        return Task { [weak self, meetingPipeline] in
            guard let self, stillAuthorized() else { return }
            do {
                send(.startRequested(Date()))
                environment.setErrorMessage(preflightWarning)
                try await AsyncOperationTimeout.run(
                    timeout: timeout,
                    timeoutError: { MeetingRecordingError.captureTimedOut },
                    operation: {
                        try await meetingPipeline.start()
                    }
                )
                send(.startSucceeded)
            } catch {
                send(.startFailed(error))
            }
        }
    }

    private func preflightSystemAudioSource() -> String? {
        let currentSettings = MeetingSystemAudioSourceSettings(
            mode: environment.settingsStore.meetingSystemAudioSourceMode,
            selectedApps: environment.settingsStore.meetingAudioAppSelections
        )
        let result = MeetingSystemAudioSourcePreflight.resolve(
            settings: currentSettings,
            runningBundleIdentifiers: environment.runningApplicationBundleIdentifiersProvider()
        )
        guard result.settings.mode != currentSettings.mode else {
            return result.warning
        }

        do {
            try environment.settingsStore.updateMeetingSystemAudioSourceMode(result.settings.mode)
        } catch {
            environment.presentError(error)
            return error.localizedDescription
        }
        return result.warning
    }

    @discardableResult
    func stop() -> Task<Void, Never>? {
        guard environment.getAppState() == .meetingRecording,
            let meetingPipeline = environment.meetingPipeline,
            !state.isProcessing
        else { return nil }

        let processingID = UUID()
        send(.stopRequested(processingID))

        let task = Task { [weak self, meetingPipeline] in
            guard let self else { return }
            defer {
                send(.processingFinished(processingID))
            }

            do {
                let entry = try await meetingPipeline.stopAndProcess()
                send(.stopSucceeded(processingID, entry))
            } catch let failure as PendingRecordingSaveError {
                guard state.activeProcessingID == processingID else { return }
                finishProcessing(id: processingID)
                var problem = failure
                while problem.canRetry {
                    let response = environment.userPrompts.showAlert(
                        messageText: "Meeting not saved", informativeText: problem.localizedDescription,
                        style: .warning, buttons: ["Retry Save", "Later"], activateBeforeShowing: true)
                    guard response == .alertFirstButtonReturn else { break }
                    do {
                        let entry = try meetingPipeline.savePendingRecording(
                            problem.recording, entryID: problem.entryID, model: problem.model)
                        environment.refreshBaseState()
                        onPendingRecording(entry)
                        return
                    } catch let next as PendingRecordingSaveError {
                        problem = next
                    } catch {
                        environment.presentError(error)
                        return
                    }
                }
                environment.presentError(problem)
            } catch MeetingPipelineNoSpeechError.noSpeechDetected {
                send(.stopDiscardedNoSpeech(processingID))
            } catch {
                send(.stopFailed(processingID, error))
            }
        }
        state.processingTask = task
        return task
    }

    @discardableResult
    func cancel() -> Task<Void, Never>? {
        guard environment.getAppState() == .meetingRecording,
            let meetingPipeline = environment.meetingPipeline
        else { return nil }

        resetQuietReminder()
        return Task { [weak self, meetingPipeline] in
            guard let self else { return }
            do {
                try await meetingPipeline.cancel()
                send(.cancelSucceeded)
            } catch {
                send(.cancelFailed(error))
            }
        }
    }

    @discardableResult
    func cancelProcessing() -> Task<Void, Never>? {
        guard environment.getAppState() == .meetingProcessing,
            let processingID = state.activeProcessingID,
            state.processingTask != nil
        else { return nil }

        return Task { [weak self] in
            self?.send(.processingCancelRequested(processingID))
        }
    }

    @discardableResult
    func retry(_ entry: MeetingHistoryEntry) -> Task<Void, Never>? {
        let appState = environment.getAppState()
        guard appState != .meetingRecording,
            appState != .meetingProcessing,
            let meetingPipeline = environment.meetingPipeline,
            !state.isProcessing
        else { return nil }

        let processingID = UUID()
        retryEntryID = entry.id
        updateElapsedTime(entry.duration)
        send(.retryRequested(processingID))

        let task = Task { [weak self, meetingPipeline] in
            guard let self else { return }
            defer {
                send(.processingFinished(processingID))
            }

            do {
                let retriedEntry = try await meetingPipeline.retryProcessing(entry)
                send(.retrySucceeded(processingID, retriedEntry))
            } catch {
                send(.retryFailed(processingID, error))
            }
        }
        state.processingTask = task
        return task
    }

    func deleteEntry(id: MeetingHistoryEntry.ID) {
        if waitingEntryID == id { invalidateContinuation() }
        do {
            try environment.meetingHistoryStore?.delete(id: id)
        } catch {
            environment.presentError(error)
        }
    }

    func send(_ action: Action) {
        switch action {
        case let .startRequested(startedAt):
            resetQuietReminder()
            environment.setAppState(.meetingRecording)
            environment.setErrorMessage(nil)
            state.startedAt = startedAt
            updateElapsedTime(0)

        case .startSucceeded:
            guard state.startedAt != nil, environment.getAppState() == .meetingRecording else { return }
            captureID = UUID()
            refreshIndicator()
            startStatusUpdates()
            startRecordingLimitMonitor()
            startRecordingReminderMonitor()

        case let .startFailed(error):
            resetQuietReminder()
            handleStartError(error)

        case let .stopRequested(processingID):
            state.activeProcessingID = processingID
            environment.setAppState(.meetingProcessing)
            environment.setProcessingProgress(nil)
            stopStatusUpdates()
            startProcessingTimeoutMonitor(id: processingID)

        case let .stopSucceeded(processingID, entry):
            guard state.activeProcessingID == processingID else { return }
            updateElapsedTime(entry.duration)
            environment.refreshBaseState()
            environment.setErrorMessage(nil)
            if entry.recoveryAudio?.pendingModel != nil {
                finishProcessing(id: processingID)
                onPendingRecording(entry)
            }

        case let .stopDiscardedNoSpeech(processingID):
            guard state.activeProcessingID == processingID else { return }
            finishProcessing(id: processingID)
            stopStatusUpdates()
            updateElapsedTime(0)
            environment.refreshBaseState()
            environment.setErrorMessage(nil)
            showNoSpeechDetectedAlert()

        case let .stopFailed(processingID, error):
            guard state.activeProcessingID == processingID else { return }
            stopStatusUpdates()
            environment.presentError(error)

        case .cancelSucceeded:
            stopStatusUpdates()
            updateElapsedTime(0)
            updateSourceStatus(.idle)
            environment.setProcessingProgress(nil)
            environment.refreshBaseState()
            environment.setErrorMessage(nil)

        case let .cancelFailed(error):
            resetQuietReminder()
            environment.presentError(error)

        case let .retryRequested(processingID):
            state.activeProcessingID = processingID
            environment.setAppState(.meetingProcessing)
            environment.setProcessingProgress(nil)
            startProcessingTimeoutMonitor(id: processingID)

        case let .retrySucceeded(processingID, entry):
            guard state.activeProcessingID == processingID else { return }
            updateElapsedTime(entry.duration)
            environment.refreshBaseState()
            environment.setErrorMessage(nil)

        case let .retryFailed(processingID, error):
            guard state.activeProcessingID == processingID else { return }
            environment.presentError(error)

        case let .statusTick(elapsedTime, sourceStatus):
            updateSourceStatus(sourceStatus)
            if let elapsedTime {
                updateElapsedTime(elapsedTime)
                updateQuietPrompt(status: sourceStatus, elapsed: elapsedTime, now: ProcessInfo.processInfo.systemUptime)
            }
            refreshIndicator()

        case let .processingCancelRequested(processingID):
            guard state.activeProcessingID == processingID,
                environment.getAppState() == .meetingProcessing
            else { return }

            AppLogger.info("Meeting processing canceled by user")
            environment.meetingPipeline?.prepareForProcessingCancellation(.userCancelled)
            state.processingTask?.cancel()
            finishProcessing(id: processingID)
            environment.refreshBaseState()
            environment.setErrorMessage(nil)

        case let .processingTimedOut(processingID):
            guard state.activeProcessingID == processingID,
                environment.getAppState() == .meetingProcessing
            else { return }

            AppLogger.error("Meeting processing timed out")
            environment.meetingPipeline?.prepareForProcessingCancellation(.timedOut)
            state.processingTask?.cancel()
            finishProcessing(id: processingID)
            environment.presentError(TranscriptionError.transcriptionTimedOut)

        case let .processingFinished(processingID):
            finishProcessing(id: processingID)
        }
    }

    private func acknowledgeMeetingRecordingConsentIfNeeded() -> Bool {
        guard !environment.settingsStore.hasAcknowledgedMeetingRecordingConsent else { return true }

        let response = environment.userPrompts.showAlert(
            messageText: "Start meeting recording?",
            informativeText: """
                VoicePen will record microphone and system audio only after you start Meeting Recording. Transcription runs locally, raw audio is temporary, and meeting output is saved as transcript history.
                """,
            style: .informational,
            buttons: ["Start Recording", "Cancel"],
            activateBeforeShowing: true
        )

        guard response == .alertFirstButtonReturn else { return false }
        do {
            try environment.settingsStore.updateMeetingRecordingConsentAcknowledged(true)
            return true
        } catch {
            environment.presentError(error)
            return false
        }
    }

    private func handleStartError(_ error: Error) {
        if let meetingError = error as? MeetingRecordingError,
            meetingError == .systemAudioPermissionDenied
        {
            environment.setAppState(.missingSystemAudioPermission)
            environment.setErrorMessage(Self.systemAudioPermissionRequiredMessage)
            return
        }

        if error is CoreAudioMicrophoneCaptureError || error is RecordingError || (error as? MeetingRecordingError) == .captureTimedOut {
            environment.refreshBaseState()
            environment.setErrorMessage(error.localizedDescription)
            return
        }
        environment.presentError(error)
    }

    private func showNoSpeechDetectedAlert() {
        _ = environment.userPrompts.showAlert(
            messageText: Self.noSpeechDetectedAlertTitle,
            informativeText: Self.noSpeechDetectedAlertMessage,
            style: .informational,
            buttons: ["OK"],
            activateBeforeShowing: true
        )
    }

    private func startStatusUpdates() {
        state.statusTask?.cancel()
        state.statusTask = Task { @MainActor [weak self] in
            while let self, !Task.isCancelled {
                let appState = environment.getAppState()
                let elapsedTime =
                    appState == .meetingRecording
                    ? Date().timeIntervalSince(state.startedAt ?? Date())
                    : nil
                let sourceStatus = environment.meetingPipeline?.sourceStatus ?? .idle
                send(.statusTick(elapsedTime: elapsedTime, sourceStatus: sourceStatus))
                if appState == .meetingRecording, sourceStatus.hasFailedSource {
                    _ = stop()
                    return
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }

    private func startRecordingLimitMonitor() {
        stopRecordingLimitMonitor()
        let sleepDuration = recordingTimerDuration(until: environment.maximumRecordingDuration)

        state.recordingLimitTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: sleepDuration)
            } catch {
                return
            }

            guard let self,
                environment.getAppState() == .meetingRecording
            else { return }

            _ = stop()
        }
    }

    private func startRecordingReminderMonitor() {
        stopRecordingReminderMonitor()
        let reminderOffset = environment.maximumRecordingDuration - environment.recordingReminderLeadTime
        guard environment.recordingReminderLeadTime > 0, reminderOffset > 0 else { return }

        let sleepDuration = recordingTimerDuration(until: reminderOffset)

        state.recordingReminderTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(for: sleepDuration)
            } catch {
                return
            }

            guard let self,
                environment.getAppState() == .meetingRecording
            else { return }

            finalWarningDue = true
            quietPrompt = nil
            environment.recordingReminderPresenter.showMeetingRecordingStillRunningReminder()
        }
    }

    private func recordingTimerDuration(until recordingElapsedTime: TimeInterval) -> Duration {
        let startedAt = state.startedAt ?? Date()
        let elapsedTime = Date().timeIntervalSince(startedAt)
        let remainingTime = max(0, recordingElapsedTime - elapsedTime)
        return Self.duration(seconds: remainingTime)
    }

    private func stopStatusUpdates() {
        resetQuietReminder()
        state.statusTask?.cancel()
        state.statusTask = nil
        stopRecordingLimitMonitor()
        stopRecordingReminderMonitor()
        state.startedAt = nil
        updateSourceStatus(.idle)
    }

    private func stopRecordingLimitMonitor() {
        state.recordingLimitTask?.cancel()
        state.recordingLimitTask = nil
    }

    private func stopRecordingReminderMonitor() {
        state.recordingReminderTask?.cancel()
        state.recordingReminderTask = nil
    }

    private func startProcessingTimeoutMonitor(id: UUID) {
        state.processingTimeoutTask?.cancel()
        let timeout = environment.processingTimeout
        let wait = environment.waitForProcessingTimeout
        state.processingTimeoutTask = Task { @MainActor [weak self] in
            do {
                try await wait(timeout)
                try Task.checkCancellation()
            } catch {
                return
            }

            self?.send(.processingTimedOut(id))
        }
    }

    private func finishProcessing(id: UUID) {
        guard state.activeProcessingID == id else { return }

        state.processingTimeoutTask?.cancel()
        state.processingTimeoutTask = nil
        state.processingTask = nil
        retryEntryID = nil
        state.activeProcessingID = nil
        environment.setProcessingProgress(nil)
    }

    private func updateElapsedTime(_ elapsedTime: TimeInterval) {
        state.elapsedTime = elapsedTime
        environment.setElapsedTime(elapsedTime)
    }

    private func updateSourceStatus(_ sourceStatus: MeetingSourceStatus) {
        state.sourceStatus = sourceStatus
        environment.setSourceStatus(sourceStatus)
    }

    private static func duration(seconds: TimeInterval) -> Duration {
        let nanoseconds = Int64(max(0, (seconds * 1_000_000_000).rounded(.up)))
        return .nanoseconds(nanoseconds)
    }
}
