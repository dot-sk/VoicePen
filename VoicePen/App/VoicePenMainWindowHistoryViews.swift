import SwiftUI

struct SessionHistoryActions {
    var requestedDictation: MainWindowNavigationRequest?
    var saveRule: ((String, String) throws -> Void)?
    let copyText: (String) -> Void
    let insertText: (String) -> Void
    let deleteEntry: (VoiceHistoryEntry.ID) -> Void
    let existingArchivedAudioURLs: (VoiceHistoryEntry) -> [URL]
    let revealArchivedAudio: (VoiceHistoryEntry) -> Void

    init(
        copyText: @escaping (String) -> Void,
        insertText: @escaping (String) -> Void,
        deleteEntry: @escaping (VoiceHistoryEntry.ID) -> Void,
        existingArchivedAudioURLs: @escaping (VoiceHistoryEntry) -> [URL],
        revealArchivedAudio: @escaping (VoiceHistoryEntry) -> Void
    ) {
        self.copyText = copyText
        self.insertText = insertText
        self.deleteEntry = deleteEntry
        self.existingArchivedAudioURLs = existingArchivedAudioURLs
        self.revealArchivedAudio = revealArchivedAudio
    }

    @MainActor
    init(controller: AppController) {
        self.init(
            copyText: { controller.copyToClipboard($0) },
            insertText: { controller.insertText($0) },
            deleteEntry: { controller.deleteHistoryEntry(id: $0) },
            existingArchivedAudioURLs: { controller.existingArchivedAudioURLs(for: $0) },
            revealArchivedAudio: { controller.revealArchivedAudio(for: $0) }
        )
        requestedDictation = controller.mainWindowNavigationRequest
        saveRule = { from, to in
            let store = controller.dictionaryStore
            try store.upsertEntry(TranscriptCorrection.make(from: from, to: to, existing: store.entries))
        }
    }

    static let preview = SessionHistoryActions(
        copyText: { _ in },
        insertText: { _ in },
        deleteEntry: { _ in },
        existingArchivedAudioURLs: { entry in
            entry.archivedAudioURLs.filter { FileManager.default.fileExists(atPath: $0.path) }
        },
        revealArchivedAudio: { _ in }
    )
}

struct HistoryView: View {
    @ObservedObject var historyStore: VoiceHistoryStore
    let actions: SessionHistoryActions
    private let recordingState: MeetingRecordingControlsState
    private var processing: MeetingProcessingControl?
    private let recordMeeting: () -> Void
    @State private var selectedID: VoiceHistoryEntry.ID?
    @State private var entryPendingDeletion: VoiceHistoryEntry?
    @State private var correction: CorrectionDraft?
    @State private var searchText = ""
    @State private var listModel = TranscriptWorkspaceListModel<VoiceHistoryEntry>(
        entries: [],
        entryIDs: [],
        dayGroups: []
    )

    @MainActor
    init(controller: AppController, historyStore: VoiceHistoryStore) {
        self.historyStore = historyStore
        self.actions = SessionHistoryActions(controller: controller)
        recordingState = MeetingRecordingControlsState(controller: controller)
        processing = MeetingProcessingControl(controller: controller)
        recordMeeting = { controller.startMeetingRecording() }
    }

    init(historyStore: VoiceHistoryStore, actions: SessionHistoryActions) {
        self.historyStore = historyStore
        self.actions = actions
        recordingState = MeetingRecordingControlsState()
        recordMeeting = {}
    }

    var body: some View {
        TranscriptWorkspaceView(
            selectedID: $selectedID,
            searchText: $searchText,
            listModel: listModel,
            hasSourceEntries: !historyStore.entries.isEmpty,
            libraryTitle: "Dictations",
            isRecording: recordingState.isCaptureActive,
            missingModelName: recordingState.missingModelName,
            emptyTitle: "No voice dictations yet",
            emptyDescription: "Finished dictations will appear here.",
            noMatchesTitle: "No matching dictations",
            noMatchesDescription: "Try another search."
        ) {
            if let processing {
                processing
            } else if !recordingState.isCaptureActive {
                RecordMeetingButton(enabled: recordingState.canStartRecording, action: recordMeeting)
            }
        } rowContent: { entry in
            HistoryRowView(
                entry: entry,
                selectAction: { selectedID = entry.id },
                copyAction: {
                    copyHistoryEntry(entry)
                },
                insertAction: { insertHistoryEntry(entry) },
                deleteAction: {
                    entryPendingDeletion = entry
                }
            )
        } centerContent: { entry in
            SessionTranscriptWorkspace(
                entry: entry,
                textUIState: textUIState(for: entry),
                copyAction: {
                    copyHistoryEntry($0)
                },
                addToDictionary: { correction = CorrectionDraft(variant: $0) }
            )
        } sidebarContent: { entry in
            SessionMetadataSection(
                entry: entry,
                metrics: textUIState(for: entry).metrics,
                actions: actions,
                insertAction: {
                    insertHistoryEntry($0)
                },
                deleteAction: {
                    entryPendingDeletion = $0
                }
            )
        }
        .onAppear {
            refreshListModel()
            selectedID = selectedID ?? actions.requestedDictation?.dictationID ?? listModel.entries.first?.id
        }
        .onChange(of: actions.requestedDictation) { _, request in
            guard let id = request?.dictationID else { return }
            searchText = ""
            selectedID = id
        }
        .onChange(of: historyStore.entries) { _, _ in
            refreshListModel()
        }
        .onChange(of: searchText) { _, _ in
            refreshListModel()
        }
        .sheet(item: $correction) { draft in
            if let save = actions.saveRule {
                CorrectionSheet(variant: draft.variant, save: save)
            }
        }
        .alert("Delete dictation?", isPresented: deleteConfirmationBinding) {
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
            Text("This removes only the selected saved transcription.")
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

    private func copyHistoryEntry(_ entry: VoiceHistoryEntry) {
        guard !entry.finalText.trimmed.isEmpty else { return }
        actions.copyText(entry.finalText)
    }

    private func insertHistoryEntry(_ entry: VoiceHistoryEntry) {
        guard !entry.finalText.trimmed.isEmpty else { return }
        actions.insertText(entry.finalText)
    }

    private func textUIState(for entry: VoiceHistoryEntry?) -> TranscriptTextUIState {
        guard let entry else { return .empty }
        return historyStore.transcriptTextUIStates[entry.id] ?? .empty
    }

    private func refreshListModel() {
        let entries = VoiceHistoryFilter(query: searchText)
            .filteredEntries(from: historyStore.entries)
        listModel = TranscriptWorkspaceListModel(entries: entries, entryDate: \.createdAt)
    }
}

struct HistoryRowView: View {
    let entry: VoiceHistoryEntry
    let selectAction: () -> Void
    let copyAction: () -> Void
    let insertAction: () -> Void
    let deleteAction: () -> Void
    @State private var hovering = false
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(entry.createdAt.formatted(date: .omitted, time: .shortened))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                if entry.status == .insertAttempted { statusIndicator }
                Spacer(minLength: 4)

                if hovering || focused {
                    if hasCopyableText {
                        CopyButton(title: "Copy (⌘C)", action: copyAction)
                        Button(action: insertAction) { Image(systemName: "arrow.uturn.left") }.help("Insert Again (⌘↩)")
                    }
                    Button(role: .destructive, action: deleteAction) { Image(systemName: "trash") }.help("Delete (⌫)")
                } else if let duration = entry.duration {
                    Text(MeetingDurationFormatter.recordingText(duration))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
            .frame(height: 18)
            .buttonStyle(.borderless)
            .controlSize(.small)
            .help(entry.createdAt.formatted(date: .complete, time: .standard))
            .accessibilityHint(entry.createdAt.formatted(date: .complete, time: .standard))

            if entry.status != .insertAttempted { statusIndicator }
            Text(entry.previewText)
                .font(.system(size: 14))
                .lineSpacing(2)
                .lineLimit(2)
                .foregroundStyle(.primary)
        }
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
        .focusable()
        .focused($focused)
        .focusEffectDisabled()
        .overlay {
            if focused {
                RoundedRectangle(cornerRadius: 9)
                    .strokeBorder(Color(nsColor: .keyboardFocusIndicatorColor), lineWidth: 2)
                    .padding(-8)
                    .allowsHitTesting(false)
            }
        }
        .onChange(of: focused) { _, active in if active { selectAction() } }
        .onKeyPress(.return, phases: .down) { key in
            guard key.modifiers.contains(.command), hasCopyableText else { return .ignored }
            insertAction()
            return .handled
        }
        .onDeleteCommand(perform: deleteAction)
        .contextMenu {
            if hasCopyableText {
                Button {
                    copyAction()
                } label: {
                    Label("Copy Text", systemImage: "doc.on.doc")
                }
                Button(action: insertAction) {
                    Label("Insert Again", systemImage: "arrow.uturn.left")
                }
            }

            Button(role: .destructive) {
                deleteAction()
            } label: {
                Label("Delete Session", systemImage: "trash")
            }
        }
        .accessibilityAction(named: Text("Copy Text")) {
            guard hasCopyableText else { return }
            copyAction()
        }
        .accessibilityAction(named: Text("Insert Again")) {
            if hasCopyableText { insertAction() }
        }
        .accessibilityAction(named: Text("Delete Session")) {
            deleteAction()
        }
    }

    private var hasCopyableText: Bool {
        !entry.finalText.trimmed.isEmpty
    }

    private var iconName: String {
        switch entry.status {
        case .insertAttempted:
            return "checkmark.circle"
        case .empty:
            return "circle.dashed"
        case .failed:
            return "exclamationmark.triangle"
        }
    }

    private var statusColor: Color {
        switch entry.status {
        case .insertAttempted:
            return .green
        case .empty:
            return .secondary
        case .failed:
            return .yellow
        }
    }

    @ViewBuilder
    private var statusIndicator: some View {
        switch entry.status {
        case .insertAttempted:
            Image(systemName: iconName)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(statusColor)
                .help(entry.status.title)
        case .empty, .failed:
            Label(statusReason, systemImage: iconName)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(statusColor)
                .lineLimit(1)
        }
    }

    private var statusReason: String {
        guard entry.status == .failed else {
            return entry.status.title
        }

        let errorMessage = entry.errorMessage?.trimmed ?? ""
        return errorMessage.isEmpty ? entry.status.title : errorMessage
    }
}

struct SessionTranscriptWorkspace: View {
    let entry: VoiceHistoryEntry?
    let textUIState: TranscriptTextUIState
    let copyAction: (VoiceHistoryEntry) -> Void
    var addToDictionary: ((String) -> Void)?

    var body: some View {
        Group {
            if let entry {
                TranscriptTextEditor(
                    heading: TranscriptHeading(date: entry.createdAt, duration: entry.duration),
                    text: VoiceHistoryStore.displayText(for: entry),
                    textSnapshot: textUIState.snapshot,
                    selectionResetID: entry.id,
                    copyAction: {
                        copyAction(entry)
                    },
                    isSecondaryText: entry.finalText.trimmed.isEmpty,
                    isCopyDisabled: entry.finalText.trimmed.isEmpty,
                    reviewHints: entry.reviewHints ?? [],
                    addToDictionary: entry.finalText.trimmed.isEmpty ? nil : addToDictionary
                )
            } else {
                ContentUnavailableView(
                    "Select a session",
                    systemImage: "text.bubble",
                    description: Text("Saved dictation text will appear here.")
                )
            }
        }
    }
}

struct SessionMetadataSection: View {
    let entry: VoiceHistoryEntry?
    let metrics: TranscriptEditorMetrics
    let actions: SessionHistoryActions
    let insertAction: (VoiceHistoryEntry) -> Void
    let deleteAction: (VoiceHistoryEntry) -> Void

    var body: some View {
        if let entry {
            let delete = { deleteAction(entry) }
            TranscriptInspector(
                heading: TranscriptHeading(date: entry.createdAt, duration: entry.duration),
                deleteTitle: "Delete dictation",
                delete: delete
            ) {
                TranscriptMetadataGrid(rows: overviewRows(for: entry))
                if let error = entry.errorMessage, !error.trimmed.isEmpty {
                    TranscriptSidebarSection("Error") {
                        Text(error).font(.callout).textSelection(.enabled)
                    }
                }
                insertAgainButton(for: entry)
                if !actions.existingArchivedAudioURLs(entry).isEmpty {
                    revealArchivedAudioButton(for: entry)
                }
            } processing: {
                TranscriptMetadataGrid(rows: processingRows(for: entry))
                if let timings = entry.timings, !timingRows(timings).isEmpty {
                    DisclosureGroup("Timings") {
                        TranscriptMetadataGrid(rows: timingRows(timings))
                    }
                }
                if !entry.diagnosticNotes.isEmpty {
                    TranscriptSidebarSection("Diagnostics") {
                        Text(entry.diagnosticNotes.joined(separator: "\n"))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }
            }
        }
    }

    private func overviewRows(for entry: VoiceHistoryEntry) -> [(label: String, value: String)] {
        var rows = [
            ("Status", entry.status.title),
            ("Recorded", entry.createdAt.formatted(date: .abbreviated, time: .standard))
        ]
        if let duration = entry.duration { rows.append(("Duration", String(format: "%.1f s", duration))) }
        if !entry.finalText.isEmpty { rows.append(("Text", metrics.statusText)) }
        return rows
    }

    private func insertAgainButton(for entry: VoiceHistoryEntry) -> some View {
        Button {
            insertAction(entry)
        } label: {
            Label("Insert Again", systemImage: "arrow.clockwise")
        }
        .disabled(entry.finalText.trimmed.isEmpty)
        .help("Insert Again")
        .accessibilityLabel("Insert Again")
    }

    private func revealArchivedAudioButton(for entry: VoiceHistoryEntry) -> some View {
        Button {
            actions.revealArchivedAudio(entry)
        } label: {
            Label("Reveal in Finder", systemImage: "folder")
        }
        .help("Reveal in Finder")
        .accessibilityLabel("Reveal in Finder")
    }

    private func processingRows(for entry: VoiceHistoryEntry) -> [(label: String, value: String)] {
        var rows = [("Decoded by", entry.modelMetadata?.displayName ?? "Unknown")]
        if let appVersionText = entry.modelMetadata?.visibleAppVersion {
            rows.append(("App version", appVersionText))
        }
        return rows
    }

    private func timingRows(_ timings: VoicePipelineTimings) -> [(label: String, value: String)] {
        [
            ("Release to insertion attempt", timings.releaseToInsertion),
            ("Recording", timings.recording),
            ("Recording finalization", timings.recordingFinalization),
            ("Model readiness", timings.modelReadiness),
            ("Preprocessing", timings.preprocessing),
            ("Transcription", timings.transcription),
            ("Normalization", timings.normalization),
            ("Insertion", timings.insertion)
        ]
        .compactMap { row in
            guard let duration = row.1 else { return nil }
            return (row.0, format(duration))
        }
    }

    private func format(_ duration: TimeInterval) -> String {
        if duration < 1 {
            return "\(Int((duration * 1_000).rounded())) ms"
        }

        return String(format: "%.2f s", duration)
    }
}

private struct CorrectionDraft: Identifiable {
    let id = UUID()
    let variant: String
}

private struct CorrectionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State var variant: String
    let save: (String, String) throws -> Void
    @State private var canonical = ""
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add to Dictionary").font(.title2.bold())
            TextField("Recognized as", text: $variant)
            TextField("Replace with", text: $canonical)
            if let failure { Text(failure).foregroundStyle(.red) }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try save(variant, canonical)
                        dismiss()
                    } catch { failure = error.localizedDescription }
                }
                .keyboardShortcut(.defaultAction)
                .disabled(variant.trimmed.isEmpty || canonical.trimmed.isEmpty)
            }
        }
        .padding(22)
        .frame(width: 380)
    }
}
