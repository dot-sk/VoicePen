import AppKit
import XCTest

@testable import VoicePen

@MainActor
final class MeetingQuietPanelTests: XCTestCase {
    private func snapshot(_ id: UUID, reason: MeetingQuietReason? = nil, elapsed: Int) -> MeetingCaptureSnapshot {
        MeetingCaptureSnapshot(
            id: id, elapsed: elapsed, limitMinutes: 120, microphone: .capturing,
            systemAudio: .capturing, prompt: reason.map { MeetingQuietPrompt(id: id, reason: $0, elapsed: elapsed) })
    }

    func testCaptureMovesWithoutDuplicateTimerOrFocusChange() throws {
        let presenter = MeetingQuietPanelController()
        let key = NSApp.keyWindow
        let live = snapshot(UUID(), elapsed: 180)
        presenter.setWindowActive(true)
        presenter.show(live)
        defer { presenter.show(nil) }
        XCTAssertFalse(presenter.panel?.isVisible == true)
        presenter.setWindowActive(false)
        let panel = try XCTUnwrap(presenter.panel)
        XCTAssertTrue(panel.isVisible)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertTrue(presenter.capture == live)
        presenter.inspect()
        XCTAssertTrue(presenter.expanded)
        presenter.setWindowActive(true)
        XCTAssertFalse(panel.isVisible)
        XCTAssertFalse(presenter.expanded)
        XCTAssertTrue(presenter.capture == live)
        XCTAssertTrue(NSApp.keyWindow === key)
        presenter.show(nil)
        presenter.setWindowActive(false)
        XCTAssertFalse(panel.isVisible)
    }

    func testPromptDoesNotActivateOrStopOnCompactClick() async throws {
        let presenter = MeetingQuietPanelController()
        var actions: [MeetingQuietPrompt.Action] = []
        presenter.onAction = { _, action in actions.append(action) }
        let key = NSApp.keyWindow
        let foreground = NSWorkspace.shared.frontmostApplication
        let id = UUID()
        presenter.show(snapshot(id, reason: .systemAudio, elapsed: 3599))
        defer { presenter.show(nil) }
        let panel = try XCTUnwrap(presenter.panel)
        XCTAssertTrue(panel.isVisible)
        XCTAssertFalse(panel.canBecomeKey)
        XCTAssertFalse(presenter.expanded)
        presenter.perform(.stop, id: id)
        XCTAssertTrue(actions.isEmpty)
        presenter.hover(true)
        XCTAssertTrue(presenter.expanded)
        presenter.show(snapshot(id, reason: .microphone, elapsed: 3600))
        XCTAssertEqual(presenter.capture?.prompt?.elapsed, 3600)
        XCTAssertEqual(presenter.capture?.prompt?.reason, .microphone)
        XCTAssertTrue(presenter.panel === panel)
        presenter.hover(false)
        let pending = presenter.collapseTask
        presenter.hover(true)
        await pending?.value
        XCTAssertTrue(presenter.expanded)
        XCTAssertTrue(NSApp.keyWindow === key)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication, foreground)
        presenter.hover(false)
        await presenter.collapseTask?.value
        XCTAssertFalse(presenter.expanded)
        XCTAssertTrue(actions.isEmpty)
        presenter.hover(true)
        presenter.perform(.keepRecording, id: id)
        XCTAssertEqual(actions, [.keepRecording])
        let next = UUID()
        presenter.show(snapshot(next, reason: .both, elapsed: 4000))
        presenter.hover(true)
        presenter.perform(.stop, id: id)
        presenter.perform(.stop, id: next)
        XCTAssertEqual(actions, [.keepRecording, .stop])
        presenter.show(nil)
        XCTAssertFalse(panel.isVisible)
    }

    func testPromptLeavesRoomForDictation() throws {
        let presenter = MeetingQuietPanelController()
        let overlay = BottomOverlayWindowController()
        overlay.show(.recording)
        defer { overlay.panel?.orderOut(nil) }
        let hud = try XCTUnwrap(overlay.panel)
        presenter.show(snapshot(UUID(), reason: .unavailable, elapsed: 1800))
        defer { presenter.show(nil) }
        let panel = try XCTUnwrap(presenter.panel)
        XCTAssertTrue(panel.isVisible && hud.isVisible)
        XCTAssertFalse(panel.frame.intersects(hud.frame))
        XCTAssertTrue(panel.isOnActiveSpace)
    }

    func testNativeMenuBindsReminderActionsToCurrentPrompt() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let controller = AppController.live(
            paths: AppPaths(applicationSupportDirectory: root, temporaryDirectory: root),
            userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml")))
        let store = controller.meetingStore
        let menu = NSMenu()
        let tray = VoicePenStatusItemController(controller: controller, menu: menu)
        store.send(.startRequested(Date()))
        defer { store.send(.cancelSucceeded) }
        for tick in 0...900 {
            let time = Double(tick)
            store.updateQuietPrompt(
                status: .init(
                    microphone: .capturing, systemAudio: .capturing,
                    microphoneLevel: 0, systemAudioLevel: 0, microphoneSampleTime: time, systemAudioSampleTime: time),
                elapsed: time, now: time)
        }
        let id = try XCTUnwrap(store.quietPrompt?.id)
        tray.menuWillOpen(menu)
        let items = menu.items.filter { $0.representedObject as? UUID == id }
        XCTAssertEqual(items.count, 2)
        XCTAssertTrue(items.allSatisfy { $0.isEnabled && !$0.title.isEmpty })
        let keep = try XCTUnwrap(items.first { $0.action == #selector(VoicePenStatusItemController.keepMeetingRecording(_:)) })
        menu.performActionForItem(at: menu.index(of: keep))
        XCTAssertNil(store.quietPrompt)
        XCTAssertEqual(controller.appState, .meetingRecording)
        let staleStop = try XCTUnwrap(items.first { $0 !== keep })
        menu.performActionForItem(at: menu.index(of: staleStop))
        XCTAssertEqual(controller.appState, .meetingRecording)
    }
}
