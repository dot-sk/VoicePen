import Foundation

enum AgentLinks {
    static func open(_ url: URL, controller: AppController) -> Bool {
        guard
            let target = resolve(
                url,
                hasMeeting: { id in controller.meetingHistoryStore?.entries.contains { $0.id == id } == true },
                hasDictation: { id in controller.historyStore.entries.contains { $0.id == id } }
            )
        else { return false }

        controller.requestMainWindowNavigation(target.destination, entryID: target.entryID)
        return true
    }

    static func resolve(
        _ url: URL,
        hasMeeting: (UUID) -> Bool,
        hasDictation: (UUID) -> Bool
    ) -> (destination: MainWindowDestination, entryID: UUID?)? {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme?.lowercased() == "voicepen",
            parts.user == nil, parts.password == nil, parts.port == nil,
            parts.query == nil, parts.fragment == nil
        else { return nil }

        let host = parts.host?.lowercased()
        let path = parts.percentEncodedPath
        if host == "settings", path == "/models" { return (.models, nil) }
        guard path.hasPrefix("/"), let id = UUID(uuidString: String(path.dropFirst())) else { return nil }
        switch host {
        case "meetings" where hasMeeting(id): return (.meetings, id)
        case "dictations" where hasDictation(id): return (.history, id)
        default: return nil
        }
    }
}
