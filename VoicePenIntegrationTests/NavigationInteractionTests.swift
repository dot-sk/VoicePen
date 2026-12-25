import AppKit
import SwiftUI
import XCTest

@testable import VoicePen

@MainActor
final class NavigationInteractionTests: XCTestCase {
    func testAppMenuOpensSettingsWithVisibleAndClosedWindow() throws {
        let menu = try XCTUnwrap(NSApp.mainMenu?.items.first?.submenu)
        let about = try XCTUnwrap(menu.items.first { $0.action == NSSelectorFromString("openAbout:") })
        menu.performActionForItem(at: menu.index(of: about))
        let info = try XCTUnwrap(NSApp.windows.first { $0.identifier?.rawValue == "VoicePenAbout" })
        XCTAssertTrue(info.isVisible)
        info.close()
        let command = try XCTUnwrap(menu.items.first { $0.keyEquivalent == "," && $0.keyEquivalentModifierMask == .command })
        let window = try XCTUnwrap(NSApp.windows.first { $0.contentViewController is NSHostingController<VoicePenMainWindow> })
        let host = try XCTUnwrap(window.contentViewController as? NSHostingController<VoicePenMainWindow>)
        let controller = host.rootView.controller
        for close in [false, true] {
            controller.requestMainWindowNavigation(.meetings)
            if close { window.close() }
            XCTAssertEqual(window.isVisible, !close)
            menu.performActionForItem(at: menu.index(of: command))
            XCTAssertTrue(window.isVisible)
            XCTAssertEqual(controller.mainWindowNavigationRequest?.destination, .settings)
        }
    }

    func testDisabledSavingStillMeasuresFilesAndAllowsEditingLimitAfterFailure() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(applicationSupportDirectory: root, temporaryDirectory: root)
        let controller = AppController.live(paths: paths, userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml")))
        try paths.createRequiredDirectories()
        let settings = controller.settingsStore
        try settings.load(defaultModelId: controller.selectedModel.id)
        XCTAssertFalse(settings.saveDictationAudioEnabled)
        XCTAssertFalse(settings.saveMeetingAudioEnabled)
        let file = paths.savedMeetingAudioDirectory.appendingPathComponent("voice.wav")
        try Data(count: 2048).write(to: file)
        let measured = await controller.savedAudioUsage()
        XCTAssertEqual(measured, ByteCountFormatter.string(fromByteCount: 2048, countStyle: .binary))
        try FileManager.default.removeItem(at: paths.savedDictationAudioDirectory)
        try Data().write(to: paths.savedDictationAudioDirectory)
        let unavailable = await controller.savedAudioUsage()
        XCTAssertNil(unavailable)
        controller.updateSavedAudioStorageLimitGB(7)
        try settings.load(defaultModelId: controller.selectedModel.id)
        XCTAssertEqual(settings.savedAudioStorageLimitGB, 7)
        XCTAssertEqual(try Data(contentsOf: file).count, 2048)
    }

    func testCommandPaletteMenuShortcutOpensAndDismissesWithoutChangingDestination() async throws {
        let menu = try XCTUnwrap(NSApp.mainMenu)
        let item = try XCTUnwrap(
            menu.items.compactMap(\.submenu).flatMap(\.items).first {
                $0.keyEquivalent == "k" && $0.keyEquivalentModifierMask == .command
            })
        let window = try XCTUnwrap(NSApp.windows.first { $0.contentViewController is NSHostingController<VoicePenMainWindow> })
        let host = try XCTUnwrap(window.contentViewController as? NSHostingController<VoicePenMainWindow>)
        window.makeKeyAndOrderFront(nil)
        let request = host.rootView.controller.mainWindowNavigationRequest
        let parent = try XCTUnwrap(item.menu)
        let presented = expectation(forNotification: NSWindow.willBeginSheetNotification, object: window)
        parent.performActionForItem(at: parent.index(of: item))
        await fulfillment(of: [presented], timeout: 5)
        let sheet = try XCTUnwrap(window.attachedSheet)
        let dismissed = expectation(forNotification: NSWindow.didEndSheetNotification, object: window)
        sheet.cancelOperation(nil)
        await fulfillment(of: [dismissed], timeout: 5)
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(host.rootView.controller.mainWindowNavigationRequest, request)
    }

    func testPreferenceSearchRetainsEditsAcrossGroupsAndReloads() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(applicationSupportDirectory: root, temporaryDirectory: root)
        try paths.createRequiredDirectories()
        let controller = AppController.live(paths: paths, userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml")))
        let settings = controller.settingsStore
        try settings.load(defaultModelId: controller.selectedModel.id)
        let panel = NSPanel(
            contentRect: CGRect(x: -4000, y: -4000, width: 830, height: 560),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        defer { panel.orderOut(nil) }
        let host = NSHostingView(rootView: ConfigSettingsView(controller: controller, settingsStore: settings))
        panel.contentView = host
        panel.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        let search = try XCTUnwrap(controls(in: host, of: NSTextField.self).first(where: { $0.isEditable }))
        let boost = !settings.boostDictationInputGain
        let leveling = !settings.meetingVoiceLevelingEnabled
        for query in ["boost", "leveling", "storage", "config", "missing-control", ""] {
            search.stringValue = query
            NotificationCenter.default.post(name: NSControl.textDidChangeNotification, object: search)
            await nextRunLoop()
            host.layoutSubtreeIfNeeded()
            switch query {
            case "boost":
                let toggle = try XCTUnwrap(controls(in: host, of: NSSwitch.self).first)
                toggle.state = boost ? .on : .off
                XCTAssertTrue(toggle.sendAction(toggle.action, to: toggle.target))
                XCTAssertEqual(settings.boostDictationInputGain, boost)
            case "leveling":
                controller.updateMeetingVoiceLevelingEnabled(leveling)
            case "storage":
                controller.updateSavedAudioStorageLimitGB(8)
            case "config":
                try Data("[invalid".utf8).write(to: controller.userConfigURL)
                XCTAssertFalse(controller.reloadUserConfig().diagnosticNotes.isEmpty)
                try Data().write(to: controller.userConfigURL)
                XCTAssertTrue(controller.reloadUserConfig().diagnosticNotes.isEmpty)
            case "missing-control":
                XCTAssertTrue(controls(in: host, of: NSSwitch.self).isEmpty)
            default:
                XCTAssertFalse(controls(in: host, of: NSSwitch.self).isEmpty)
            }
        }
        try settings.load(defaultModelId: controller.selectedModel.id)
        XCTAssertEqual(settings.boostDictationInputGain, boost)
        XCTAssertEqual(settings.meetingVoiceLevelingEnabled, leveling)
        XCTAssertEqual(settings.savedAudioStorageLimitGB, 8)
    }

    func testModelDetailsRetainWhisperAndItsActionsDuringError() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(applicationSupportDirectory: root, temporaryDirectory: root)
        try paths.createRequiredDirectories()
        let manifest = try LocalModelManifestStore().loadManifest()
        let controller = AppController.live(paths: paths, modelManifest: manifest, userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml")))
        let settings = controller.settingsStore
        let whisper = try XCTUnwrap(manifest.pickerModels.first { $0.backendKind == .whisperCpp })
        try settings.load(defaultModelId: whisper.id)
        controller.appState = .error("Synthetic model issue")
        let initial = ModelSettingsView(controller: controller, settingsStore: settings)
        XCTAssertFalse(initial.showsDetails)
        for expanded in [false, true, false] {
            let view = ModelSettingsView(controller: controller, settingsStore: settings, showsDetails: expanded)
            let host = NSHostingView(rootView: view)
            host.frame = CGRect(x: 0, y: 0, width: 830, height: 560)
            host.layoutSubtreeIfNeeded()
            XCTAssertEqual(controller.selectedModel.id, whisper.id)
            XCTAssertEqual(controller.appState, .error("Synthetic model issue"))
            XCTAssertNotNil(controller.selectedModel.remoteFile)
            XCTAssertTrue(controller.modelDiagnosticsText.contains(whisper.id))
        }
    }

    private func controls<T: NSControl>(in view: NSView, of type: T.Type) -> [T] {
        if let control = view as? T { return [control] }
        return view.subviews.flatMap { controls(in: $0, of: type) }
    }

    private func nextRunLoop() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async { continuation.resume() }
        }
    }
}
