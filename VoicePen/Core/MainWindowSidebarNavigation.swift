import Foundation

enum VoicePenSettingsSection: String, CaseIterable, Identifiable, Hashable, Sendable {
    case general
    case model
    case modes
    case config
    case dictionary
    case meetings
    case history

    var id: String { rawValue }

    var title: String {
        switch self {
        case .general:
            return "Activity"
        case .model:
            return "Models"
        case .modes:
            return "Modes"
        case .config:
            return "Settings"
        case .dictionary:
            return "Dictionary"
        case .meetings:
            return "Meetings"
        case .history:
            return "Dictations"
        }
    }

    var navigationHelp: String {
        if self == .config { return "\(title) (⌘,)" }
        guard let index = MainWindowSidebarNavigation.shortcuts.firstIndex(where: { $0.section == self }) else { return title }
        return "\(title) (⌘\(index + 1))"
    }
}

struct MainWindowSidebarSectionGroups: Equatable, Sendable {
    let primary: [VoicePenSettingsSection]
    let settings: [VoicePenSettingsSection]
    let bottom: [VoicePenSettingsSection]

    func restoring(_ previous: VoicePenSettingsSection?) -> VoicePenSettingsSection {
        guard let previous, (primary + settings + bottom).contains(previous) else { return .general }
        return previous
    }

    static func make(modesFeatureEnabled: Bool) -> MainWindowSidebarSectionGroups {
        var settings: [VoicePenSettingsSection] = [
            .dictionary,
            .model
        ]
        if modesFeatureEnabled {
            settings.append(.modes)
        }

        return MainWindowSidebarSectionGroups(
            primary: [.meetings, .history, .general],
            settings: settings,
            bottom: [.config]
        )
    }
}

enum MainWindowSidebarNavigation {
    static func meetingStatusImage(
        for section: VoicePenSettingsSection,
        showsMeetingRecordingPanel: Bool,
        meetingRecordingSystemImage: String
    ) -> String? {
        section == .meetings && showsMeetingRecordingPanel ? meetingRecordingSystemImage : nil
    }

    static let shortcuts: [(section: VoicePenSettingsSection, codes: [UInt16])] = [
        (.general, [18, 83]), (.meetings, [19, 84]), (.history, [20, 85])
    ]

    static func sectionForKeyboardShortcut(keyCode: UInt16) -> VoicePenSettingsSection? {
        shortcuts.first { $0.codes.contains(keyCode) }?.section
    }
}
