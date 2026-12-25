import SwiftUI

struct TranscriptWorkspaceListModel<Entry: Identifiable & Sendable> where Entry.ID: Hashable & Sendable {
    let entries: [Entry]
    let entryIDs: [Entry.ID]
    let dayGroups: [TranscriptDayGroup<Entry>]

    init(
        entries: [Entry],
        entryIDs: [Entry.ID],
        dayGroups: [TranscriptDayGroup<Entry>]
    ) {
        self.entries = entries
        self.entryIDs = entryIDs
        self.dayGroups = dayGroups
    }

    init(entries: [Entry], now: Date = Date(), entryDate: (Entry) -> Date) {
        self.entries = entries
        entryIDs = entries.map(\.id)
        dayGroups =
            TranscriptDayGroups(
                entries: entries,
                now: now,
                date: entryDate
            ).groups
    }
}

struct TranscriptWorkspaceView<
    Entry: Identifiable & Sendable,
    HeaderAccessory: View,
    RowContent: View,
    CenterContent: View,
    SidebarContent: View
>: View where Entry.ID: Hashable & Sendable {
    @Binding var selectedID: Entry.ID?
    @Binding var searchText: String
    @Environment(\.accessibilityReduceMotion) private var accessibilityReduceMotion
    @Environment(\.voicePenTheme) private var theme

    let listModel: TranscriptWorkspaceListModel<Entry>
    let hasSourceEntries: Bool
    let libraryTitle: String
    let isRecording: Bool
    let missingModelName: String?
    let emptyTitle: String
    let emptyDescription: String
    var emptyArtwork = "ListikSleep"
    let noMatchesTitle: String
    let noMatchesDescription: String
    @ViewBuilder let headerAccessory: () -> HeaderAccessory
    @ViewBuilder let rowContent: (Entry) -> RowContent
    @ViewBuilder let centerContent: (Entry?) -> CenterContent
    @ViewBuilder let sidebarContent: (Entry?) -> SidebarContent

    @FocusState private var isSearchFocused: Bool
    @State private var isSearchPresented = true
    @State private var summonedEmptyLibrary = false
    @State private var panels = TranscriptPanels()

    private var selectedEntry: Entry? {
        guard let selectedID else {
            return listModel.entries.first
        }
        return listModel.entries.first { $0.id == selectedID } ?? listModel.entries.first
    }

    var body: some View {
        GeometryReader { geometry in
            HStack(spacing: 0) {
                if panels.library && (hasSourceEntries || summonedEmptyLibrary) {
                    listPanel
                        .frame(width: min(274, max(218, geometry.size.width * 0.23)))
                    Divider()
                }

                readingPanel

                if panels.inspector, !listModel.entries.isEmpty {
                    Divider()
                    inspectorPanel
                        .frame(width: min(304, max(250, geometry.size.width * 0.26)))
                }
            }
        }
        .background(theme.background)
        .tint(nil)
        .background(searchKeyboardShortcut)
        .onExitCommand(perform: searchExitAction)
        .onAppear { ensureSelectedEntryIsVisible() }
        .onChange(of: listModel.entryIDs) { _, _ in ensureSelectedEntryIsVisible() }
    }

    private var searchExitAction: (() -> Void)? {
        guard panels.library, isSearchPresented, hasSourceEntries || summonedEmptyLibrary else { return nil }
        return { dismissSearch() }
    }

    private var readingPanel: some View {
        VStack(spacing: 0) {
            readerToolbar
            if isRecording, let missingModelName {
                Text("Download \(missingModelName) after recording to transcribe.")
                    .font(.callout)
                    .foregroundStyle(theme.textSecondary)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            if !hasSourceEntries || listModel.entries.isEmpty {
                emptyState
            } else {
                centerContent(selectedEntry)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var inspectorPanel: some View {
        sidebarContent(selectedEntry)
            .overlay(alignment: isRecording ? .topLeading : .topTrailing) {
                Button {
                    panels.toggleInspector()
                } label: {
                    Label("Close Details", systemImage: "xmark")
                        .labelStyle(.iconOnly)
                        .frame(width: 28, height: 28)
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.textSecondary)
                .help("Close Details")
                .padding(12)
            }
    }

    private var readerToolbar: some View {
        HStack(spacing: 8) {
            if listModel.entries.isEmpty {
                Text(libraryTitle)
                    .font(.system(size: 18, weight: .semibold))
            } else {
                Button {
                    panels.toggleLibrary()
                } label: {
                    Label(libraryTitle, systemImage: "sidebar.left")
                        .padding(.horizontal, 3)
                }
                .transcriptGlassButton()
                .accessibilityLabel(panels.library ? "Hide \(libraryTitle)" : "Show \(libraryTitle)")
                .help(panels.library ? "Hide \(libraryTitle)" : "Show \(libraryTitle) (⌘F) to search")
            }
            Spacer(minLength: 4)
            if !listModel.entries.isEmpty {
                Button("Details") { panels.toggleInspector() }
                    .transcriptGlassButton()
                    .help(panels.inspector ? "Hide Details" : "Show Details")
                    .accessibilityValue(panels.inspector ? "Shown" : "Hidden")
            }
            headerAccessory()
            if isRecording && (!panels.inspector || listModel.entries.isEmpty) {
                Color.clear.frame(width: 140)
            }
        }
        .lineLimit(1)
        .padding(.horizontal, 16)
        .frame(height: 60)
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label {
                Text(hasSourceEntries ? noMatchesTitle : emptyTitle)
            } icon: {
                Image(hasSourceEntries ? "ListikSearch" : emptyArtwork)
                    .resizable().scaledToFit().frame(width: 80)
            }
        } description: {
            Text(hasSourceEntries ? noMatchesDescription : emptyDescription)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var listPanel: some View {
        VStack(spacing: 0) {
            if isSearchPresented {
                searchField
                    .padding(.horizontal, 12)
                    .padding(.top, 14)
                    .transition(searchFieldTransition)
            }

            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    ForEach(listModel.dayGroups, id: \.day) { group in
                        Section {
                            ForEach(group.entries) { entry in
                                rowContent(entry)
                                    .transcriptListRowStyle(isSelected: selectedID == entry.id)
                                    .contentShape(Rectangle())
                                    .onTapGesture { selectedID = entry.id }
                                    .accessibilityAddTraits(selectedID == entry.id ? .isSelected : [])
                            }
                        } header: {
                            TranscriptDaySectionHeader(title: group.title)
                        }
                    }
                }
                .padding(.bottom, 12)
            }
            .id(listModel.entryIDs)
            .scrollIndicators(.automatic)
        }
    }

    private var searchField: some View {
        HStack(spacing: 6) {
            TextField("Search \(libraryTitle.lowercased())", text: $searchText)
                .textFieldStyle(.plain)
                .focused($isSearchFocused)

            if searchText.isEmpty {
                Text("⌘F")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(theme.textSecondary)
            } else {
                Button {
                    searchText = ""
                } label: {
                    Label("Clear search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
                .buttonStyle(.plain)
                .foregroundStyle(theme.textSecondary)
            }
        }
        .font(.system(size: 14))
        .padding(.horizontal, 12)
        .frame(height: 36)
        .background(theme.surfaceElevated, in: Capsule())
        .overlay {
            if isSearchFocused { Capsule().stroke(theme.blue, lineWidth: 2) }
        }
    }

    private var searchKeyboardShortcut: some View {
        Button {
            presentSearch()
        } label: {
            EmptyView()
        }
        .keyboardShortcut("f", modifiers: [.command])
        .buttonStyle(.plain)
        .frame(width: 0, height: 0)
        .opacity(0)
        .accessibilityHidden(true)
    }

    private var searchFieldTransition: AnyTransition {
        if accessibilityReduceMotion {
            return .opacity
        }

        return .move(edge: .top).combined(with: .opacity)
    }

    private var searchPresentationAnimation: Animation? {
        accessibilityReduceMotion ? .easeOut(duration: 0.12) : .smooth(duration: 0.16)
    }

    private func presentSearch() {
        panels.openSearch()
        summonedEmptyLibrary = !hasSourceEntries
        guard !isSearchPresented else {
            focusSearchField()
            return
        }

        withAnimation(searchPresentationAnimation) {
            isSearchPresented = true
        }
        focusSearchField()
    }

    private func dismissSearch() {
        guard isSearchPresented else { return }
        searchText = ""
        isSearchFocused = false
        summonedEmptyLibrary = false
        withAnimation(searchPresentationAnimation) {
            isSearchPresented = false
        }
    }

    private func focusSearchField() {
        Task { @MainActor in
            await Task.yield()
            isSearchFocused = true
        }
    }

    private func ensureSelectedEntryIsVisible() {
        guard !listModel.entries.contains(where: { $0.id == selectedID }) else { return }
        selectedID = listModel.entries.first?.id
    }
}

extension View {
    @ViewBuilder
    func transcriptGlassButton() -> some View {
        if #available(macOS 26, *) {
            self.buttonStyle(.glass).controlSize(.extraLarge).tint(nil)
        } else {
            self.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large)
        }
    }
}

struct TranscriptHeading {
    let date: Date
    let duration: TimeInterval?
    var isMeeting = false
    var speakerCount: Int?

    var title: String {
        let calendar = Calendar.current
        let day: String
        if calendar.isDateInToday(date) {
            day = "Today"
        } else if calendar.isDateInYesterday(date) {
            day = "Yesterday"
        } else {
            day = date.formatted(date: .abbreviated, time: .omitted)
        }
        return "\(day) at \(date.formatted(date: .omitted, time: .shortened))"
    }

    var exactDate: String { date.formatted(date: .complete, time: .standard) }

    var summary: String {
        var items: [String] = []
        if let duration {
            if duration >= 60 {
                items.append(
                    Duration.seconds(duration.rounded()).formatted(
                        .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)
                    ))
            } else {
                items.append(MeetingDurationFormatter.historyText(duration))
            }
        }
        if isMeeting, let speakerCount, speakerCount > 0 {
            items.append(speakerCount == 1 ? "1 speaker" : "\(speakerCount) speakers")
        } else {
            items.append(isMeeting ? "Meeting" : "Dictation")
        }
        return items.joined(separator: "   ·   ")
    }
}

struct TranscriptDaySectionHeader: View {
    @Environment(\.voicePenTheme) private var theme
    let title: String

    var body: some View {
        Text(title)
            .font(.system(size: 12, weight: .semibold))
            .foregroundStyle(theme.textTertiary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 7)
            .background(theme.background)
    }
}

struct TranscriptListRowStyle: ViewModifier {
    @Environment(\.voicePenTheme) private var theme
    let isSelected: Bool
    @State private var isHovered = false

    private var backgroundColor: Color {
        if isSelected {
            return theme.textPrimary.opacity(0.09)
        }
        return isHovered ? theme.textPrimary.opacity(0.05) : Color.clear
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 10)
            .padding(.vertical, 9)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill(backgroundColor)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 1)
            .onHover { isHovered = $0 }
            .animation(.easeOut(duration: 0.12), value: isHovered)
            .animation(.easeOut(duration: 0.12), value: isSelected)
    }
}

extension View {
    func transcriptListRowStyle(isSelected: Bool) -> some View {
        modifier(TranscriptListRowStyle(isSelected: isSelected))
    }
}

struct TranscriptSidebarSection<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    init(_ title: String, @ViewBuilder content: @escaping () -> Content) {
        self.title = title
        self.content = content
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(title)
                .font(.subheadline.weight(.semibold))

            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct TranscriptInspector<Overview: View, Processing: View>: View {
    @Environment(\.voicePenTheme) private var theme
    let heading: TranscriptHeading
    let deleteTitle: String
    let delete: () -> Void
    @ViewBuilder let overview: () -> Overview
    @ViewBuilder let processing: () -> Processing
    @State private var showsProcessing = false

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(spacing: 0) {
                    Image(heading.isMeeting ? "SidebarMeetings" : "SidebarDictations")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(width: 40, height: 40)
                        .foregroundStyle(theme.blue)
                        .frame(width: 76, height: 76)
                        .background(theme.surfaceElevated, in: Circle())
                        .accessibilityHidden(true)
                    Text(heading.title)
                        .font(.system(size: 17, weight: .bold))
                        .multilineTextAlignment(.center)
                        .help(heading.exactDate)
                        .padding(.top, 14)
                    Text(heading.summary)
                        .foregroundStyle(theme.textSecondary)
                        .padding(.top, 6)
                    Picker("Details", selection: $showsProcessing) {
                        Text("Overview").tag(false)
                        Text("Processing").tag(true)
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                    .tint(.secondary)
                    .controlSize(.large)
                    .padding(.top, 22)
                    .padding(.bottom, 12)

                    VStack(alignment: .leading, spacing: 14) {
                        if showsProcessing { processing() } else { overview() }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 16)
                .padding(.top, 54)
                .padding(.bottom, 16)
            }
            Divider()
            Button(role: .destructive, action: delete) {
                Label(deleteTitle, systemImage: "trash")
                    .font(.system(size: 13, weight: .medium))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundStyle(theme.red)
            .padding(16)
        }
    }
}

struct TranscriptMetadataGrid: View {
    let rows: [(label: String, value: String)]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows, id: \.label) { row in
                let label = Text(row.label).foregroundStyle(.secondary)
                let value = Text(row.value)
                    .font(.system(size: 12, weight: .medium).monospacedDigit())
                    .textSelection(.enabled)
                ViewThatFits(in: .horizontal) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        label
                        Spacer(minLength: 0)
                        value
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        label
                        value.fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.system(size: 13))
                .padding(.vertical, 10)
                Divider()
            }
        }
    }
}
