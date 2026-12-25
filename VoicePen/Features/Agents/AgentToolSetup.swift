import Combine
import Foundation

@MainActor
final class AgentToolSetup: ObservableObject {
    @Published private(set) var cli: AgentToolStatus?
    @Published private(set) var skill: AgentToolStatus?

    private let launcher: AgentLauncher
    private let shell: String?
    private var cliTask: Task<Void, Never>?
    private var skillTask: Task<Void, Never>?

    var pathCommand: String? {
        guard cli == .installed, !launcher.isDirectoryOnPath else { return nil }
        return shell?.hasSuffix("/fish") == true ? #"set -gx PATH "$HOME/.local/bin" $PATH"# : #"export PATH="$HOME/.local/bin:$PATH""#
    }

    init(
        home: URL = FileManager.default.homeDirectoryForCurrentUser,
        executable: URL? = Bundle.main.executableURL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) {
        launcher = AgentLauncher(home: home, executable: executable, path: environment["PATH"] ?? "")
        shell = environment["SHELL"]
    }

    func refresh() async {
        let command = checkCLI()
        let instructions = checkSkill()
        await command.value
        await instructions.value
    }

    @discardableResult
    func installCLI() -> Task<Void, Never>? {
        guard cliTask == nil, cli != .installed else { return nil }
        cli = nil
        return checkCLI(install: true)
    }

    @discardableResult
    func installSkill() -> Task<Void, Never>? {
        guard skillTask == nil, skill != .installed else { return nil }
        skill = nil
        return checkSkill(install: true)
    }

    private func checkCLI(install: Bool = false) -> Task<Void, Never> {
        if let cliTask { return cliTask }
        let task = Task {
            cli = await Task.detached(priority: .userInitiated) { [launcher] in
                install ? launcher.install() : launcher.status()
            }.value
            cliTask = nil
        }
        cliTask = task
        return task
    }

    private func checkSkill(install: Bool = false) -> Task<Void, Never> {
        if let skillTask { return skillTask }
        let task = Task {
            skill = await Task.detached(priority: .userInitiated) { [home = launcher.home] in
                install ? AgentSkill.installShared(home: home) : AgentSkill.sharedStatus(home: home)
            }.value
            skillTask = nil
        }
        skillTask = task
        return task
    }
}
