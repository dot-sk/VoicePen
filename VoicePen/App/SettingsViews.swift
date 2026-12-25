import AppKit
import Combine
import Foundation
import KeyboardShortcuts
import SwiftUI

struct AboutView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var historyStore: VoiceHistoryStore
    @Environment(\.voicePenTheme) private var theme

    private let linkedInURL = URL(string: "https://www.linkedin.com/in/khokhlachev/")!

    private var historyStorageCaption: String {
        historyStore.storageStats.formattedDiskUsageSize
    }

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 14) {
                    Image(nsImage: NSApplication.shared.applicationIconImage)
                        .resizable()
                        .frame(width: 58, height: 58)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("VoicePen")
                            .font(.system(size: 26, weight: .semibold, design: .rounded))

                        Text("Offline push-to-talk dictation for macOS")
                            .foregroundStyle(.secondary)
                    }
                }

                Divider()

                Text("Made by Sergey Khokhlachev.")
                    .font(.system(size: 14, weight: .medium))

                Text("VoicePen works locally on your Mac, does not send your voice or text to cloud services, and has 0 analytics.")
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                Link(destination: linkedInURL) {
                    Label("Sergey Khokhlachev on LinkedIn", systemImage: "link")
                }
            }
            .padding(.vertical, 10)
        } footer: {
            Text("Model downloads happen only after confirmation. Transcription runs locally with installed models.")
        }

        Section {
            LabeledContent("Status", value: controller.appState.menuTitle)
            LabeledContent("Privacy", value: "Offline only, 0 analytics")
            LabeledContent("History storage", value: historyStorageCaption)
            DisclosureGroup("History database") {
                LabeledContent("Database", value: controller.historyURL.path)
            }
        } header: {
            Text("App")
        } footer: {
            Text("Dictation and meeting recordings stay on this Mac.")
        }
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var historyStore: VoiceHistoryStore
    let openSection: (VoicePenSettingsSection) -> Void

    private var stats: VoiceTranscriptionUsageStats {
        historyStore.usageStats
    }

    private var pushToTalkHint: String {
        controller.settingsStore.hotkeyPreference.menuBarHint()
    }

    private var statusAction: HomeStatusAction? {
        switch controller.appState {
        case .missingMicrophonePermission, .missingAccessibilityPermission, .missingSystemAudioPermission:
            return HomeStatusAction(title: "Open Settings", destination: .config)
        case .missingModel:
            return HomeStatusAction(title: "Open Models", destination: .model)
        default:
            return nil
        }
    }

    var body: some View {
        HomeDashboardView(
            stats: HomeDashboardStats(stats: stats),
            appState: controller.appState,
            pushToTalkHint: pushToTalkHint,
            statusAction: statusAction,
            performStatusAction: openSection,
            settingsStore: controller.settingsStore,
            meetingHistoryStore: controller.meetingHistoryStore
        )
    }
}

private struct ShortcutLimitNotice: View {
    var body: some View {
        Text("Some shortcuts are reserved by macOS or app menus. Try Control or Command with a letter.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct ModesSettingsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: AppSettingsStore
    @Environment(\.voicePenTheme) private var theme
    @State private var saveError: String?
    private let modesDescription =
        "Choose how VoicePen handles dictation in the active app. Configure an AI provider in TOML first for full supported command parsing."

    private var currentConfig: UserConfig {
        controller.userConfigLoadResult.config
    }

    private var developerModeSelection: Binding<DeveloperMode> {
        Binding(
            get: { settingsStore.developerModeOverride ?? .auto },
            set: { controller.updateDeveloperModeOverride($0) }
        )
    }

    private var parserEnabled: Binding<Bool> {
        Binding(
            get: { currentConfig.developer.intentParser.enabled },
            set: { newValue in
                persistDeveloperIntentParserSettings { config in
                    config.enabled = newValue
                }
            }
        )
    }

    private var confidenceThreshold: Binding<Double> {
        Binding(
            get: { currentConfig.developer.intentParser.confidenceThreshold },
            set: { newValue in
                persistDeveloperIntentParserSettings { config in
                    config.confidenceThreshold = newValue
                }
            }
        )
    }

    var body: some View {
        Form {
            Section {
                Text(modesDescription)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Section {
                Picker("Current mode", selection: developerModeSelection) {
                    ForEach(DeveloperMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
            } header: {
                Text("Mode")
            }

            ForEach(DeveloperMode.allCases) { mode in
                Section {
                    modeSectionContent(for: mode)
                } header: {
                    Text(mode.displayName)
                }
            }

            if let saveError {
                Section {
                    Text(saveError)
                        .foregroundStyle(theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                } header: {
                    Text("Status")
                }
            }
        }
        .formStyle(.grouped)
        .padding(18)
        .voicePenThemedScreen(theme)
    }

    @ViewBuilder
    private func modeSectionContent(for mode: DeveloperMode) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(mode.userDescription)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)

        if mode == .developer {
            Divider()
            developerCommandParsingControls
        }
    }

    private var developerCommandParsingControls: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle("Use AI for supported developer commands", isOn: parserEnabled)

            LabeledContent("Confidence threshold") {
                HStack(spacing: 10) {
                    Slider(value: confidenceThreshold, in: 0...1, step: 0.05)
                        .frame(width: 220)
                    Text(currentConfig.developer.intentParser.confidenceThreshold.formatted(.number.precision(.fractionLength(2))))
                        .monospacedDigit()
                        .frame(width: 42, alignment: .trailing)
                }
            }

            Text("TOML provider settings only connect the model. This switch decides whether developer contexts may use AI for short supported command phrases.")
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
    }

    private func persistDeveloperIntentParserSettings(_ update: (inout DeveloperIntentParserConfig) -> Void) {
        do {
            try controller.updateDeveloperIntentParserSettings(update)
            saveError = nil
        } catch {
            saveError = "Mode settings could not be saved: \(error.localizedDescription)"
        }
    }
}

struct ConfigSettingsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: AppSettingsStore
    @StateObject private var agentTools = AgentToolSetup()
    @Environment(\.voicePenTheme) private var theme
    @Environment(\.settingsSearchRequest) private var request
    @State private var query = ""
    @FocusState private var searchFocused: Bool
    @State private var usage: String?
    @State private var agentSettingsError: String?
    @State private var isConfigReloaded = false
    @State private var configReloadFeedbackTask: Task<Void, Never>?

    private var hotkeyPreference: Binding<HotkeyPreference> {
        Binding(
            get: { settingsStore.hotkeyPreference },
            set: { controller.updateHotkeyPreference($0) }
        )
    }

    private var boostDictationInputGain: Binding<Bool> {
        Binding(
            get: { settingsStore.boostDictationInputGain },
            set: { controller.updateBoostDictationInputGain($0) }
        )
    }

    private var dictationDenoisingEnabled: Binding<Bool> {
        Binding(
            get: { settingsStore.dictationDenoisingEnabled },
            set: { controller.updateDictationDenoisingEnabled($0) }
        )
    }

    private var audioInputSelection: Binding<AudioInputSelection> {
        Binding(
            get: { settingsStore.audioInputSelection },
            set: { controller.updateAudioInputSelection($0) }
        )
    }

    private var meetingVoiceLevelingEnabled: Binding<Bool> {
        Binding(
            get: { settingsStore.meetingVoiceLevelingEnabled },
            set: { controller.updateMeetingVoiceLevelingEnabled($0) }
        )
    }

    private var saveDictationAudioEnabled: Binding<Bool> {
        Binding(
            get: { settingsStore.saveDictationAudioEnabled },
            set: { controller.updateSaveDictationAudioEnabled($0) }
        )
    }

    private var saveMeetingAudioEnabled: Binding<Bool> {
        Binding(
            get: { settingsStore.saveMeetingAudioEnabled },
            set: { controller.updateSaveMeetingAudioEnabled($0) }
        )
    }

    private var savedAudioStorageLimitGB: Binding<Double> {
        Binding(
            get: { Double(settingsStore.savedAudioStorageLimitGB) },
            set: { controller.updateSavedAudioStorageLimitGB(Int($0.rounded())) }
        )
    }

    private var meetingTranscriptTimecodesEnabled: Binding<Bool> {
        Binding(
            get: { settingsStore.meetingTranscriptTimecodesEnabled },
            set: { controller.updateMeetingTranscriptTimecodesEnabled($0) }
        )
    }

    private var meetingDiarizationEnabled: Binding<Bool> {
        Binding(
            get: { settingsStore.meetingDiarizationEnabled },
            set: { controller.updateMeetingDiarizationEnabled($0) }
        )
    }

    private var meetingSystemAudioSourceMode: Binding<MeetingSystemAudioSourceMode> {
        Binding(
            get: { settingsStore.meetingSystemAudioSourceMode },
            set: scheduleMeetingSystemAudioSourceModeUpdate
        )
    }

    private func agentAccessSettings(isFirstGroup: Bool) -> some View {
        Section {
            agentToolRow(
                title: "VoicePen CLI", path: "~/.local/bin/voicepen", status: agentTools.cli,
                action: "Install in PATH", identifier: "agent-install-cli"
            ) {
                agentTools.installCLI()
            }
            .task { await agentTools.refresh() }
            agentToolRow(
                title: "Shared agent skill", path: "~/.agents/skills/voicepen/SKILL.md", status: agentTools.skill,
                action: "Install Skill", identifier: "agent-install-skill"
            ) {
                agentTools.installSkill()
            }
            Toggle("Allow local CLI and MCP access", isOn: agentBinding(\.agentAccessEnabled, controller.updateAgentAccessEnabled))
            Toggle("Allow dictionary import requests", isOn: agentBinding(\.agentDictionaryWriteEnabled, controller.updateAgentDictionaryWriteEnabled))
                .disabled(!settingsStore.agentAccessEnabled)
            Toggle("Allow meeting recording requests", isOn: agentBinding(\.agentRecordingEnabled, controller.updateAgentRecordingEnabled))
                .disabled(!settingsStore.agentAccessEnabled)
            if let agentSettingsError {
                Label(agentSettingsError, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(theme.orange)
            }
        } header: {
            if isFirstGroup {
                Text("Agent Access").id(SettingsPage.permissions)
            } else {
                Text("Agent Access")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("Run `voicepen --help` for commands or `voicepen mcp` to start the MCP server over stdio.")
                    .textSelection(.enabled)
                if let command = agentTools.pathCommand {
                    HStack(spacing: 6) {
                        Text("If your shell can’t find `voicepen`, run")
                        Text(verbatim: command)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        CopyButton(title: "Copy PATH Command") { controller.copyToClipboard(command) }
                    }
                }
                Text(
                    """
                    With access on, any process under your Mac account can read transcripts and your dictionary, \
                    follow meeting events and transcribe files. Agents may send data to other services. \
                    VoicePen asks before each import or recording change.
                    """)
            }
        }
    }

    private func agentToolRow(
        title: String, path: String, status: AgentToolStatus?, action: String, identifier: String,
        install: @escaping () -> Void
    ) -> some View {
        LabeledContent {
            switch status {
            case nil:
                ProgressView()
                    .controlSize(.small)
                    .accessibilityLabel("Checking \(title)")
            case .installed:
                Label("Installed", systemImage: "checkmark.circle")
                    .accessibilityLabel("\(title) installed")
            case .notInstalled, .conflict, .failed:
                Button(action, action: install)
                    .accessibilityIdentifier(identifier)
            }
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(path)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                if status == .conflict || status == .failed {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Image(systemName: "exclamationmark.triangle")
                            .foregroundStyle(theme.orange)
                            .accessibilityHidden(true)
                        Text(
                            status == .conflict
                                ? "This path is already in use. Check the existing file or link before retrying."
                                : "Can’t install here. Check folder permissions and try again."
                        )
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .font(.caption)
                }
            }
        }
    }

    private func agentBinding(_ key: KeyPath<AppSettingsStore, Bool>, _ update: @escaping (Bool) throws -> Void) -> Binding<Bool> {
        Binding(
            get: { settingsStore[keyPath: key] },
            set: { value in
                do {
                    try update(value)
                    agentSettingsError = nil
                } catch {
                    agentSettingsError = "Couldn’t save agent permissions. The previous setting still applies. Try again."
                }
            }
        )
    }

    private var openAtLogin: Binding<Bool> {
        Binding(
            get: { settingsStore.openAtLogin },
            set: { controller.updateOpenAtLogin($0) }
        )
    }

    private var appAppearanceMode: Binding<AppAppearanceMode> {
        Binding(
            get: { settingsStore.appAppearanceMode },
            set: { controller.updateAppAppearanceMode($0) }
        )
    }

    var body: some View {
        let pages = SettingsPage.matches(query)
        ScrollViewReader { reader in
            VStack(spacing: 10) {
                HStack {
                    TextField("Search settings", text: $query)
                        .accessibilityLabel("Search settings")
                        .accessibilityIdentifier("settings-search")
                        .focused($searchFocused)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 540)
                        .onExitCommand { query = "" }
                }
                .padding(.horizontal)
                HStack(spacing: 14) {
                    ForEach(pages, id: \.self) { page in
                        Button(page.rawValue) {
                            reader.scrollTo(page, anchor: .top)
                        }
                        .buttonStyle(.link)
                    }
                }
                .controlSize(.small)
                if pages.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    Form {
                        if pages.contains(.general) { generalSettings }
                        if pages.contains(.microphone) { microphoneSettings }
                        if pages.contains(.dictation) { dictationSettings }
                        if pages.contains(.meetings) { meetingsSettings }
                        if pages.contains(.storage) { storageSettings }
                        if pages.contains(.permissions) {
                            let groups = SettingsPage.PermissionGroup.matches(query)
                            if groups.contains(.system) { PermissionsSettingsSection(controller: controller) }
                            if groups.contains(.agents) { agentAccessSettings(isFirstGroup: groups.first == .agents) }
                        }
                        if pages.contains(.advanced) { advancedSettings }
                    }
                    .formStyle(.grouped)
                }
            }
        }
        .padding(.top, 14)
        .voicePenThemedScreen(theme)
        .onChange(of: request, initial: true) { _, value in
            query = value?.page.rawValue ?? ""
            searchFocused = true
        }
        .onChange(of: controller.mainWindowNavigationRequest) { _, value in
            if value?.destination == .settings {
                query = ""
                searchFocused = true
            }
        }
        .task {
            await Task.yield()
            guard !Task.isCancelled else { return }
            searchFocused = true
            controller.reloadUserConfig()
        }
        .onDisappear { configReloadFeedbackTask?.cancel() }
    }

    private func matches(_ page: SettingsPage, _ terms: String) -> Bool {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return term.isEmpty || page.rawValue.localizedStandardContains(term) || terms.localizedStandardContains(term)
    }

    @ViewBuilder
    private var generalSettings: some View {
        Section {
            if matches(.general, "Launch Open VoicePen at login") {
                Toggle("Open VoicePen at login", isOn: openAtLogin)
            }
            if matches(.general, "Appearance Theme System Light Dark") {
                Picker("Theme", selection: appAppearanceMode) {
                    ForEach(AppAppearanceMode.allCases) { mode in
                        Text(mode.displayName).tag(mode)
                    }
                }
                .pickerStyle(.menu)
            }
            if matches(.general, "About") {
                Button("About VoicePen…") { ListikAboutView.show() }
            }
        } header: {
            Text("General").id(SettingsPage.general)
        }
    }

    @ViewBuilder
    private var microphoneSettings: some View {
        Section {
            if matches(.microphone, "Audio Input") {
                Picker("Microphone", selection: audioInputSelection) {
                    ForEach(controller.audioInputDeviceOptions) { option in
                        Text(option.title)
                            .tag(option.selection)
                            .disabled(!option.isAvailable)
                    }
                }
                .pickerStyle(.menu)
                .onAppear { controller.refreshAudioInputDevices() }
            }
            if matches(.microphone, "Audio Noise suppression RNNoise") {
                Toggle(isOn: dictationDenoisingEnabled) {
                    configSettingLabel(
                        "Microphone noise suppression",
                        help:
                            "Reduce microphone noise during dictation and meetings with RNNoise. System audio and saved originals stay unchanged. Changes apply to the next recording or meeting retry."
                    )
                }
            }
        } header: {
            Text("Microphone").id(SettingsPage.microphone)
        } footer: {
            Text("Dictation and meetings use this microphone. If it disconnects, reconnect it or choose another microphone.")
        }
    }

    @ViewBuilder
    private var dictationSettings: some View {
        Section {
            if matches(.dictation, "Push-to-talk hotkey Custom shortcut") {
                Picker("Push-to-talk hotkey", selection: hotkeyPreference) {
                    ForEach(HotkeyPreference.allCases) { preference in
                        Text(preference.displayName)
                            .tag(preference)
                    }
                }
                .pickerStyle(.menu)

                if settingsStore.hotkeyPreference == .custom {
                    LabeledContent {
                        KeyboardShortcuts.Recorder(for: .voicePenPushToTalk) { _ in
                            Task { @MainActor in
                                controller.customHotkeyDidChange()
                            }
                        }
                        .controlSize(.small)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    } label: {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Custom shortcut")
                            ShortcutLimitNotice()
                        }
                    }
                }
            }
            if matches(.dictation, "Boost microphone level during dictation") {
                Toggle("Boost microphone level during dictation", isOn: boostDictationInputGain)
            }
        } header: {
            Text("Dictation").id(SettingsPage.dictation)
        } footer: {
            Text("VoicePen can temporarily raise supported microphone input levels while recording.")
        }
    }

    @ViewBuilder
    private var meetingsSettings: some View {
        Section {
            if matches(.meetings, "Meeting voice leveling") {
                Toggle("Meeting voice leveling", isOn: meetingVoiceLevelingEnabled)
            }
            if matches(.meetings, "System Audio Source Selected apps Add Apps") {
                Picker("System Audio Source", selection: meetingSystemAudioSourceMode) {
                    ForEach(MeetingSystemAudioSourceMode.allCases) { mode in
                        Text(mode.title)
                            .tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if settingsStore.meetingSystemAudioSourceMode != .all {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Selected apps")
                            Spacer()
                            Button {
                                controller.chooseMeetingSystemAudioApp()
                            } label: {
                                Label("Add Apps", systemImage: "plus")
                            }
                        }

                        if settingsStore.meetingAudioAppSelections.isEmpty {
                            Text("No apps selected")
                                .foregroundStyle(.secondary)
                        } else {
                            ForEach(settingsStore.meetingAudioAppSelections) { app in
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(app.displayName)
                                        Text(app.bundleIdentifier)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Button {
                                        controller.removeMeetingSystemAudioApp(
                                            bundleIdentifier: app.bundleIdentifier
                                        )
                                    } label: {
                                        Label("Remove App", systemImage: "minus.circle")
                                    }
                                    .labelStyle(.iconOnly)
                                    .help("Remove App")
                                }
                            }
                        }
                    }
                }
            }
            if matches(.meetings, "Meeting transcript timecodes") {
                Toggle(isOn: meetingTranscriptTimecodesEnabled) {
                    configSettingLabel(
                        "Meeting transcript timecodes",
                        help: "Adds meeting-relative timecodes to the transcript."
                    )
                }
                .disabled(!controller.recognitionCapabilities.timestamps)
            }
            if matches(.meetings, "Meeting diarization speaker labels") {
                Toggle(isOn: meetingDiarizationEnabled) {
                    configSettingLabel(
                        "Meeting diarization",
                        help: "Adds experimental offline speaker labels for Meeting Mode with a separate local diarization model."
                    )
                }
                .disabled(!controller.recognitionCapabilities.timestamps)
            }
            if matches(.meetings, "Meeting transcript timecodes Meeting diarization speaker labels") && !controller.recognitionCapabilities.timestamps {
                Text("The selected model produces plain text. Saved timecode and speaker preferences apply again with Whisper.")
                    .foregroundStyle(.secondary)
            }
        } header: {
            Text("Meetings").id(SettingsPage.meetings)
        } footer: {
            Text("Voice leveling balances volume before transcription. If processing is unavailable, VoicePen uses the original levels.")
        }
    }

    @ViewBuilder
    private var storageSettings: some View {
        Section {
            if matches(.storage, "Save dictation recordings") {
                Toggle("Save dictation recordings", isOn: saveDictationAudioEnabled)
            }
            if matches(.storage, "Save meeting recordings") {
                Toggle("Save meeting recordings", isOn: saveMeetingAudioEnabled)
            }
            if matches(.storage, "Storage limit") {
                LabeledContent {
                    HStack(spacing: 10) {
                        Slider(
                            value: savedAudioStorageLimitGB,
                            in: Double(VoicePenConfig.minimumSavedAudioStorageLimitGB)...Double(VoicePenConfig.maximumSavedAudioStorageLimitGB),
                            step: 1
                        )
                        .frame(width: 220)
                        Text("\(settingsStore.savedAudioStorageLimitGB) GB")
                            .monospacedDigit()
                            .frame(width: 54, alignment: .trailing)
                    }
                } label: {
                    Text("Storage limit")
                }
            }
            if matches(.storage, "Space used") {
                LabeledContent("Space used", value: usage ?? "Measuring…")
            }
            if matches(.storage, "Open Recordings Folder") {
                Button {
                    controller.openSavedRecordingsFolder()
                } label: {
                    Label("Open Recordings Folder", systemImage: "folder")
                }
            }
        } header: {
            Text("Storage").id(SettingsPage.storage)
        } footer: {
            Text(
                "When enabled, VoicePen saves captured audio before software filters. Meeting recordings contain one mix of microphone and system audio. Saving audio does not change transcription or history behavior."
            )
        }
        .task {
            usage = nil
            let result = await controller.savedAudioUsage()
            guard !Task.isCancelled else { return }
            usage = result ?? "Unavailable"
        }
    }

    @ViewBuilder
    private var advancedSettings: some View {
        Section {
            LabeledContent("Path", value: controller.userConfigURL.path)
            LabeledContent(
                "Status",
                value: controller.userConfigLoadResult.diagnosticNotes.isEmpty ? "Loaded" : "Using last valid config"
            )

            HStack {
                Button {
                    controller.reloadUserConfig()
                    showConfigReloadedFeedback()
                } label: {
                    ZStack {
                        Label("Reload Config", systemImage: "arrow.clockwise")
                            .opacity(isConfigReloaded ? 0 : 1)
                        Label("Reloaded", systemImage: "checkmark")
                            .opacity(isConfigReloaded ? 1 : 0)
                    }
                    .accessibilityHidden(true)
                }
                .foregroundStyle(isConfigReloaded ? theme.green : theme.textPrimary)
                .help(isConfigReloaded ? "Config reloaded" : "Reload Config")
                .accessibilityLabel(isConfigReloaded ? "Config reloaded" : "Reload Config")

                Button {
                    controller.openUserConfigFile()
                } label: {
                    Label("Open Config File", systemImage: "doc.text")
                }
            }
        } header: {
            Text("Advanced").id(SettingsPage.advanced)
        } footer: {
            Text("Dictation reloads this TOML file automatically. Reload Config refreshes settings displays and environment values immediately.")
        }

        if matches(.advanced, "About status history database privacy") {
            AboutView(controller: controller, historyStore: controller.historyStore)
        }
        if !controller.userConfigLoadResult.diagnosticNotes.isEmpty {
            Section {
                ForEach(controller.userConfigLoadResult.diagnosticNotes, id: \.self) { note in
                    Text(note)
                        .foregroundStyle(theme.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            } header: {
                Text("Diagnostics")
            }
        }
    }

    private func scheduleMeetingSystemAudioSourceModeUpdate(_ mode: MeetingSystemAudioSourceMode) {
        Task { @MainActor in
            await Task.yield()
            controller.updateMeetingSystemAudioSourceMode(mode)
        }
    }

    private func showConfigReloadedFeedback() {
        isConfigReloaded = true
        configReloadFeedbackTask?.cancel()
        configReloadFeedbackTask = Task {
            try? await Task.sleep(for: VoicePenConfig.historyCopyFeedbackDuration)
            await MainActor.run {
                isConfigReloaded = false
            }
        }
    }

    private func configSettingLabel(_ title: String, help: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
            HelpTipButton(title: title, text: help)
        }
    }
}

private struct PermissionsSettingsSection: View {
    @ObservedObject var controller: AppController

    var body: some View {
        Section {
            LabeledContent("Microphone", value: controller.microphonePermissionTitle)
            LabeledContent("System Audio", value: controller.systemAudioPermissionTitle)
            LabeledContent("Text insertion", value: controller.accessibilityPermissionTitle)
            DisclosureGroup("App details") {
                LabeledContent("Bundle ID", value: controller.runningBundleIdentifier)
                LabeledContent("Running app", value: controller.runningAppPath)
            }

            HStack {
                Button {
                    controller.requestMicrophonePermission()
                } label: {
                    Label("Request Microphone", systemImage: "mic")
                }

                Button {
                    controller.requestSystemAudioRecordingPermission()
                } label: {
                    Label("System Audio Settings", systemImage: "waveform")
                }

                Button {
                    controller.requestAccessibilityPermission()
                } label: {
                    Label("Accessibility Settings", systemImage: "hand.raised")
                }

                Button {
                    controller.refreshPermissionState()
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
            }
        } header: {
            Text("Permissions").id(SettingsPage.permissions)
        } footer: {
            Text(
                "Text insertion uses macOS Accessibility permission for Cmd-V. VoicePen works offline, has 0 analytics, and sends no voice data anywhere."
            )
        }
    }
}

struct ModelSettingsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var settingsStore: AppSettingsStore
    @Environment(\.voicePenTheme) private var theme
    @State var showsDetails = false
    @State private var showingDownloadConfirmation = false
    @State private var showingDeleteConfirmation = false
    @State private var showingDiarizationDownloadConfirmation = false
    @State private var showingDiarizationDeleteConfirmation = false

    private var languageSelection: Binding<String> {
        Binding(
            get: { settingsStore.transcriptionLanguage },
            set: { _ = controller.updateTranscriptionLanguage($0) }
        )
    }

    private var localDecodingProfileSelection: Binding<LocalDecodingProfile> {
        Binding(
            get: { settingsStore.localDecodingProfile },
            set: { controller.updateLocalDecodingProfile($0) }
        )
    }

    var body: some View {
        let installed = controller.isModelInstalled
        Form {
            ModelMeasurementsView(
                controller: controller, history: controller.historyStore,
                selectedID: settingsStore.selectedModelId, selectedInstalled: installed
            )

            Section {
                LabeledContent("Model", value: controller.selectedModel.displayName)
                LabeledContent("Languages", value: controller.selectedModel.languageSupportLabel)
                LabeledContent("Size", value: controller.selectedModel.sizeLabel)
                LabeledContent("Status", value: installed ? "Installed" : "Missing")
                if controller.isDownloadingModel {
                    modelDownloadProgressView
                }

                HStack {
                    if controller.isDownloadingModel {
                        Button(role: .cancel) {
                            controller.cancelModelDownload()
                        } label: {
                            Label("Cancel Download", systemImage: "xmark.circle")
                        }
                    } else {
                        Button {
                            showingDownloadConfirmation = true
                        } label: {
                            Label("Download Model", systemImage: "arrow.down.circle")
                        }
                        .disabled(installed || controller.selectedModel.remoteFile == nil)
                    }

                    Button {
                        controller.openModelFolder()
                    } label: {
                        Label("Open Folder", systemImage: "folder")
                    }

                    Button(role: .destructive) {
                        showingDeleteConfirmation = true
                    } label: {
                        Label("Delete Files", systemImage: "trash")
                    }
                    .disabled(controller.isDownloadingModel || !controller.hasDownloadedModelFiles)
                }

                if case .error(let message) = controller.appState {
                    Text(message).foregroundStyle(theme.orange)
                }

                DisclosureGroup("Technical details", isExpanded: $showsDetails) {
                    LabeledContent("Model ID", value: controller.selectedModel.id)
                    LabeledContent("Backend", value: controller.selectedModel.sourceKind)
                    LabeledContent("Version", value: controller.selectedModel.version)
                    LabeledContent("Acceleration", value: controller.modelAccelerationStatus.accelerationSummary)
                    LabeledContent(controller.modelAccelerationStatus.model.displayName) {
                        artifactStatusLabel(controller.modelAccelerationStatus.model)
                    }
                    ForEach(controller.modelAccelerationStatus.companionArtifacts) { artifact in
                        LabeledContent(artifact.displayName) {
                            artifactStatusLabel(artifact)
                        }
                    }
                    LabeledContent("Install path", value: controller.userModelDirectory.path)

                    CopyButton(
                        title: "Copy Diagnostics",
                        systemImage: "stethoscope",
                        presentation: .label
                    ) {
                        controller.copyModelDiagnostics()
                    }
                }
            }

            Section {
                Picker(selection: languageSelection) {
                    ForEach(AppSettingsStore.supportedLanguages) { language in
                        Text(language.displayName)
                            .tag(language.code)
                    }
                } label: {
                    recognitionSettingLabel(
                        "Primary language",
                        help: "Auto-detect is recommended for multilingual dictation. Choosing one language can be faster and more predictable when you know what you will speak."
                    )
                }
                .pickerStyle(.menu)

                Picker(selection: localDecodingProfileSelection) {
                    ForEach(AppSettingsStore.supportedLocalDecodingProfiles) { profile in
                        Text(profile.displayName)
                            .tag(profile)
                    }
                } label: {
                    recognitionSettingLabel(
                        "Decoding",
                        help: "Standard is faster. Maximum quality uses beam search to consider more transcript candidates and can take longer."
                    )
                }
                .pickerStyle(.menu)
                .disabled(!controller.recognitionCapabilities.configurableDecoding)
                if !controller.recognitionCapabilities.configurableDecoding {
                    LabeledContent("Effective recognition", value: controller.recognitionCapabilities.fixedRecognitionDescription)
                }

            } header: {
                Text("Recognition")
            }

            Section {
                LabeledContent("Model", value: "NVIDIA Nemotron-3 Diarization (offline)")
                LabeledContent("Status", value: controller.meetingDiarizationModelStatusTitle)
                LabeledContent("Install path", value: controller.meetingDiarizationModelDirectory.path)

                if controller.isDownloadingMeetingDiarizationModel {
                    meetingDiarizationModelDownloadProgressView
                }

                HStack {
                    if controller.isDownloadingMeetingDiarizationModel {
                        Button(role: .cancel) {
                            controller.cancelMeetingDiarizationModelDownload()
                        } label: {
                            Label("Cancel Download", systemImage: "xmark.circle")
                        }
                    } else {
                        Button {
                            showingDiarizationDownloadConfirmation = true
                        } label: {
                            Label("Download Model", systemImage: "arrow.down.circle")
                        }
                        .disabled(controller.isMeetingDiarizationModelInstalled)
                    }

                    Button(role: .destructive) {
                        showingDiarizationDeleteConfirmation = true
                    } label: {
                        Label("Delete Files", systemImage: "trash")
                    }
                    .disabled(
                        controller.isDownloadingMeetingDiarizationModel
                            || !controller.isMeetingDiarizationModelInstalled
                    )
                }
            } header: {
                Text("Meeting diarization")
            }

        }
        .formStyle(.grouped)
        .padding(18)
        .voicePenThemedScreen(theme)
        .alert("Download transcription model?", isPresented: $showingDownloadConfirmation) {
            Button("Download") {
                controller.downloadModel()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("VoicePen will download \(controller.selectedModel.displayName) to Application Support.")
        }
        .alert("Delete downloaded model files?", isPresented: $showingDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                controller.deleteDownloadedModelFiles()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("VoicePen will remove downloaded files for \(controller.selectedModel.displayName). Bundled app resources will not be deleted.")
        }
        .alert("Download meeting diarization model?", isPresented: $showingDiarizationDownloadConfirmation) {
            Button("Download") {
                controller.downloadMeetingDiarizationModel()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("VoicePen will download local VAD and speaker embedding files for Meeting Mode.")
        }
        .alert("Delete meeting diarization model files?", isPresented: $showingDiarizationDeleteConfirmation) {
            Button("Delete", role: .destructive) {
                controller.deleteMeetingDiarizationModelFiles()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("VoicePen will remove downloaded Meeting diarization files. Transcription models are not affected.")
        }
    }

    private func recognitionSettingLabel(_ title: String, help: String) -> some View {
        HStack(spacing: 6) {
            Text(title)
            HelpTipButton(title: title, text: help)
        }
    }

    @ViewBuilder
    private var modelDownloadProgressView: some View {
        if let progress = controller.modelDownloadProgress {
            ProgressView(value: progress, total: 1.0) {
                Text(controller.appState.menuTitle)
            }
            .progressViewStyle(.linear)
        } else {
            ProgressView {
                Text(controller.appState.menuTitle)
            }
            .progressViewStyle(.linear)
        }
    }

    @ViewBuilder
    private var meetingDiarizationModelDownloadProgressView: some View {
        if let progress = controller.meetingDiarizationModelDownloadProgress {
            ProgressView(value: progress, total: 1.0) {
                Text("Downloading Meeting diarization model")
            }
            .progressViewStyle(.linear)
        } else {
            ProgressView("Downloading Meeting diarization model")
        }
    }

    private func artifactStatusLabel(_ status: ModelArtifactStatus) -> some View {
        Label(
            status.isPresent ? "OK" : "Missing",
            systemImage: status.isPresent ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
        )
        .foregroundStyle(status.isPresent ? theme.green : theme.orange)
    }
}

private struct HelpTipButton: View {
    let title: String
    let text: String
    let systemImage: String
    @State private var isShowingHelp = false

    init(title: String, text: String, systemImage: String = "questionmark.circle") {
        self.title = title
        self.text = text
        self.systemImage = systemImage
    }

    var body: some View {
        Button {
            isShowingHelp.toggle()
        } label: {
            Image(systemName: systemImage)
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(title) help")
        .accessibilityHint(text)
        .onHover { isHovering in
            isShowingHelp = isHovering
        }
        .popover(isPresented: $isShowingHelp, arrowEdge: .trailing) {
            Text(text)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(width: 280, alignment: .leading)
        }
    }
}

private struct ModelMeasurementsView: View {
    @ObservedObject var controller: AppController
    @ObservedObject var history: VoiceHistoryStore
    let selectedID: String
    let selectedInstalled: Bool
    @State private var installedIDs: Set<String> = []
    @State private var costs: [String: RecognitionCosts] = [:]

    private struct InstallationSnapshot: Equatable {
        let models: [ModelManifestModel]
        let selectedID: String
        let selectedInstalled: Bool
        let downloading: Bool
    }

    var body: some View {
        let models = controller.modelManifest.pickerModels
        let snapshot = InstallationSnapshot(
            models: models, selectedID: selectedID, selectedInstalled: selectedInstalled,
            downloading: controller.isDownloadingModel
        )
        Section {
            ForEach(models) { model in
                row(model)
            }
        } header: {
            Text("Local models")
        } footer: {
            Text("Measured per minute of dictation. Stream finalization covers only the work after capture. Older sessions without a processing mode are excluded.")
        }
        .onChange(of: snapshot, initial: true) { _, snapshot in
            installedIDs = Set(
                snapshot.models.filter { model in
                    model.id == snapshot.selectedID ? snapshot.selectedInstalled : controller.isInstalledModel(model)
                }.map(\.id))
        }
        .onReceive(history.$entries) { entries in
            var result: [String: RecognitionCosts] = [:]
            for (id, rows) in Dictionary(grouping: entries, by: { $0.modelMetadata?.modelId }) {
                if let id { result[id] = RecognitionCosts(entries: rows, modelID: id) }
            }
            costs = result
        }
    }

    private func row(_ model: ModelManifestModel) -> some View {
        let selected = selectedID == model.id
        let state = ModelResidency(
            modelID: model.id, installed: selected ? selectedInstalled : installedIDs.contains(model.id),
            runtime: controller.modelRuntimeState
        )
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.displayName).fontWeight(.medium)
                HStack(spacing: 6) {
                    if state == .loading || state == .failed {
                        Image(state == .loading ? "ListikLoading" : "ListikError")
                            .resizable().scaledToFit().frame(width: 20, height: 20).accessibilityHidden(true)
                    }
                    Text(readiness(state)).font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                Text("Batch · \(cost(costs[model.id]?.batchPerMinute))")
                Text("Stream finish · \(cost(costs[model.id]?.streamFinishPerMinute))")
            }
            .font(.callout)
            .monospacedDigit()
            .foregroundStyle(.secondary)
            Button(selected ? "Selected" : "Select") {
                controller.updateSelectedModelId(model.id)
            }
            .disabled(selected || controller.isDownloadingModel || controller.dictationRuntimeState != .idle)
        }
        .padding(.vertical, 3)
    }

    private func readiness(_ state: ModelResidency) -> String {
        switch state {
        case .unavailable: "Not installed"
        case .cold: "Installed · Cold start"
        case .loading: "Loading"
        case .ready: "In memory"
        case .failed: "Load failed"
        }
    }

    private func cost(_ seconds: Double?) -> String {
        guard let seconds else { return "No measurements" }
        return "60 s → " + seconds.formatted(.number.precision(.fractionLength(1...3))) + " s"
    }
}

private struct SettingsSearchRequest: Equatable, Sendable {
    let id = UUID()
    let page: SettingsPage
}

private extension EnvironmentValues {
    @Entry var settingsSearchRequest: SettingsSearchRequest?
}

extension View {
    func voicePenCommandPalette(
        controller: AppController, selectedSection: Binding<VoicePenSettingsSection?>
    ) -> some View {
        modifier(WorkspacePaletteModifier(controller: controller, selectedSection: selectedSection))
    }
}

extension Notification.Name {
    static let voicePenOpenCommands = Notification.Name("VoicePen.openCommands")
}

private struct WorkspacePaletteModifier: ViewModifier {
    @ObservedObject var controller: AppController
    @Binding var selectedSection: VoicePenSettingsSection?
    @State private var showingPalette = false
    @State private var pending: WorkspaceCommand?
    @State private var request: SettingsSearchRequest?

    func body(content: Content) -> some View {
        content
            .environment(\.settingsSearchRequest, request)
            .onChange(of: selectedSection) { _, selected in
                if selected != .config { request = nil }
            }
            .onReceive(NotificationCenter.default.publisher(for: .voicePenOpenCommands)) { event in
                guard let owner = event.object as? AppController, owner === controller else { return }
                showingPalette = true
            }
            .sheet(isPresented: $showingPalette, onDismiss: runPendingCommand) {
                WorkspacePalette(controller: controller) { command in
                    pending = command
                    showingPalette = false
                }
            }
    }

    private func runPendingCommand() {
        guard let command = pending else { return }
        pending = nil
        switch command {
        case .quickHistory: controller.quickHistory.show()
        case .section(.config): controller.requestMainWindowNavigation(.settings)
        case .section(let section): selectedSection = section
        case .settings(let page):
            request = SettingsSearchRequest(page: page)
            selectedSection = .config
        case .selectModel(let model):
            selectedSection = .model
            controller.updateSelectedModelId(model.id)
        case .startMeeting:
            if controller.canStartMeetingRecording { controller.startMeetingRecording() }
        case .about: ListikAboutView.show()
        }
    }
}

private struct WorkspacePalette: View {
    @ObservedObject var controller: AppController
    let complete: (WorkspaceCommand?) -> Void
    @State private var query = ""
    @State private var selection = CommandSelection()
    @FocusState private var focused: Bool

    private var commands: [WorkspaceCommand] {
        WorkspaceCommand.available(
            models: controller.modelManifest.pickerModels,
            canChangeModel: controller.dictationRuntimeState == .idle && !controller.isDownloadingModel,
            canStartMeeting: controller.canStartMeetingRecording,
            modesEnabled: VoicePenConfig.modesFeatureEnabled
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search commands and settings", text: $query)
                    .font(.title3)
                    .textFieldStyle(.plain)
                    .focused($focused)
                    .onSubmit { accept() }
                    .onKeyPress(.downArrow) {
                        selection.move(1)
                        return .handled
                    }
                    .onKeyPress(.upArrow) {
                        selection.move(-1)
                        return .handled
                    }
                Button(action: cancel) {
                    Label("Close", systemImage: "xmark.circle.fill")
                }
                .keyboardShortcut(.cancelAction)
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Close (Esc)")
            }
            Divider()
            ScrollViewReader { reader in
                ScrollView {
                    if selection.matches.isEmpty {
                        ContentUnavailableView.search(text: query)
                    } else {
                        VStack(spacing: 2) {
                            ForEach(selection.matches.indices, id: \.self) { i in
                                let command = selection.matches[i]
                                Button {
                                    accept(i)
                                } label: {
                                    HStack {
                                        Text(command.title)
                                        Spacer()
                                        Text(hint(command)).foregroundStyle(.secondary)
                                    }
                                    .padding(.horizontal, 12).padding(.vertical, 9)
                                    .background(
                                        selection.index == i ? Color.accentColor.opacity(0.18) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 8)
                                    )
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(selection.index == i ? .isSelected : [])
                                .id(i)
                            }
                        }
                    }
                }
                .onChange(of: selection.index) { _, index in reader.scrollTo(index) }
                .onChange(of: query) { _, _ in reader.scrollTo(0, anchor: .top) }
            }
            Divider()
            Text("↑ ↓  Navigate      ↩  Run      Esc  Close").font(.caption).foregroundStyle(.secondary)
        }
        .padding(18)
        .frame(width: 520, height: 390)
        .onAppear { focused = true }
        .onChange(of: commands, initial: true) { _, commands in selection.filter(commands, query: query) }
        .onChange(of: query) { _, query in selection.filter(commands, query: query) }
    }

    private func hint(_ command: WorkspaceCommand) -> String {
        switch command {
        case .section(let section): String(section.navigationHelp.dropFirst(section.title.count)).trimmingCharacters(in: .whitespaces)
        case .quickHistory: "⌃⇧H"
        case .startMeeting: "⌘R"
        case .selectModel: "Models"
        default: ""
        }
    }

    private func accept(_ index: Int? = nil) {
        if let command = selection.accept(at: index) { complete(command) }
    }

    private func cancel() {
        selection.dismiss()
        complete(nil)
    }
}
