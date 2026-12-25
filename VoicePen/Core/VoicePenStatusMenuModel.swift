enum VoicePenMenuStatusAppState: Equatable {
    case starting
    case ready
    case meetingRecording
    case meetingProcessing
    case downloadingModel(progress: Double?)
    case preparingModel(String)
    case missingMicrophonePermission
    case missingAccessibilityPermission
    case missingSystemAudioPermission
    case missingModel
    case error(String)
}

enum VoicePenStatusMenuAction: Equatable {
    case dictationStart(hint: String)
    case dictationStop
    case dictationCancel
    case meetingStart
    case meetingStop
    case meetingCancel
    case recognitionLanguage
    case copyLastTranscription
    case insertLastTranscription
    case openVoicePenWindow
    case openConfigFile
    case checkForUpdates
    case quit
    case separator
}

struct VoicePenStatusMenuModel: Equatable {
    let showsStartDictation: Bool
    let showsStopDictation: Bool
    let showsCancelTranscription: Bool
    let showsStartMeetingRecording: Bool
    let showsStopMeetingRecording: Bool
    let hasLatestTranscriptionText: Bool
    let pushToTalkHotkeyHint: String
    let selectedTranscriptionLanguageCode: String
    let languageOptions: [VoicePenMenuLanguageOption]

    enum Status: Equatable {
        case idle, dictating, processing, needsAttention, recordingMeeting
    }

    let status: Status

    init(
        appState: VoicePenMenuStatusAppState,
        showsStartDictation: Bool,
        showsStopDictation: Bool,
        showsCancelTranscription: Bool,
        showsStartMeetingRecording: Bool,
        showsStopMeetingRecording: Bool,
        hasLatestTranscriptionText: Bool,
        pushToTalkHotkeyHint: String,
        selectedTranscriptionLanguageCode: String,
        languageOptions: [VoicePenMenuLanguageOption],
        isDictationStarting: Bool,
        isDictationRecording: Bool,
        isDictationTranscribing: Bool
    ) {
        self.showsStartDictation = showsStartDictation
        self.showsStopDictation = showsStopDictation
        self.showsCancelTranscription = showsCancelTranscription
        self.showsStartMeetingRecording = showsStartMeetingRecording
        self.showsStopMeetingRecording = showsStopMeetingRecording
        self.hasLatestTranscriptionText = hasLatestTranscriptionText
        self.pushToTalkHotkeyHint = pushToTalkHotkeyHint
        self.selectedTranscriptionLanguageCode = selectedTranscriptionLanguageCode
        self.languageOptions = languageOptions

        switch appState {
        case .meetingRecording:
            status = .recordingMeeting
        case _ where isDictationStarting || isDictationRecording:
            status = .dictating
        case _ where isDictationTranscribing:
            status = .processing
        case .starting, .ready:
            status = .idle
        case .meetingProcessing, .downloadingModel, .preparingModel:
            status = .processing
        case .missingMicrophonePermission, .missingAccessibilityPermission,
            .missingSystemAudioPermission, .missingModel, .error:
            status = .needsAttention
        }
    }

    var showsDictationCommands: Bool {
        showsStartDictation || showsStopDictation || showsCancelTranscription
    }

    var showsMeetingCommands: Bool {
        showsStartMeetingRecording || showsStopMeetingRecording
    }

    var menuActions: [VoicePenStatusMenuAction] {
        var items: [VoicePenStatusMenuAction] = []

        if showsDictationCommands {
            if showsStartDictation {
                items.append(.dictationStart(hint: pushToTalkHotkeyHint))
            }
            if showsStopDictation {
                items.append(.dictationStop)
            }
            if showsCancelTranscription {
                items.append(.dictationCancel)
            }
            items.append(.separator)
        }

        if showsMeetingCommands {
            if showsStartMeetingRecording {
                items.append(.meetingStart)
            }
            if showsStopMeetingRecording {
                items.append(.meetingStop)
                items.append(.meetingCancel)
            }
            items.append(.separator)
        }

        items.append(.recognitionLanguage)

        if hasLatestTranscriptionText {
            items.append(.separator)
            items.append(.copyLastTranscription)
            items.append(.insertLastTranscription)
        }

        items.append(.separator)
        items.append(.openVoicePenWindow)
        items.append(.openConfigFile)
        items.append(.checkForUpdates)
        items.append(.separator)
        items.append(.quit)

        return items
    }
}

nonisolated struct VoicePenMenuLanguageOption: Equatable, Sendable {
    let code: String
    let name: String
    let isEnabled: Bool

    init(code: String, name: String, isEnabled: Bool = true) {
        self.code = code
        self.name = name
        self.isEnabled = isEnabled
    }
}
