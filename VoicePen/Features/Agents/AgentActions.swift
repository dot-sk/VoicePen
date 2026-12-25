import AppKit
import Darwin
import Foundation

extension AppController {
    func updateAgentAccessEnabled(_ enabled: Bool) throws {
        try settingsStore.updateAgentAccessEnabled(enabled)
    }

    func updateAgentDictionaryWriteEnabled(_ enabled: Bool) throws {
        try settingsStore.updateAgentDictionaryWriteEnabled(enabled)
    }

    func updateAgentRecordingEnabled(_ enabled: Bool) throws {
        try settingsStore.updateAgentRecordingEnabled(enabled)
    }
}

@MainActor
final class AgentActions {
    private let controller: AppController
    private let prompts: UserPromptPresenter
    private var isHandlingRequest = false

    init(controller: AppController, prompts: UserPromptPresenter = NSAlertUserPromptPresenter()) {
        self.controller = controller
        self.prompts = prompts
    }

    func handle(_ request: AgentRequest) async -> AgentResponse {
        guard controller.settingsStore.agentAccessEnabled else { return .failure("access_denied") }
        guard !isHandlingRequest else { return .failure("busy") }
        isHandlingRequest = true
        defer { isHandlingRequest = false }

        switch request.operation {
        case "dictionary.list":
            guard request.arguments.isEmpty else { return .failure("invalid_request") }
            return .success(["items": controller.dictionaryStore.entries])
        case "dictionary.preview", "dictionary.import":
            guard request.arguments.count == 1, let path = request.arguments["path"],
                path.hasPrefix("/"), !path.utf8.contains(0), path.lowercased().hasSuffix(".csv")
            else { return .failure("invalid_request") }
            return await dictionary(path: path, importing: request.operation == "dictionary.import")
        case "recording.start", "recording.stop":
            guard request.arguments.isEmpty else { return .failure("invalid_request") }
            return await recording(start: request.operation == "recording.start")
        default:
            return .failure("invalid_request")
        }
    }

    private func dictionary(path: String, importing: Bool) async -> AgentResponse {
        let settings = controller.settingsStore
        guard !importing || settings.agentDictionaryWriteEnabled else { return .failure("access_denied") }
        let current = controller.dictionaryStore.entries
        let history = controller.historyStore.entries
        let preview: DictionaryImportPreview
        do {
            preview = try await Task.detached(priority: .userInitiated) {
                let pending = try Self.readCSV(path)
                // A read-only simulation must not increment usage counters.
                return try DictionaryImportPreviewBuilder(exampleLimit: 0).build(
                    currentEntries: current, pendingEntries: pending, historyEntries: history, limit: HistoryReviewLimit.defaultValue.rawValue
                )
            }.value
        } catch {
            return .failure("invalid_csv")
        }
        guard settings.agentAccessEnabled, !importing || settings.agentDictionaryWriteEnabled else { return .failure("access_denied") }
        guard current == controller.dictionaryStore.entries else { return .failure("busy") }
        let impact = [
            "importedEntryCount": preview.importedEntryCount,
            "postImportEntryCount": preview.postImportEntries.count,
            "affectedEntryCount": preview.affectedEntryCount
        ]
        guard importing else { return .success(impact) }

        let sample = preview.importedEntries.prefix(3).map { String($0.canonical.prefix(40)) }.joined(separator: ", ")
        guard
            confirm(
                "Import \(preview.importedEntryCount) terms from a local agent?",
                details: "This can replace existing variants. \(preview.affectedEntryCount) recent dictations would change if replayed.\n\n\(sample)",
                action: "Import"
            )
        else { return .failure("cancelled") }
        guard settings.agentAccessEnabled, settings.agentDictionaryWriteEnabled else { return .failure("access_denied") }
        guard current == controller.dictionaryStore.entries else { return .failure("busy") }
        do {
            try controller.confirmDictionaryImportPreview(preview)
            return .success(impact)
        } catch {
            return .failure("internal_error")
        }
    }

    private nonisolated static func readCSV(_ path: String) throws -> [TermEntry] {
        let url = URL(fileURLWithPath: path)
        guard try url.resourceValues(forKeys: [.volumeIsLocalKey]).volumeIsLocal == true else {
            throw DictionaryCSVImporterError.unableToOpenFile
        }
        let descriptor = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { throw DictionaryCSVImporterError.unableToOpenFile }
        let file = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        defer { try? file.close() }
        var info = stat()
        let limit = 512 * 1024
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
            info.st_size > 0, info.st_size <= limit,
            let data = try file.read(upToCount: limit + 1), data.count == info.st_size,
            let text = String(data: data, encoding: .utf8)
        else { throw DictionaryCSVImporterError.readFailed }
        return try DictionaryCSVImporter.parse(text)
    }

    private func recording(start: Bool) async -> AgentResponse {
        let settings = controller.settingsStore
        guard settings.agentRecordingEnabled else { return .failure("access_denied") }
        let startedAt = controller.meetingStore.state.startedAt
        guard start ? controller.canStartMeetingRecording : controller.appState == .meetingRecording else {
            return .failure("invalid_state")
        }
        guard
            confirm(
                start ? "Allow a local agent to start recording?" : "Allow a local agent to stop recording?",
                details: start
                    ? "VoicePen will record microphone and system audio using your meeting settings."
                    : "VoicePen will finish the current meeting and process the recording.",
                action: start ? "Start Recording" : "Stop Recording"
            )
        else { return .failure("cancelled") }
        guard settings.agentAccessEnabled, settings.agentRecordingEnabled else { return .failure("access_denied") }
        if start {
            guard controller.canStartMeetingRecording else { return .failure("invalid_state") }
            let task = controller.meetingStore.start { [controller] in
                settings.agentAccessEnabled && settings.agentRecordingEnabled && controller.canStartMeetingRecording
            }
            await task?.value
            guard settings.agentAccessEnabled, settings.agentRecordingEnabled else { return .failure("access_denied") }
            guard task != nil else { return .failure("unavailable") }
            guard controller.appState == .meetingRecording else { return .failure("unavailable") }
            return .success(["state": "recording"])
        }
        guard controller.meetingStore.state.startedAt == startedAt, controller.stopMeetingRecording() != nil else {
            return .failure("invalid_state")
        }
        return .success(["state": "processing"])
    }

    private func confirm(_ title: String, details: String, action: String) -> Bool {
        prompts.showAlert(
            messageText: title, informativeText: details, style: .warning,
            buttons: ["Cancel", action], activateBeforeShowing: true
        ) == .alertSecondButtonReturn
    }
}
