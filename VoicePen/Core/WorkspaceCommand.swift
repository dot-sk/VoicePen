import Foundation

enum SettingsPage: String, CaseIterable {
    case general = "General"
    case microphone = "Microphone"
    case dictation = "Dictation"
    case meetings = "Meetings"
    case storage = "Storage"
    case permissions = "Permissions"
    case advanced = "Advanced"

    enum PermissionGroup: CaseIterable {
        case system
        case agents

        var terms: String {
            switch self {
            case .system:
                "Microphone System Audio Text insertion Request Accessibility App details Bundle ID Running app Refresh"
            case .agents:
                """
                Agent Access Allow local CLI and MCP access Dictionary imports Meeting recording
                Install in PATH ~/.local/bin/voicepen voicepen --help voicepen mcp stdio
                Install Skill Setup ~/.agents/skills/voicepen/SKILL.md
                """
            }
        }

        static func matches(_ query: String) -> [Self] {
            let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
            if term.isEmpty || SettingsPage.permissions.rawValue.localizedStandardContains(term) { return allCases }
            return allCases.filter { $0.terms.localizedStandardContains(term) }
        }
    }

    var terms: String {
        switch self {
        case .general: "Open VoicePen at login Launch Theme Appearance System Light Dark About"
        case .microphone: "Audio Input Microphone noise suppression RNNoise"
        case .dictation: "Push-to-talk hotkey Custom shortcut Boost microphone level during dictation"
        case .meetings: "Meeting voice leveling System Audio Source Selected apps Add Apps Meeting transcript timecodes Meeting diarization speaker labels"
        case .storage: "Save dictation recordings Save meeting recordings Storage limit Space used Open Recordings Folder"
        case .permissions: PermissionGroup.allCases.map(\.terms).joined(separator: "\n")
        case .advanced: "Config file TOML Path Status Reload Config Open Config File Diagnostics"
        }
    }

    static func matches(_ query: String) -> [Self] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return allCases.filter { term.isEmpty || $0.rawValue.localizedStandardContains(term) || $0.terms.localizedStandardContains(term) }
    }
}

enum WorkspaceCommand: Equatable {
    case quickHistory
    case section(VoicePenSettingsSection)
    case settings(SettingsPage)
    case selectModel(ModelManifestModel)
    case startMeeting
    case about

    static func available(
        models: [ModelManifestModel], canChangeModel: Bool, canStartMeeting: Bool, modesEnabled: Bool
    ) -> [Self] {
        var items: [Self] = [.quickHistory]
        if canStartMeeting { items.append(.startMeeting) }
        let groups = MainWindowSidebarSectionGroups.make(modesFeatureEnabled: modesEnabled)
        items += (groups.primary + groups.settings + groups.bottom).map(Self.section)
        items += SettingsPage.allCases.map(Self.settings)
        if canChangeModel { items += models.map(Self.selectModel) }
        items.append(.about)
        return items
    }

    var title: String {
        switch self {
        case .quickHistory: "Quick History"
        case .section(let section): section.title
        case .settings(let page): "Settings · \(page.rawValue)"
        case .selectModel(let model): "Select \(model.displayName)"
        case .startMeeting: "Record meeting"
        case .about: "About VoicePen"
        }
    }

    func matches(_ term: String) -> Bool {
        if term.isEmpty || title.localizedStandardContains(term) { return true }
        if case .settings(let page) = self { return page.terms.localizedStandardContains(term) }
        return false
    }
}

struct CommandSelection {
    private(set) var matches: [WorkspaceCommand] = []
    private(set) var index = 0

    mutating func filter(_ commands: [WorkspaceCommand], query: String) {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        matches = commands.filter { $0.matches(term) }
        index = 0
    }

    mutating func move(_ step: Int) {
        guard !matches.isEmpty else { return }
        index = (index + step + matches.count) % matches.count
    }

    mutating func accept(at selected: Int? = nil) -> WorkspaceCommand? {
        let position = selected ?? index
        guard matches.indices.contains(position) else { return nil }
        defer { dismiss() }
        return matches[position]
    }

    mutating func dismiss() {
        matches.removeAll()
        index = 0
    }
}
