import AppKit
import Combine
import Foundation

@main
@MainActor
final class VoicePenAppDelegate: NSObject, NSApplicationDelegate {
    static func main() {
        if CommandLine.arguments.dropFirst().first == "--cli" {
            exit(AgentCLI.run(Array(CommandLine.arguments.dropFirst(2))))
        }
        let app = NSApplication.shared
        let delegate = VoicePenAppDelegate()
        app.delegate = delegate
        app.run()
    }

    private let controller: AppController
    private let statusItemController: VoicePenStatusItemController
    private let softwareUpdateController: SoftwareUpdateController
    private let mainWindowController: MainWindowController

    override init() {
        let testRoot = FileManager.default.temporaryDirectory.appendingPathComponent("voicepen-host-\(UUID().uuidString)")
        let controller =
            Self.isRunningTests
            ? AppController.live(
                paths: AppPaths(applicationSupportDirectory: testRoot, temporaryDirectory: testRoot),
                userConfigStore: UserConfigStore(configURL: testRoot.appendingPathComponent("config.toml")))
            : AppController.live()
        self.controller = controller
        statusItemController = VoicePenStatusItemController(controller: controller)
        softwareUpdateController = SoftwareUpdateController(startingUpdater: !Self.isRunningTests)
        mainWindowController = MainWindowController(controller: controller)

        super.init()

        if !Self.isRunningTests {
            controller.start()
        }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        configureStatusItemActions()
        configureMeetingRecordingReminderClickAction()

        MainAppMenu.install(
            controller: controller,
            openMainWindow: { [weak self] in
                self?.openVoicePenWindow()
            },
            checkForUpdates: { [weak self] in
                self?.softwareUpdateController.checkForUpdates()
            }
        )

        if !Self.isRunningTests {
            controller.quickHistory.install()
            let service = AgentService(controller: controller)
            do {
                try AgentTransport.start { request in await service.handle(request) }
            } catch {
                AppLogger.error("Local agent service unavailable")
            }
        }
        statusItemController.installStatusItemIfNeeded()
        mainWindowController.show()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where AgentLinks.open(url, controller: controller) {
            openVoicePenWindow()
            break
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows {
            openVoicePenWindow()
        }
        return true
    }

    private static var isRunningTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    private func configureStatusItemActions() {
        statusItemController.setActions(
            openMainWindow: { [weak self] in
                self?.openVoicePenWindow()
            },
            checkForUpdates: { [weak self] in
                self?.softwareUpdateController.checkForUpdates()
            }
        )
    }

    private func configureMeetingRecordingReminderClickAction() {
        controller.openMeetingWindow = { [weak self] in self?.openVoicePenWindow() }
        controller.setMeetingRecordingReminderClickAction { [weak self] in
            self?.controller.requestMainWindowNavigation(.meetings)
            self?.openVoicePenWindow()
        }
    }

    private func openVoicePenWindow() {
        mainWindowController.show()
    }
}

@MainActor
final class VoicePenStatusItemController: NSObject, NSMenuDelegate {
    private let controller: AppController
    private let menu: NSMenu
    private(set) var state: VoicePenStatusMenuModel
    private var statusItem: NSStatusItem?
    private let statusIcon = ListikStatusIcon()
    private var cancellables: Set<AnyCancellable> = []
    private var openMainWindow: () -> Void = {}
    private var checkForUpdates: () -> Void = {}

    init(controller: AppController, menu: NSMenu = NSMenu(title: "VoicePen")) {
        self.controller = controller
        self.menu = menu
        self.state = Self.makeStatusMenuModel(controller: controller)

        super.init()

        observeState()
    }

    func installStatusItemIfNeeded() {
        guard statusItem == nil else {
            return
        }

        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        self.statusItem = statusItem
        configureStatusItem(statusItem)
        updateStatusItemIcon()
    }

    func setActions(
        openMainWindow: @escaping () -> Void,
        checkForUpdates: @escaping () -> Void
    ) {
        self.openMainWindow = openMainWindow
        self.checkForUpdates = checkForUpdates
    }

    func menuWillOpen(_ menu: NSMenu) {
        refreshState()
        rebuildMenu()
    }

    private func configureStatusItem(_ statusItem: NSStatusItem) {
        menu.autoenablesItems = false
        menu.delegate = self
        statusItem.isVisible = true
        statusItem.menu = menu
    }

    private func observeState() {
        observeStateChange(controller.$appState)
        observeStateChange(controller.$dictationRuntimeState)
        observeStateChange(controller.$lastRawText)
        observeStateChange(controller.$lastFinalText)
        observeStateChange(controller.settingsStore.$hotkeyPreference)
        observeStateChange(controller.settingsStore.$transcriptionLanguage)
        observeStateChange(controller.settingsStore.$selectedModelId)
        observeStateChange(controller.historyStore.$entries)
    }

    private func observeStateChange<P: Publisher>(_ publisher: P) where P.Failure == Never {
        publisher
            .dropFirst()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.refreshState()
            }
            .store(in: &cancellables)
    }

    private func refreshState() {
        let nextState = Self.makeStatusMenuModel(controller: controller)
        guard nextState != state else {
            return
        }
        let statusChanged = nextState.status != state.status
        state = nextState
        if statusChanged { updateStatusItemIcon() }
    }

    private static func makeStatusMenuModel(controller: AppController) -> VoicePenStatusMenuModel {
        VoicePenStatusMenuModel(
            appState: controller.appState.menuStatusAppState,
            showsStartDictation: controller.canStartDictation,
            showsStopDictation: controller.isDictationRecording,
            showsCancelTranscription: controller.canCancelDictationTranscription,
            showsStartMeetingRecording: controller.canStartMeetingRecording,
            showsStopMeetingRecording: controller.appState.isMeetingCaptureActive,
            hasLatestTranscriptionText: controller.hasLatestTranscriptionText,
            pushToTalkHotkeyHint: controller.settingsStore.hotkeyPreference.menuBarHint(),
            selectedTranscriptionLanguageCode: controller.settingsStore.transcriptionLanguage,
            languageOptions: availableLanguageOptions,
            isDictationStarting: controller.isDictationStarting,
            isDictationRecording: controller.isDictationRecording,
            isDictationTranscribing: controller.isDictationTranscribing
        )
    }

    private static let availableLanguageOptions = AppSettingsStore.supportedLanguages.map {
        VoicePenMenuLanguageOption(code: $0.code, name: $0.name)
    }

    private func updateStatusItemIcon() {
        guard let button = statusItem?.button else {
            return
        }

        statusIcon.apply(state.status, to: button)
    }

    private func rebuildMenu() {
        menu.removeAllItems()

        if state.showsDictationCommands {
            if state.showsStartDictation {
                addMenuItem(title: dictationCommandTitle("Start Dictation"), action: #selector(startDictation(_:)))
            }

            if state.showsStopDictation {
                addMenuItem(title: dictationCommandTitle("Stop Dictation"), action: #selector(stopDictation(_:)))
            }

            if state.showsCancelTranscription {
                addMenuItem(title: "Cancel Transcription", action: #selector(cancelTranscription(_:)))
            }
        }

        if state.showsMeetingCommands {
            if state.showsStartMeetingRecording {
                addMenuItem(title: "Start Meeting Recording", action: #selector(startMeetingRecording(_:)))
            }

            if state.showsStopMeetingRecording {
                let elapsed = MeetingDurationFormatter.recordingText(controller.meetingElapsedTime)
                menu.addItem(withTitle: "Recording · \(elapsed)", action: nil, keyEquivalent: "").isEnabled = false
                let promptID = controller.meetingStore.quietPrompt?.id
                if let promptID {
                    addMenuItem(title: "Keep Recording", action: #selector(keepMeetingRecording(_:))).representedObject = promptID
                }
                addMenuItem(title: "Stop Meeting Recording", action: #selector(stopMeetingRecording(_:))).representedObject =
                    promptID ?? controller.meetingStore.indicator.capture?.id
                addMenuItem(title: "Cancel Meeting Recording", action: #selector(cancelMeetingRecording(_:)))
            }
        }

        menu.addItem(makeLanguageMenuItem())

        if state.hasLatestTranscriptionText {
            menu.addItem(.separator())
            addMenuItem(title: "Copy Last Dictation", action: #selector(copyLastTranscription(_:)))
            addMenuItem(title: "Insert Last Dictation", action: #selector(insertLastTranscription(_:)))
        }

        menu.addItem(.separator())
        addMenuItem(title: "Open VoicePen Window", action: #selector(openVoicePenWindow(_:)))
        addMenuItem(title: "Open Config File", action: #selector(openConfigFile(_:)))
        addMenuItem(title: "Check for Updates...", action: #selector(checkForUpdates(_:)))
        menu.addItem(.separator())
        addMenuItem(title: "Quit", action: #selector(quit(_:)))
    }

    private func makeLanguageMenuItem() -> NSMenuItem {
        let parentItem = NSMenuItem(title: "Recognition Language", action: nil, keyEquivalent: "")
        let languageMenu = NSMenu(title: "Recognition Language")
        languageMenu.autoenablesItems = false

        for language in state.languageOptions {
            let item = NSMenuItem(
                title: language.name,
                action: #selector(selectTranscriptionLanguage(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = language.code
            item.state = state.selectedTranscriptionLanguageCode == language.code ? .on : .off
            item.isEnabled = language.isEnabled
            languageMenu.addItem(item)
        }

        parentItem.submenu = languageMenu
        return parentItem
    }

    @discardableResult
    private func addMenuItem(title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        menu.addItem(item)
        return item
    }

    private func dictationCommandTitle(_ title: String) -> String {
        "\(title) (\(state.pushToTalkHotkeyHint))"
    }

    @objc private func startDictation(_ sender: NSMenuItem) {
        controller.startRecording()
    }

    @objc private func stopDictation(_ sender: NSMenuItem) {
        controller.stopRecordingAndProcess()
    }

    @objc private func cancelTranscription(_ sender: NSMenuItem) {
        controller.cancelTranscription()
    }

    @objc func startMeetingRecording(_ sender: NSMenuItem) {
        controller.startMeetingRecording(fromMenu: true)
    }

    @objc func keepMeetingRecording(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? UUID else { return }
        controller.meetingStore.respond(to: id, action: .keepRecording)
    }

    @objc private func stopMeetingRecording(_ sender: NSMenuItem) {
        if let id = sender.representedObject as? UUID {
            if id == controller.meetingStore.quietPrompt?.id {
                controller.meetingStore.respond(to: id, action: .stop)
            } else {
                controller.meetingStore.respondToIndicator(id: id, action: .stop)
            }
        } else {
            controller.stopMeetingRecording()
        }
    }

    @objc private func cancelMeetingRecording(_ sender: NSMenuItem) {
        controller.cancelMeetingRecording()
    }

    @objc private func copyLastTranscription(_ sender: NSMenuItem) {
        controller.copyLastTranscription()
    }

    @objc private func insertLastTranscription(_ sender: NSMenuItem) {
        controller.retryInsertLastTranscription()
    }

    @objc private func openVoicePenWindow(_ sender: NSMenuItem) {
        openMainWindow()
    }

    @objc private func openConfigFile(_ sender: NSMenuItem) {
        controller.openUserConfigFile()
    }

    @objc private func checkForUpdates(_ sender: NSMenuItem) {
        checkForUpdates()
    }

    @objc private func selectTranscriptionLanguage(_ sender: NSMenuItem) {
        guard let language = sender.representedObject as? String else {
            return
        }

        controller.updateTranscriptionLanguage(language)
    }

    @objc private func quit(_ sender: NSMenuItem) {
        NSApplication.shared.terminate(nil)
    }
}

private extension AppState {
    var menuStatusAppState: VoicePenMenuStatusAppState {
        switch self {
        case .starting:
            .starting
        case .ready:
            .ready
        case .meetingRecording:
            .meetingRecording
        case .meetingProcessing:
            .meetingProcessing
        case let .downloadingModel(progress):
            .downloadingModel(progress: progress)
        case let .preparingModel(message):
            .preparingModel(message)
        case .missingMicrophonePermission:
            .missingMicrophonePermission
        case .missingAccessibilityPermission:
            .missingAccessibilityPermission
        case .missingSystemAudioPermission:
            .missingSystemAudioPermission
        case .missingModel:
            .missingModel
        case let .error(message):
            .error(message)
        }
    }
}
