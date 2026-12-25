import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct VoicePenMainWindow: View {
    @ObservedObject var controller: AppController
    @Environment(\.colorScheme) private var colorScheme
    @State private var selectedSection: VoicePenSettingsSection? = .general
    @State private var lastRequest: UUID?
    @State private var gaze = ListikGaze()

    private var mascot: String {
        if controller.isDictationTranscribing { return "ListikProcessing" }
        switch controller.appState {
        case .error: return "ListikError"
        case .downloadingModel, .preparingModel: return "ListikLoading"
        case .meetingProcessing: return "ListikProcessing"
        default: return "Listik"
        }
    }

    private var sidebarSectionGroups: MainWindowSidebarSectionGroups {
        MainWindowSidebarSectionGroups.make(
            modesFeatureEnabled: VoicePenConfig.modesFeatureEnabled
        )
    }

    private var theme: VoicePenTheme {
        VoicePenTheme.resolve(colorScheme)
    }

    private var showsTranscript: Bool {
        selectedSection == .history || (selectedSection == .meetings && controller.meetingHistoryStore != nil)
    }

    var body: some View {
        ZStack(alignment: .leading) {
            theme.background
                .ignoresSafeArea()

            HStack(spacing: 0) {
                VoicePenGlassSidebar(
                    selectedSection: $selectedSection,
                    sectionGroups: sidebarSectionGroups,
                    mascot: mascot,
                    gaze: gaze,
                    controller: controller
                )
                .frame(width: MainWindowGlassSidebarMetrics.columnWidth)

                VStack(spacing: 0) {
                    if !showsTranscript {
                        sectionHeader
                        Divider()
                    }
                    if let selectedSection {
                        detailView(for: selectedSection)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        ContentUnavailableView(
                            "Select a section",
                            systemImage: "sidebar.left",
                            description: Text("VoicePen settings will appear here.")
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .topTrailing) {
                    MeetingCaptureIndicator(presenter: controller.meetingStore.indicator)
                        .padding(.trailing, showsTranscript ? 16 : 22)
                        .padding(.top, showsTranscript ? 12 : 6)
                }
                .ignoresSafeArea(.container, edges: showsTranscript ? .top : [])
            }
        }
        .environment(\.voicePenTheme, theme)
        .tint(theme.blue)
        .voicePenCommandPalette(controller: controller, selectedSection: $selectedSection)
        .background {
            SidebarNavigationShortcutMonitor(selectSection: { section in
                selectedSection = section
            })
            .frame(width: 0, height: 0)

            MeetingRecordingShortcutMonitor(toggleRecording: toggleMeetingRecording)
                .frame(width: 0, height: 0)
        }
        .onContinuousHover(perform: gaze.track)
        .onAppear {
            selectedSection = sidebarSectionGroups.restoring(selectedSection)
            applyNavigationRequest(controller.mainWindowNavigationRequest)
        }
        .onChange(of: controller.mainWindowNavigationRequest) { _, request in
            applyNavigationRequest(request)
        }
        .frame(minWidth: 920, minHeight: 560)
    }

    private var sectionHeader: some View {
        HStack(spacing: 12) {
            Text(selectedSection?.title ?? "VoicePen")
                .font(.system(size: 21, weight: .semibold))
                .tracking(-0.5)
            Spacer()
            if controller.appState.isMeetingCaptureActive {
                if !controller.isModelInstalled {
                    Text("Download \(controller.selectedModel.displayName) after recording to transcribe.")
                        .foregroundStyle(.orange)
                        .font(.caption)
                }
                Color.clear.frame(width: 144)
            } else if let processing = MeetingProcessingControl(controller: controller) {
                processing
            } else if selectedSection != .meetings {
                RecordMeetingButton(enabled: controller.canStartMeetingRecording) { controller.startMeetingRecording() }
            }
        }
        .frame(height: 40)
        .padding(.horizontal, 22)
        .padding(.vertical, 6)
    }

    private func applyNavigationRequest(_ request: MainWindowNavigationRequest?) {
        guard let request, lastRequest != request.id else { return }
        lastRequest = request.id
        switch request.destination {
        case .meetings: selectedSection = .meetings
        case .history: selectedSection = .history
        case .models: selectedSection = .model
        case .settings: selectedSection = .config
        }
    }

    @ViewBuilder
    private func detailView(for section: VoicePenSettingsSection) -> some View {
        switch section {
        case .general:
            GeneralSettingsView(
                controller: controller,
                historyStore: controller.historyStore,
                openSection: { section in
                    selectedSection = section
                }
            )
        case .model:
            ModelSettingsView(controller: controller, settingsStore: controller.settingsStore)
        case .modes:
            ModesSettingsView(controller: controller, settingsStore: controller.settingsStore)
        case .config:
            ConfigSettingsView(controller: controller, settingsStore: controller.settingsStore)
        case .dictionary:
            DictionaryEditorView(controller: controller, dictionaryStore: controller.dictionaryStore)
        case .meetings:
            if let meetingHistoryStore = controller.meetingHistoryStore {
                MeetingsView(controller: controller, meetingHistoryStore: meetingHistoryStore)
            } else {
                ContentUnavailableView(
                    "Meetings unavailable",
                    systemImage: "person.2.wave.2",
                    description: Text("Meeting recording is not configured in this build.")
                )
            }
        case .history:
            HistoryView(controller: controller, historyStore: controller.historyStore)
        }
    }

    @discardableResult
    private func toggleMeetingRecording() -> Bool {
        if controller.appState.isMeetingCaptureActive {
            controller.stopMeetingRecording()
            return true
        }

        guard controller.canStartMeetingRecording else {
            return false
        }

        controller.startMeetingRecording()
        return true
    }
}

private struct SidebarNavigationShortcutMonitor: NSViewRepresentable {
    let selectSection: (VoicePenSettingsSection) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.selectSection = selectSection
        context.coordinator.attach(to: view)
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(selectSection: selectSection)
    }

    final class Coordinator {
        var selectSection: (VoicePenSettingsSection) -> Void
        private weak var view: NSView?
        private var monitor: Any?

        init(selectSection: @escaping (VoicePenSettingsSection) -> Void) {
            self.selectSection = selectSection
        }

        func attach(to view: NSView) {
            self.view = view
            guard monitor == nil else {
                return
            }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func detach() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            view = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard
                Self.isCommandOnlyShortcut(event),
                let section = MainWindowSidebarNavigation.sectionForKeyboardShortcut(keyCode: event.keyCode),
                let window = view?.window,
                window.isKeyWindow
            else {
                return event
            }

            if let eventWindow = event.window, eventWindow !== window {
                return event
            }

            selectSection(section)
            return nil
        }

        private static func isCommandOnlyShortcut(_ event: NSEvent) -> Bool {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let disallowedFlags: NSEvent.ModifierFlags = [.control, .option, .shift]
            return flags.contains(.command) && flags.isDisjoint(with: disallowedFlags)
        }
    }
}

@Observable @MainActor
private final class ListikGaze {
    var direction = CGPoint.zero

    func track(_ phase: HoverPhase) {
        var next = CGPoint.zero
        if case let .active(point) = phase {
            let dx = point.x - MainWindowGlassSidebarMetrics.columnWidth / 2
            let mascotTop = MainWindowGlassSidebarMetrics.islandInset + MainWindowGlassSidebarMetrics.mascotTopPadding
            let dy = point.y - mascotTop - MainWindowGlassSidebarMetrics.mascotSize / 2
            let distance = max(24, hypot(dx, dy))
            next = CGPoint(x: (dx / distance).rounded(), y: (dy / distance).rounded())
        }
        if next != direction { direction = next }
    }
}

private struct SidebarListik: View {
    let pose: String
    let gaze: ListikGaze
    let controller: AppController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appearsActive) private var active
    @State private var blink = false
    @State private var nod = false

    var body: some View {
        Group {
            if controller.isDictationRecording && !reduceMotion {
                TimelineView(.periodic(from: .now, by: 0.1)) { _ in
                    artwork.offset(y: -min(2, (controller.recordingLevel() * 4).rounded()))
                }
            } else {
                artwork
            }
        }
        .offset(y: nod && !reduceMotion ? 2 : 0)
        .onChange(of: controller.insertionFeedbackID) { _, _ in
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 0.12).repeatCount(2, autoreverses: true)) {
                nod = true
            } completion: {
                nod = false
            }
        }
        .task(id: active && !reduceMotion && pose == "Listik") {
            blink = false
            guard active && !reduceMotion && pose == "Listik" else { return }
            do {
                while !Task.isCancelled {
                    try await Task.sleep(for: .seconds(5))
                    blink = true
                    try await Task.sleep(for: .milliseconds(130))
                    blink = false
                }
            } catch { blink = false }
        }
    }

    private var artwork: some View {
        Image(pose).resizable().interpolation(.none)
            .frame(width: MainWindowGlassSidebarMetrics.mascotSize, height: MainWindowGlassSidebarMetrics.mascotSize)
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay {
                if pose == "Listik" && !reduceMotion && (blink || gaze.direction != .zero) {
                    let direction = gaze.direction
                    Canvas { context, _ in
                        for x: CGFloat in [10, 19] {
                            let paper = Color(red: 0.99, green: 0.97, blue: 0.9)
                            let ink = Color(red: 0.11, green: 0.1, blue: 0.13)
                            context.fill(Path(CGRect(x: x, y: 12, width: 5, height: 6)), with: .color(paper))
                            let eye = CGRect(x: x + direction.x, y: blink ? 15 : 12 + direction.y, width: 4, height: blink ? 1 : 5)
                            context.fill(Path(eye), with: .color(ink))
                            if !blink {
                                context.fill(Path(CGRect(x: eye.minX + 1, y: eye.minY + 1, width: 1, height: 1.5)), with: .color(paper))
                            }
                        }
                    }
                }
            }
    }
}

private struct VoicePenGlassSidebar: View {
    @Environment(\.voicePenTheme) private var theme
    @Binding var selectedSection: VoicePenSettingsSection?
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @State private var hoveredSection: VoicePenSettingsSection?

    let sectionGroups: MainWindowSidebarSectionGroups
    let mascot: String
    let gaze: ListikGaze
    @ObservedObject var controller: AppController

    private var islandShape: RoundedRectangle {
        RoundedRectangle(
            cornerRadius: MainWindowGlassSidebarMetrics.cornerRadius,
            style: .continuous
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            Button(action: ListikAboutView.show) {
                SidebarListik(pose: mascot, gaze: gaze, controller: controller)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("About VoicePen")
            .help("About VoicePen")
            .padding(.top, MainWindowGlassSidebarMetrics.mascotTopPadding)
            .padding(.bottom, MainWindowGlassSidebarMetrics.mascotBottomPadding)

            VStack(spacing: MainWindowGlassSidebarMetrics.iconSpacing) {
                sidebarButtons(sectionGroups.primary)
                sidebarButtons(sectionGroups.settings)
            }

            Spacer(minLength: MainWindowGlassSidebarMetrics.iconSpacing)
            sidebarButtons(sectionGroups.bottom)
                .padding(.bottom, MainWindowGlassSidebarMetrics.bottomPadding)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { glassBackground.allowsHitTesting(false) }
        .clipShape(islandShape)
        .overlay {
            islandShape.strokeBorder(theme.border, lineWidth: 1)
        }
        .padding(MainWindowGlassSidebarMetrics.islandInset)
        .ignoresSafeArea(edges: .top)
    }

    @ViewBuilder
    private var glassBackground: some View {
        if reduceTransparency {
            theme.background
        } else if #available(macOS 26, *) {
            Color.clear.glassEffect(.regular, in: islandShape)
        } else {
            MainWindowGlassSidebarBackground(
                material: MainWindowGlassSidebarMetrics.material,
                cornerRadius: MainWindowGlassSidebarMetrics.cornerRadius
            )
            .overlay { theme.heroBackground.opacity(theme.isDark ? 0.42 : 0.28) }
        }
    }

    @ViewBuilder
    private func sidebarButtons(_ sections: [VoicePenSettingsSection]) -> some View {
        ForEach(sections) { section in
            VoicePenIconSidebarButton(
                section: section,
                meetingStatus: MainWindowSidebarNavigation.meetingStatusImage(
                    for: section,
                    showsMeetingRecordingPanel: controller.appState.showsMeetingRecordingPanel,
                    meetingRecordingSystemImage: controller.menuBarSystemImage
                ),
                isSelected: selectedSection == section,
                isHovered: hoveredSection == section,
                theme: theme
            ) {
                selectedSection = section
            }
            .onHover { isHovered in
                hoveredSection = isHovered ? section : nil
            }
            .padding(.top, section == .general ? MainWindowGlassSidebarMetrics.activityTopPadding : 0)
        }
    }
}

private struct VoicePenIconSidebarButton: View {
    let section: VoicePenSettingsSection
    let meetingStatus: String?
    let isSelected: Bool
    let isHovered: Bool
    let theme: VoicePenTheme
    let action: () -> Void

    private var icon: Image {
        if let meetingStatus { return Image(systemName: meetingStatus) }
        return switch section {
        case .meetings: Image(.sidebarMeetings)
        case .history: Image(.sidebarDictations)
        case .general: Image(.sidebarActivity)
        case .dictionary: Image(.sidebarDictionary)
        case .model: Image(.sidebarModels)
        case .config: Image(.sidebarSettings)
        case .modes: Image(systemName: "terminal")
        }
    }

    var body: some View {
        Button(action: action) {
            icon
                .renderingMode(.template)
                .font(.system(size: 16, weight: .regular))
                .foregroundStyle(theme.textPrimary)
                .frame(width: MainWindowGlassSidebarMetrics.buttonSize, height: MainWindowGlassSidebarMetrics.buttonSize)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(section.navigationHelp)
        .accessibilityLabel(section.navigationHelp)
        .accessibilityValue(isSelected ? "Selected" : "")
        .background {
            Circle().fill(theme.textPrimary.opacity(isSelected ? 0.1 : isHovered ? 0.05 : 0))
        }
    }
}

private struct DictionaryEditorView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var dictionaryStore: DictionaryStore
    @Environment(\.voicePenTheme) private var theme
    @State private var selectedID: String?
    @State private var isCreatingNewEntry = false
    @State private var draft = TermEntryDraft()
    @State private var message: String?
    @State private var showingDeleteConfirmation = false
    @State private var searchText = ""
    @State private var reviewPreset = DictionaryReviewPromptPreset.dictionaryImprovement
    @State private var historyReviewLimit = HistoryReviewLimit.defaultValue
    @State private var pendingImportPreview: PendingDictionaryImportPreview?
    @State private var filteredEntries: [TermEntry] = []

    private var selectedEntry: TermEntry? {
        guard !isCreatingNewEntry else { return nil }
        guard let selectedID else { return filteredEntries.first }
        return filteredEntries.first { $0.id == selectedID } ?? filteredEntries.first
    }

    var body: some View {
        VStack(spacing: 0) {
            DictionaryReviewPanel(
                reviewPreset: $reviewPreset,
                historyReviewLimit: $historyReviewLimit,
                message: message,
                copyReviewPrompt: copyReviewPrompt,
                importFromClipboard: importDictionaryCSVFromClipboard,
                importFromFile: importDictionaryCSV
            )

            Divider()

            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    HStack {
                        Text("Terms")
                            .font(.headline)

                        Spacer()

                        Button {
                            createNewEntry()
                        } label: {
                            Label("Add", systemImage: "plus")
                        }

                        Button {
                            importDictionaryCSV()
                        } label: {
                            Label("Import CSV", systemImage: "square.and.arrow.down")
                        }
                    }
                    .padding([.horizontal, .top], 16)
                    .padding(.bottom, 10)

                    if !dictionaryStore.entries.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            TextField("Search terms", text: $searchText)
                                .textFieldStyle(.roundedBorder)

                            Text(dictionaryCountText)
                                .font(.system(size: 11))
                                .foregroundStyle(.secondary)
                        }
                        .padding(.horizontal, 16)
                        .padding(.bottom, 10)
                    }

                    if dictionaryStore.entries.isEmpty {
                        ContentUnavailableView {
                            Image("ListikDictionary").resizable().frame(width: 72, height: 72)
                            Text("No dictionary terms")
                        } description: {
                            Text("Add terms or import a CSV file.")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if filteredEntries.isEmpty {
                        ContentUnavailableView {
                            Image("ListikSearch").resizable().frame(width: 72, height: 72)
                            Text("No matching terms")
                        } description: {
                            Text("Try another search.")
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(selection: $selectedID) {
                            ForEach(filteredEntries) { entry in
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(entry.canonical)
                                        .font(.system(size: 13, weight: .semibold))
                                        .lineLimit(1)

                                    Text("\(entry.variants.count) variants")
                                        .font(.system(size: 11))
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                    DictionaryRuleUsageView(store: dictionaryStore, id: entry.id)
                                }
                                .tag(entry.id)
                            }
                        }
                        .listStyle(.sidebar)
                        .scrollContentBackground(.hidden)
                        .background(theme.background)
                        .scrollIndicators(.automatic)
                    }
                }
                .frame(minWidth: 240, idealWidth: 280, maxWidth: 320)

                Divider()

                Form {
                    Section {
                        TextField("Canonical", text: $draft.canonical)
                    } header: {
                        Text("Term")
                    }

                    Section {
                        DictionaryListEditor(title: "Variants", text: $draft.variantsText)
                    } footer: {
                        Text("Use one value per line. These are all forms VoicePen should replace with the canonical term.")
                    }

                    DictionaryPhraseTestView(store: dictionaryStore)

                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            Label("Large dictionaries can slow down every transcription.", systemImage: "exclamationmark.triangle")
                                .font(.subheadline.weight(.semibold))

                            Text("As a rule of thumb: up to 100 terms is small, 100-500 is usually fine, 500+ can become noticeable, and 1,000+ should be split or trimmed.")
                                .font(.callout)
                                .foregroundStyle(.secondary)

                            Text("Current dictionary: \(dictionaryStore.entries.count) terms.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Performance")
                    }

                    Section {
                        HStack {
                            Button {
                                saveDraft()
                            } label: {
                                Label("Save Term", systemImage: "square.and.arrow.down")
                            }
                            .disabled(!draft.isValid)

                            Button(role: .destructive) {
                                showingDeleteConfirmation = true
                            } label: {
                                Label("Delete", systemImage: "trash")
                            }
                            .disabled(draft.id.isEmpty || !dictionaryStore.entries.contains { $0.id == draft.id })

                            Spacer()

                            Button {
                                controller.openDictionaryFile()
                            } label: {
                                Label("Reveal Database", systemImage: "folder")
                            }
                        }

                        if let message {
                            Text(message)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .formStyle(.grouped)
                .padding(18)
                .voicePenThemedScreen(theme)
                .frame(minWidth: 340, idealWidth: 420)
            }
        }
        .background(theme.background)
        .onAppear {
            refreshFilteredEntries()
            if selectedID == nil {
                selectedID = filteredEntries.first?.id
            }
            loadSelectedEntry()
        }
        .onChange(of: selectedID) { _, _ in
            if selectedID != nil {
                isCreatingNewEntry = false
            }
            loadSelectedEntry()
        }
        .onChange(of: dictionaryStore.entries) { _, entries in
            refreshFilteredEntries()
            guard !isCreatingNewEntry else { return }
            guard !entries.contains(where: { $0.id == selectedID }) else {
                ensureSelectedEntryIsVisible()
                return
            }
            selectedID = filteredEntries.first?.id
            loadSelectedEntry()
        }
        .onChange(of: searchText) { _, _ in
            refreshFilteredEntries()
            ensureSelectedEntryIsVisible()
        }
        .alert("Delete dictionary term?", isPresented: $showingDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                deleteDraft()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes \(draft.canonical.isEmpty ? "this term" : draft.canonical) from the local dictionary.")
        }
        .sheet(item: $pendingImportPreview) { pending in
            DictionaryImportPreviewSheet(
                preview: pending.preview,
                confirmAction: {
                    confirmImportPreview(pending.preview)
                },
                cancelAction: {
                    cancelImportPreview()
                }
            )
        }
        .onExitCommand {
            cancelImportState()
        }
    }

    private func loadSelectedEntry() {
        guard let selectedEntry else {
            draft = TermEntryDraft()
            return
        }
        draft = TermEntryDraft(entry: selectedEntry)
    }

    private var dictionaryCountText: String {
        if searchText.trimmed.isEmpty {
            return "\(dictionaryStore.entries.count) terms"
        }

        return "\(filteredEntries.count) of \(dictionaryStore.entries.count) terms"
    }

    private func ensureSelectedEntryIsVisible() {
        guard !isCreatingNewEntry else { return }
        guard !filteredEntries.contains(where: { $0.id == selectedID }) else { return }
        selectedID = filteredEntries.first?.id
        loadSelectedEntry()
    }

    private func refreshFilteredEntries() {
        filteredEntries = DictionaryEntryFilter(query: searchText)
            .filteredEntries(from: dictionaryStore.entries)
    }

    private func createNewEntry() {
        isCreatingNewEntry = true
        selectedID = nil
        draft = TermEntryDraft(
            id: UUID().uuidString,
            canonical: "",
            variantsText: ""
        )
        message = nil
    }

    private func saveDraft() {
        do {
            let entry = draft.makeEntry()
            try dictionaryStore.upsertEntry(entry)
            isCreatingNewEntry = false
            selectedID = entry.id
            message = "Saved"
        } catch {
            message = error.localizedDescription
        }
    }

    private func deleteDraft() {
        do {
            try dictionaryStore.deleteEntry(id: draft.id)
            isCreatingNewEntry = false
            selectedID = dictionaryStore.entries.first?.id
            message = "Deleted"
        } catch {
            message = error.localizedDescription
        }
    }

    private func importDictionaryCSV() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.allowedContentTypes = [.commaSeparatedText, .plainText, .text]

        guard panel.runModal() == .OK, let url = panel.url else { return }

        do {
            pendingImportPreview = PendingDictionaryImportPreview(
                preview: try controller.prepareDictionaryImportPreview(
                    fileURL: url,
                    historyLimit: historyReviewLimit
                )
            )
        } catch {
            message = error.localizedDescription
        }
    }

    private func importDictionaryCSVFromClipboard() {
        pendingImportPreview = nil
        do {
            pendingImportPreview = PendingDictionaryImportPreview(
                preview: try controller.prepareDictionaryImportPreviewFromClipboard(
                    historyLimit: historyReviewLimit
                )
            )
        } catch {
            pendingImportPreview = nil
            message = error.localizedDescription
        }
    }

    private func copyReviewPrompt() {
        controller.copyDictionaryReviewPrompt(
            preset: reviewPreset,
            historyLimit: historyReviewLimit
        )
        message = "Review prompt copied"
    }

    private func confirmImportPreview(_ preview: DictionaryImportPreview) {
        do {
            try controller.confirmDictionaryImportPreview(preview)
            selectedID = preview.postImportEntries.first?.id ?? dictionaryStore.entries.first?.id
            pendingImportPreview = nil
            message = "Imported \(preview.importedEntryCount) terms"
        } catch {
            message = error.localizedDescription
        }
    }

    private func cancelImportPreview() {
        pendingImportPreview = nil
        message = "Import canceled"
    }

    private func cancelImportState() {
        if pendingImportPreview != nil {
            cancelImportPreview()
        } else {
            message = nil
        }
    }
}

private struct DictionaryReviewPanel: View {
    @Environment(\.voicePenTheme) private var theme
    @Binding var reviewPreset: DictionaryReviewPromptPreset
    @Binding var historyReviewLimit: HistoryReviewLimit
    let message: String?
    let copyReviewPrompt: () -> Void
    let importFromClipboard: () -> Void
    let importFromFile: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 16) {
                VStack(alignment: .leading, spacing: 5) {
                    Label("Review with GPT", systemImage: "sparkles")
                        .font(.headline)

                    Text("Use recent history and the current dictionary to ask for better CSV entries.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(minWidth: 220, idealWidth: 260, maxWidth: 320, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text("Preset")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Picker("Prompt preset", selection: $reviewPreset) {
                        ForEach(DictionaryReviewPromptPreset.allCases) { preset in
                            Text(preset.title)
                                .tag(preset)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.menu)
                }
                .frame(minWidth: 170, idealWidth: 190, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    Text("History entries")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    Picker("History entries", selection: $historyReviewLimit) {
                        ForEach(HistoryReviewLimit.allCases) { limit in
                            Text("\(limit.rawValue)")
                                .tag(limit)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
                .frame(width: 170, alignment: .leading)

                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                CopyButton(
                    title: "Copy Review Prompt",
                    presentation: .prominentLabel
                ) {
                    copyReviewPrompt()
                }

                Button {
                    importFromClipboard()
                } label: {
                    Label("Clipboard", systemImage: "clipboard")
                }

                Button {
                    importFromFile()
                } label: {
                    Label("File", systemImage: "square.and.arrow.down")
                }

                Spacer(minLength: 0)
            }

            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("The prompt is copied locally and may include recent transcription history. VoicePen does not send it anywhere.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)

                Text("CSV format: canonical, variants. Separate variants with semicolons, or put each variant in its own column.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
            }

            Text(message ?? " ")
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(height: 18, alignment: .leading)
                .opacity(message == nil ? 0 : 1)
        }
        .padding(18)
        .background(theme.surfaceElevated)
    }
}

private struct PendingDictionaryImportPreview: Identifiable {
    let id = UUID()
    let preview: DictionaryImportPreview
}

private struct DictionaryImportPreviewSheet: View {
    let preview: DictionaryImportPreview
    let confirmAction: () -> Void
    let cancelAction: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Review Dictionary Import")
                        .font(.title3.weight(.semibold))

                    Text(summaryText)
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    cancelAction()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Close without importing")
            }

            ImportedTermsPreview(entries: preview.importedEntries)

            if preview.examples.isEmpty {
                ContentUnavailableView(
                    "No recent sessions would change",
                    systemImage: "checkmark.circle",
                    description: Text("These terms are valid. Importing will update the dictionary, but the reviewed history does not show any text changes.")
                )
                .frame(minHeight: 180)
            } else {
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(preview.examples, id: \.historyEntryID) { example in
                            DictionaryImportPreviewExampleView(example: example)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(minHeight: 260)
                .scrollIndicators(.automatic)
            }

            HStack {
                Button {
                    cancelAction()
                } label: {
                    Label("Back to Dictionary", systemImage: "chevron.left")
                }
                .keyboardShortcut(.cancelAction)

                Spacer()

                Button {
                    confirmAction()
                } label: {
                    Label(importButtonTitle, systemImage: "checkmark.circle")
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 420)
        .onExitCommand {
            cancelAction()
        }
    }

    private var summaryText: String {
        "\(preview.importedEntryCount) terms ready. \(preview.affectedEntryCount) reviewed sessions would change."
    }

    private var importButtonTitle: String {
        preview.importedEntryCount == 1 ? "Import 1 Term" : "Import \(preview.importedEntryCount) Terms"
    }
}

private struct ImportedTermsPreview: View {
    let entries: [TermEntry]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Terms to import")
                .font(.subheadline.weight(.semibold))

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                ForEach(entries.prefix(5)) { entry in
                    GridRow {
                        Text(entry.canonical)
                            .font(.system(size: 12, weight: .semibold))
                        Text(entry.variants.joined(separator: "; "))
                            .font(.system(size: 12))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }

            if entries.count > 5 {
                Text("+ \(entries.count - 5) more")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}

private struct DictionaryImportPreviewExampleView: View {
    @Environment(\.voicePenTheme) private var theme
    let example: DictionaryImportPreviewExample

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(example.createdAt, format: .dateTime.year().month().day().hour().minute().second())
                .font(.caption)
                .foregroundStyle(.secondary)

            diffText
                .font(.system(.body, design: .default))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)

            DisclosureGroup("Raw transcript") {
                Text(example.rawText)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 4)
            }
        }
        .padding(12)
        .background(theme.surface)
        .overlay {
            RoundedRectangle(cornerRadius: 6)
                .stroke(theme.border, lineWidth: 1)
        }
    }

    private var diffText: Text {
        example.diff.enumerated().reduce(Text("")) { partial, element in
            let suffix = element.offset == example.diff.count - 1 ? "" : " "
            let token = element.element
            let text = Text(token.text + suffix)

            switch token.change {
            case .unchanged:
                return partial + text.foregroundStyle(theme.textPrimary)
            case .removed:
                return partial + text.foregroundStyle(theme.red).strikethrough()
            case .inserted:
                return partial + text.foregroundStyle(theme.green)
            }
        }
    }
}

private struct DictionaryListEditor: View {
    @Environment(\.voicePenTheme) private var theme
    let title: String
    @Binding var text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.subheadline.weight(.semibold))

            TextEditor(text: $text)
                .font(.system(.body, design: .default))
                .frame(minHeight: 58, maxHeight: 86)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(theme.surface)
                .overlay {
                    RoundedRectangle(cornerRadius: 6)
                        .stroke(theme.border, lineWidth: 1)
                }
        }
    }
}

private struct TermEntryDraft: Equatable {
    var id = ""
    var canonical = ""
    var variantsText = ""

    init() {}

    init(
        id: String,
        canonical: String,
        variantsText: String
    ) {
        self.id = id
        self.canonical = canonical
        self.variantsText = variantsText
    }

    init(entry: TermEntry) {
        id = entry.id
        canonical = entry.canonical
        variantsText = entry.variants.joined(separator: "\n")
    }

    var isValid: Bool {
        !canonical.trimmed.isEmpty
    }

    func makeEntry() -> TermEntry {
        return TermEntry(
            id: id.trimmed.isEmpty ? UUID().uuidString : id.trimmed,
            canonical: canonical.trimmed,
            variants: split(variantsText)
        )
    }

    private func split(_ value: String) -> [String] {
        value
            .components(separatedBy: .newlines)
            .map(\.trimmed)
            .filter { !$0.isEmpty }
    }
}

struct MeetingProcessingControl: View {
    private let elapsed: TimeInterval
    private let progress: MeetingProcessingProgress?
    private let hasModel: Bool
    private let cancel: () -> Void

    init?(controller: AppController) {
        guard controller.appState == .meetingProcessing else { return nil }
        elapsed = controller.meetingElapsedTime
        progress = controller.meetingProcessingProgress
        hasModel = controller.isModelInstalled
        cancel = { controller.cancelMeetingProcessing() }
    }

    var body: some View {
        HStack(spacing: 10) {
            if let progress, showsDeterminateProgress(progress) {
                ProgressView(value: progress.fraction)
                    .progressViewStyle(.circular)
                    .controlSize(.small)
                Text(progressLabel(for: progress))
            } else {
                ProgressView().controlSize(.small)
                Text(hasModel ? "Processing transcript" : "Saving recording")
            }
            Text(MeetingDurationFormatter.recordingText(elapsed))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            Button(role: .cancel, action: cancel) {
                Label("Cancel Meeting Processing", systemImage: "xmark")
                    .labelStyle(.iconOnly)
            }
            .transcriptGlassButton()
            .help("Cancel Meeting Processing")
        }
        .font(.system(size: 13, weight: .medium))
    }

    private func showsDeterminateProgress(_ progress: MeetingProcessingProgress) -> Bool {
        progress.totalChunks > 1 || progress.stage != .transcribing
    }

    private func progressLabel(for progress: MeetingProcessingProgress) -> String {
        switch progress.stage {
        case .transcribing:
            return "Processing \(progress.percent)%"
        case .labelingSpeakers:
            return "Labeling speakers \(progress.percent)%"
        case .finishing:
            return "Finishing \(progress.percent)%"
        }
    }
}

private struct MeetingRecordingShortcutMonitor: NSViewRepresentable {
    let toggleRecording: () -> Bool

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.toggleRecording = toggleRecording
        context.coordinator.attach(to: view)
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(toggleRecording: toggleRecording)
    }

    final class Coordinator {
        private static let recordingKeyCode: UInt16 = 15

        var toggleRecording: () -> Bool
        private weak var view: NSView?
        private var monitor: Any?

        init(toggleRecording: @escaping () -> Bool) {
            self.toggleRecording = toggleRecording
        }

        func attach(to view: NSView) {
            self.view = view
            guard monitor == nil else {
                return
            }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func detach() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            view = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard
                event.keyCode == Self.recordingKeyCode,
                !event.isARepeat,
                Self.isCommandOnlyShortcut(event),
                let window = view?.window,
                window.isKeyWindow
            else {
                return event
            }

            if let eventWindow = event.window, eventWindow !== window {
                return event
            }

            return toggleRecording() ? nil : event
        }

        private static func isCommandOnlyShortcut(_ event: NSEvent) -> Bool {
            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let disallowedFlags: NSEvent.ModifierFlags = [.control, .option, .shift]
            return flags.contains(.command) && flags.isDisjoint(with: disallowedFlags)
        }
    }
}

extension View {
    func pointingHandCursor(isEnabled: Bool = true) -> some View {
        modifier(PointingHandCursorModifier(isEnabled: isEnabled))
    }
}

private struct PointingHandCursorModifier: ViewModifier {
    let isEnabled: Bool
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .onHover { hovering in
                let shouldHover = hovering && isEnabled
                guard shouldHover != isHovering else {
                    return
                }
                isHovering = shouldHover
                if shouldHover {
                    NSCursor.pointingHand.push()
                } else {
                    NSCursor.pop()
                }
            }
            .onDisappear {
                guard isHovering else {
                    return
                }
                NSCursor.pop()
                isHovering = false
            }
    }
}

struct ListikAboutView: View {
    private static let artwork = ["Listik", "ListikDictionary", "ListikSearch", "ListikLoading", "ListikProcessing", "ListikError", "ListikSleep"]
    @State private var pose = 0

    static func show() {
        let identifier = NSUserInterfaceItemIdentifier("VoicePenAbout")
        if let window = NSApp.windows.first(where: { $0.identifier == identifier }) {
            window.makeKeyAndOrderFront(nil)
            return
        }
        let window = NSWindow(contentViewController: NSHostingController(rootView: ListikAboutView()))
        window.isReleasedWhenClosed = false
        window.identifier = identifier
        window.title = "About VoicePen"
        window.styleMask = [.titled, .closable]
        window.center()
        window.makeKeyAndOrderFront(nil)
    }

    var body: some View {
        VStack(spacing: 12) {
            Button {
                pose = (pose + 1) % Self.artwork.count
            } label: {
                Image(Self.artwork[pose])
                    .resizable()
                    .interpolation(.none)
                    .frame(width: 128, height: 128)
                    .clipShape(RoundedRectangle(cornerRadius: 28))
            }
            .buttonStyle(.plain)
            .help("Next pose")
            .accessibilityLabel("Listik, next pose")
            Text("VoicePen").font(.title.bold())
            if let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String {
                Text("Version \(version)").foregroundStyle(.secondary)
            }
        }
        .padding(32)
        .frame(width: 320)
    }
}
