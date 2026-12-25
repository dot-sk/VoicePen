import SwiftUI

struct MeetingHistoryActions {
    var retryTitle = "Transcribe"
    var requestedMeeting: MainWindowNavigationRequest?
    var missingModelName: String?
    var downloadingEntryID: UUID?
    var processingEntryID: UUID?
    var downloadProgress: Double?
    var busy = false
    let retryProcessing: (MeetingHistoryEntry) -> Void
    let copyTranscript: (MeetingHistoryEntry) -> Void
    let deleteEntry: (MeetingHistoryEntry.ID) -> Void
    let cleanupExpiredRecoveryAudio: () -> Void
    let existingArchivedAudioURLs: (MeetingHistoryEntry) -> [URL]
    let revealArchivedAudio: (MeetingHistoryEntry) -> Void
    let toggleRecording: () -> Bool
    let cancelRecording: () -> Void

    init(
        retryProcessing: @escaping (MeetingHistoryEntry) -> Void,
        copyTranscript: @escaping (MeetingHistoryEntry) -> Void,
        deleteEntry: @escaping (MeetingHistoryEntry.ID) -> Void,
        cleanupExpiredRecoveryAudio: @escaping () -> Void,
        existingArchivedAudioURLs: @escaping (MeetingHistoryEntry) -> [URL],
        revealArchivedAudio: @escaping (MeetingHistoryEntry) -> Void,
        toggleRecording: @escaping () -> Bool,
        cancelRecording: @escaping () -> Void
    ) {
        self.retryProcessing = retryProcessing
        self.copyTranscript = copyTranscript
        self.deleteEntry = deleteEntry
        self.cleanupExpiredRecoveryAudio = cleanupExpiredRecoveryAudio
        self.existingArchivedAudioURLs = existingArchivedAudioURLs
        self.revealArchivedAudio = revealArchivedAudio
        self.toggleRecording = toggleRecording
        self.cancelRecording = cancelRecording
    }

    @MainActor
    init(controller: AppController) {
        self.init(
            retryProcessing: { controller.retryMeetingProcessing($0) },
            copyTranscript: { controller.copyMeetingTranscript($0) },
            deleteEntry: { controller.deleteMeetingEntry(id: $0) },
            cleanupExpiredRecoveryAudio: { controller.cleanupExpiredMeetingRecoveryAudio() },
            existingArchivedAudioURLs: { controller.existingArchivedAudioURLs(for: $0) },
            revealArchivedAudio: { controller.revealArchivedAudio(for: $0) },
            toggleRecording: {
                if controller.appState.isMeetingCaptureActive {
                    controller.stopMeetingRecording()
                    return true
                }

                guard controller.canStartMeetingRecording else {
                    return false
                }

                controller.startMeetingRecording()
                return true
            },
            cancelRecording: { controller.cancelMeetingRecording() }
        )
        requestedMeeting = controller.mainWindowNavigationRequest
        downloadingEntryID = controller.isDownloadingModel ? controller.meetingStore.waitingEntryID : nil
        processingEntryID = controller.appState == .meetingProcessing ? controller.meetingStore.retryEntryID : nil
        downloadProgress = controller.modelDownloadProgress
        busy = controller.appState.showsMeetingRecordingPanel || controller.dictationRuntimeState != .idle
        missingModelName = controller.isModelInstalled ? nil : controller.selectedModel.displayName
        retryTitle = controller.isModelInstalled ? "Transcribe" : "Download & Transcribe"
    }

    static let preview = MeetingHistoryActions(
        retryProcessing: { _ in },
        copyTranscript: { _ in },
        deleteEntry: { _ in },
        cleanupExpiredRecoveryAudio: {},
        existingArchivedAudioURLs: { entry in
            entry.archivedAudioURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        },
        revealArchivedAudio: { _ in },
        toggleRecording: { false },
        cancelRecording: {}
    )
}

struct MeetingRecordingControlsState: Equatable {
    var isCaptureActive: Bool
    var canStartRecording: Bool
    var missingModelName: String?

    @MainActor
    init(controller: AppController) {
        self.init(
            isCaptureActive: controller.appState.isMeetingCaptureActive,
            canStartRecording: controller.canStartMeetingRecording
        )
        missingModelName = controller.isModelInstalled ? nil : controller.selectedModel.displayName
    }

    init(isCaptureActive: Bool = false, canStartRecording: Bool = true) {
        self.isCaptureActive = isCaptureActive
        self.canStartRecording = canStartRecording
    }
}

struct MeetingsView: View {
    @ObservedObject var meetingHistoryStore: MeetingHistoryStore
    let recordingState: MeetingRecordingControlsState
    private var processing: MeetingProcessingControl?
    let actions: MeetingHistoryActions
    @State private var selectedID: MeetingHistoryEntry.ID?
    @State private var entryPendingDeletion: MeetingHistoryEntry?
    @State private var focusedEntry: MeetingHistoryEntry?
    @State private var focusedTextUIState: TranscriptTextUIState?
    @State private var searchText = ""
    @State private var listModel = TranscriptWorkspaceListModel<MeetingHistoryEntry>(
        entries: [],
        entryIDs: [],
        dayGroups: []
    )

    @MainActor
    init(controller: AppController, meetingHistoryStore: MeetingHistoryStore) {
        self.meetingHistoryStore = meetingHistoryStore
        recordingState = MeetingRecordingControlsState(controller: controller)
        actions = MeetingHistoryActions(controller: controller)
        processing = MeetingProcessingControl(controller: controller)
    }

    init(
        meetingHistoryStore: MeetingHistoryStore,
        recordingState: MeetingRecordingControlsState = MeetingRecordingControlsState(),
        actions: MeetingHistoryActions
    ) {
        self.meetingHistoryStore = meetingHistoryStore
        self.recordingState = recordingState
        self.actions = actions
    }

    private var selectedSummaryEntry: MeetingHistoryEntry? {
        guard let selectedID else {
            return listModel.entries.first
        }
        return listModel.entries.first { $0.id == selectedID } ?? listModel.entries.first
    }

    var body: some View {
        TranscriptWorkspaceView(
            selectedID: $selectedID,
            searchText: $searchText,
            listModel: listModel,
            hasSourceEntries: !meetingHistoryStore.entries.isEmpty,
            libraryTitle: "Meetings",
            isRecording: recordingState.isCaptureActive,
            missingModelName: recordingState.missingModelName,
            emptyTitle: recordingState.isCaptureActive ? "Recording meeting" : "No meetings yet",
            emptyDescription: recordingState.isCaptureActive
                ? "Stop recording to save this meeting." : "Finished meeting transcripts will appear here.",
            emptyArtwork: recordingState.isCaptureActive ? "ListikProcessing" : "ListikSleep",
            noMatchesTitle: "No meetings found",
            noMatchesDescription: "Try another search query."
        ) {
            meetingRecordingControls
        } rowContent: { entry in
            MeetingRowView(
                entry: entry,
                retryTitle: actions.retryTitle,
                retryAction: { actions.retryProcessing(entry) },
                copyAction: { actions.copyTranscript(entry) },
                deleteAction: { entryPendingDeletion = entry }
            )
        } centerContent: { entry in
            MeetingTranscriptWorkspace(
                entry: focusedEntry(for: entry),
                textUIState: textUIState(for: focusedEntry(for: entry)),
                actions: actions
            )
        } sidebarContent: { entry in
            MeetingMetadataSection(
                entry: focusedEntry(for: entry),
                textUIState: textUIState(for: focusedEntry(for: entry)),
                actions: actions,
                deleteAction: { entryPendingDeletion = $0 }
            )
        }
        .onAppear {
            refreshListModel()
            actions.cleanupExpiredRecoveryAudio()
            selectedID = selectedID ?? actions.requestedMeeting?.meetingID ?? listModel.entries.first?.id
        }
        .onChange(of: actions.requestedMeeting) { _, request in
            guard let id = request?.meetingID else { return }
            searchText = ""
            selectedID = id
        }
        .onChange(of: meetingHistoryStore.entries) { _, _ in
            focusedEntry = nil
            focusedTextUIState = nil
            refreshListModel()
        }
        .onChange(of: searchText) { _, _ in
            refreshListModel()
            if !listModel.entries.contains(where: { $0.id == focusedEntry?.id }) {
                focusedEntry = nil
                focusedTextUIState = nil
                refreshListModel()
            }
        }
        .onChange(of: selectedID) { _, newSelectedID in
            if focusedEntry?.id != newSelectedID {
                focusedEntry = nil
                focusedTextUIState = nil
                refreshListModel()
            }
        }
        .task(id: selectedID) {
            await Task.yield()
            loadFocusedEntry()
        }
        .alert("Delete meeting?", isPresented: deleteConfirmationBinding) {
            Button("Delete", role: .destructive) {
                if let entryPendingDeletion {
                    actions.deleteEntry(entryPendingDeletion.id)
                }
                entryPendingDeletion = nil
            }
            Button("Cancel", role: .cancel) {
                entryPendingDeletion = nil
            }
        } message: {
            Text("This removes only the selected meeting transcript.")
        }
    }

    @ViewBuilder
    private var meetingRecordingControls: some View {
        if recordingState.isCaptureActive {
            Button(role: .destructive, action: actions.cancelRecording) {
                Label("Cancel Meeting Recording", systemImage: "xmark")
                    .labelStyle(.iconOnly)
            }
            .transcriptGlassButton()
            .help("Cancel Meeting Recording")
            Button {
                _ = actions.toggleRecording()
            } label: {
                Label("Stop", systemImage: "stop.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.extraLarge)
            .buttonBorderShape(.capsule)
            .tint(.red)
            .help("Stop Meeting Recording (⌘R)")
            .accessibilityLabel("Stop Meeting Recording")
        } else if let processing {
            processing
        } else {
            RecordMeetingButton(enabled: recordingState.canStartRecording) { _ = actions.toggleRecording() }
        }
    }

    private var deleteConfirmationBinding: Binding<Bool> {
        Binding(
            get: { entryPendingDeletion != nil },
            set: { isPresented in
                if !isPresented {
                    entryPendingDeletion = nil
                }
            }
        )
    }

    private func loadFocusedEntry() {
        guard let selectedSummaryEntry else {
            focusedEntry = nil
            focusedTextUIState = nil
            refreshListModel()
            return
        }

        do {
            let loadedEntry = try meetingHistoryStore.loadEntry(id: selectedSummaryEntry.id) ?? selectedSummaryEntry
            focusedEntry = loadedEntry
            focusedTextUIState = TranscriptTextUIState.make(
                text: MeetingHistoryStore.displayText(for: loadedEntry),
                previous: focusedTextUIState
            )
            refreshListModel()
        } catch {
            focusedEntry = selectedSummaryEntry
            focusedTextUIState = textUIState(for: selectedSummaryEntry)
            refreshListModel()
        }
    }

    private func focusedEntry(for entry: MeetingHistoryEntry?) -> MeetingHistoryEntry? {
        guard let entry else { return nil }
        return focusedEntry?.id == entry.id ? focusedEntry : entry
    }

    private func textUIState(for entry: MeetingHistoryEntry?) -> TranscriptTextUIState {
        guard let entry else { return .empty }
        if focusedEntry?.id == entry.id, let focusedTextUIState {
            return focusedTextUIState
        }
        return meetingHistoryStore.transcriptTextUIStates[entry.id] ?? .empty
    }

    private func refreshListModel() {
        let entries = MeetingHistoryFilter(query: searchText)
            .filteredEntries(from: searchableEntries())
        listModel = TranscriptWorkspaceListModel(entries: entries, entryDate: \.createdAt)
    }

    private func searchableEntries() -> [MeetingHistoryEntry] {
        guard let focusedEntry else {
            return meetingHistoryStore.entries
        }
        return meetingHistoryStore.entries.map { entry in
            entry.id == focusedEntry.id ? focusedEntry : entry
        }
    }
}

struct RecordMeetingButton: View {
    @Environment(\.voicePenTheme) private var theme
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Circle().frame(width: 10, height: 10)
                Text("Record meeting").fontWeight(.semibold)
                Text("⌘R").font(.caption.weight(.medium)).opacity(0.85)
            }
            .font(.system(size: 13))
        }
        .buttonStyle(.borderedProminent)
        .buttonBorderShape(.capsule)
        .controlSize(.extraLarge)
        .tint(theme.actionFill)
        .disabled(!enabled)
        .help("Record meeting (⌘R)")
        .accessibilityLabel("Record meeting")
    }
}

private struct MeetingRowView: View {
    let entry: MeetingHistoryEntry
    let retryTitle: String
    let retryAction: () -> Void
    let copyAction: () -> Void
    let deleteAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(entry.createdAt.formatted(date: .omitted, time: .shortened))
                Spacer()
                Text(MeetingDurationFormatter.recordingText(entry.duration))
            }
            .font(.system(size: 13).monospacedDigit())
            .foregroundStyle(.secondary)
            .help(entry.createdAt.formatted(date: .complete, time: .standard))

            if entry.status != .completed {
                Label(statusTitle, systemImage: statusIcon)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }
            Text(entry.previewText)
                .font(.system(size: 14))
                .lineSpacing(2)
                .lineLimit(2)
        }
        .accessibilityHint(entry.displayStatus)
        .contextMenu {
            if entry.recoveryAudio != nil {
                Button {
                    retryAction()
                } label: {
                    Label(retryTitle, systemImage: "arrow.clockwise")
                }
                .disabled(!isRecoveryAudioAvailable)
            }

            Button {
                copyAction()
            } label: {
                Label("Copy Transcript", systemImage: "doc.on.doc")
            }
            .disabled(entry.transcriptText.trimmed.isEmpty)

            Button(role: .destructive) {
                deleteAction()
            } label: {
                Label("Delete Meeting", systemImage: "trash")
            }
        }
    }

    private var statusTitle: String {
        entry.displayStatus
    }

    private var statusIcon: String {
        if case .available = entry.recoveryState { return "clock" }
        switch entry.status {
        case .completed:
            return "checkmark.circle"
        case .partial:
            return "exclamationmark.triangle"
        case .failed:
            return "xmark.octagon"
        }
    }

    private var statusColor: Color {
        if case .available = entry.recoveryState { return .secondary }
        switch entry.status {
        case .completed:
            return .green
        case .partial:
            return .orange
        case .failed:
            return .red
        }
    }

    private var isRecoveryAudioAvailable: Bool {
        guard let recoveryAudio = entry.recoveryAudio else {
            return false
        }
        return recoveryAudio.isAvailableForRetry()
    }
}

private struct MeetingTranscriptWorkspace: View {
    let entry: MeetingHistoryEntry?
    let textUIState: TranscriptTextUIState
    let actions: MeetingHistoryActions

    var body: some View {
        Group {
            if let entry {
                if let recovery = entry.recoveryState {
                    recoveryView(entry, recovery)
                } else {
                    transcriptWorkspace(for: entry)
                }
            } else {
                ContentUnavailableView(
                    "Select a meeting",
                    systemImage: "text.bubble",
                    description: Text("Saved meeting transcripts will appear here.")
                )
            }
        }
    }

    @ViewBuilder
    private func recoveryView(_ entry: MeetingHistoryEntry, _ state: MeetingHistoryEntry.RecoveryState) -> some View {
        switch state {
        case let .available(deadline):
            VStack(spacing: 14) {
                if actions.processingEntryID == entry.id {
                    ProgressView()
                    Text("Transcribing meeting").font(.title2.weight(.semibold))
                } else if actions.downloadingEntryID == entry.id {
                    ProgressView(value: actions.downloadProgress).frame(width: 180)
                    Text("Downloading model").font(.title2.weight(.semibold))
                    Text("Transcription will start automatically when the model is ready.")
                } else {
                    Image("Listik").resizable().scaledToFit().frame(width: 80).accessibilityHidden(true)
                    Text("Recording saved").font(.title2.weight(.semibold))
                    if let model = actions.missingModelName {
                        Text("Download \(model) to transcribe this meeting on your Mac.")
                    } else {
                        Text("Your model is ready. You can transcribe this recording on your Mac.")
                    }
                    Button(actions.retryTitle) { actions.retryProcessing(entry) }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.extraLarge)
                        .buttonBorderShape(.capsule)
                        .disabled(actions.busy)
                }
                Text("Audio available until \(deadline.formatted(date: .abbreviated, time: .shortened))")
                    .font(.callout).foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .expired, .unavailable:
            ContentUnavailableView {
                Label {
                    Text(entry.displayStatus)
                } icon: {
                    Image("ListikError").resizable().scaledToFit().frame(width: 80)
                }
            } description: {
                Text(entry.pendingNotice ?? "VoicePen can’t read the saved audio for this meeting.")
            }
        }
    }

    private func transcriptWorkspace(for entry: MeetingHistoryEntry) -> some View {
        TranscriptTextEditor(
            heading: TranscriptHeading(date: entry.createdAt, duration: entry.duration, isMeeting: true, speakerCount: entry.speakerCount),
            text: MeetingHistoryStore.displayText(for: entry),
            textSnapshot: textUIState.snapshot,
            selectionResetID: entry.id,
            copyAction: {
                actions.copyTranscript(entry)
            },
            isSecondaryText: entry.transcriptText.trimmed.isEmpty,
            isCopyDisabled: entry.transcriptText.trimmed.isEmpty
        )
    }
}

private struct MeetingMetadataSection: View {
    let entry: MeetingHistoryEntry?
    let textUIState: TranscriptTextUIState
    let actions: MeetingHistoryActions
    let deleteAction: (MeetingHistoryEntry) -> Void

    var body: some View {
        if let entry {
            let delete = { deleteAction(entry) }
            TranscriptInspector(
                heading: TranscriptHeading(date: entry.createdAt, duration: entry.duration, isMeeting: true, speakerCount: entry.speakerCount),
                deleteTitle: "Delete recording",
                delete: delete
            ) {
                TranscriptMetadataGrid(rows: overviewRows(for: entry))
                if let recoveryAudio = entry.recoveryAudio {
                    TranscriptSidebarSection(recoveryAudioStatusTitle(for: recoveryAudio)) {
                        Text(recoveryAudioStatusMessage(for: recoveryAudio))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    if entry.recoveryState == nil {
                        retryButton(for: entry)
                    }
                }
                if entry.recoveryState == nil, let error = entry.errorMessage, !error.trimmed.isEmpty {
                    TranscriptSidebarSection("Processing error") {
                        Text(error).font(.callout).textSelection(.enabled)
                    }
                }
                if !actions.existingArchivedAudioURLs(entry).isEmpty {
                    revealArchivedAudioButton(for: entry)
                }
            } processing: {
                TranscriptMetadataGrid(rows: processingRows(for: entry))
            }
        }
    }

    private func overviewRows(for entry: MeetingHistoryEntry) -> [(label: String, value: String)] {
        var rows = [
            ("Status", entry.displayStatus),
            ("Recorded", entry.createdAt.formatted(date: .abbreviated, time: .standard)),
            ("Duration", MeetingDurationFormatter.recordingText(entry.duration)),
            ("Microphone", entry.sourceFlags.microphoneCaptured ? "Captured" : "Not captured"),
            ("System audio", entry.sourceFlags.systemAudioCaptured ? "Captured" : "Not captured"),
            ("Speakers detected", speakerCountText(for: entry))
        ]
        if !entry.transcriptText.isEmpty { rows.append(("Text", textUIState.metrics.statusText)) }
        return rows
    }

    private func retryButton(for entry: MeetingHistoryEntry) -> some View {
        Button {
            actions.retryProcessing(entry)
        } label: {
            Label(actions.retryTitle, systemImage: "arrow.clockwise")
        }
        .disabled(!isRecoveryAudioAvailable(entry))
        .help(actions.retryTitle)
        .accessibilityLabel(actions.retryTitle)
    }

    private func revealArchivedAudioButton(for entry: MeetingHistoryEntry) -> some View {
        Button {
            actions.revealArchivedAudio(entry)
        } label: {
            Label("Reveal in Finder", systemImage: "folder")
        }
        .help("Reveal in Finder")
        .accessibilityLabel("Reveal in Finder")
    }

    private func processingRows(for entry: MeetingHistoryEntry) -> [(label: String, value: String)] {
        var rows: [(label: String, value: String)] = [
            ("ASR model", decodedByText(for: entry))
        ]

        if entry.sourceFlags.partial {
            rows.append(("Incomplete", "Yes"))
        }
        if let appVersionText = entry.modelMetadata?.visibleAppVersion {
            rows.append(("App version", appVersionText))
        }
        if let timecodesStatusText = timecodesStatusText() {
            rows.append(("Timecodes", timecodesStatusText))
        }
        rows.append(("Processing time", processingTimeText(for: entry)))
        rows.append(contentsOf: pipelineTimingRows(for: entry))
        return rows
    }

    private func decodedByText(for entry: MeetingHistoryEntry) -> String {
        entry.modelMetadata?.displayName ?? "Unknown"
    }

    private func timecodesStatusText() -> String? {
        if textUIState.containsTimecode {
            return nil
        }
        return "Not present"
    }

    private func processingTimeText(for entry: MeetingHistoryEntry) -> String {
        let total = [
            entry.timings?.preprocessing,
            entry.timings?.transcription,
            entry.timings?.diarization
        ]
        .compactMap { $0 }
        .reduce(0, +)

        guard total > 0 else {
            return "Unknown"
        }

        return formatProcessingDuration(total)
    }

    private func pipelineTimingRows(for entry: MeetingHistoryEntry) -> [(label: String, value: String)] {
        guard let timings = entry.timings else {
            return []
        }

        return [
            ("Preprocessing", timings.preprocessing),
            ("ASR", timings.transcription),
            ("Diarization", timings.diarization)
        ]
        .compactMap { row in
            guard let duration = row.1 else { return nil }
            return (row.0, formatProcessingDuration(duration))
        }
    }

    private func formatProcessingDuration(_ duration: TimeInterval) -> String {
        if duration < 1 {
            return "\(Int((duration * 1_000).rounded())) ms"
        }

        return String(format: "%.2f s", duration)
    }

    private func speakerCountText(for entry: MeetingHistoryEntry) -> String {
        entry.speakerCount.map(String.init) ?? "—"
    }

    private func isRecoveryAudioAvailable(_ entry: MeetingHistoryEntry) -> Bool {
        guard let recoveryAudio = entry.recoveryAudio else {
            return false
        }
        return recoveryAudio.isAvailableForRetry()
    }

    private func recoveryAudioStatusTitle(for recoveryAudio: MeetingRecoveryAudioManifest) -> String {
        !recoveryAudio.isAvailableForRetry()
            ? "Audio unavailable"
            : "Audio saved locally for retry"
    }

    private func recoveryAudioStatusMessage(for recoveryAudio: MeetingRecoveryAudioManifest) -> String {
        if recoveryAudio.isExpired(at: Date()) {
            return "The retry window has expired."
        }

        if !recoveryAudio.isAvailableForRetry() {
            return "The saved audio files are missing or unreadable."
        }

        return "Retry is available until \(recoveryAudio.expiresAt.formatted(date: .abbreviated, time: .shortened))."
    }
}
