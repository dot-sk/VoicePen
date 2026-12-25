import Foundation
import SwiftUI
import XCTest

@testable import VoicePen

@MainActor
final class VoicePenStatusItemControllerTests: XCTestCase {
    func testMenuRecordingCanBeDeferredAndResumedAfterRelaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("meeting-host-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let fixture = HostedMeetingFixture(root: root)
        func launch() -> AppController {
            let controller = AppController.live(
                paths: AppPaths(applicationSupportDirectory: root, temporaryDirectory: root),
                modelManifest: .fallback, userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml")),
                permissions: fixture, userPrompts: fixture, dictationRecorder: HostedDictationRecorder(),
                meetingRecorder: fixture, meetingTranscriber: HostedMeetingASR())
            controller.updateMeetingVoiceLevelingEnabled(false)
            controller.refreshPermissionState()
            return controller
        }
        let id: UUID
        do {
            let controller = launch()
            let menu = NSMenu()
            let tray = VoicePenStatusItemController(controller: controller, menu: menu)
            tray.menuWillOpen(menu)
            let index = try XCTUnwrap(menu.items.firstIndex { $0.action == #selector(VoicePenStatusItemController.startMeetingRecording(_:)) })
            XCTAssertTrue(menu.items[index].isEnabled)
            XCTAssertFalse(menu.items[index].title.isEmpty)
            menu.performActionForItem(at: index)
            await fulfillment(of: [fixture.started], timeout: 5)
            let stop = try XCTUnwrap(controller.stopMeetingRecording())
            await stop.value
            let entry = try XCTUnwrap(controller.meetingHistoryStore?.entries.first)
            id = entry.id
            XCTAssertTrue(fixture.offeredModel == controller.selectedModel.displayName)
            XCTAssertFalse(controller.isDownloadingModel)
            XCTAssertTrue(entry.recoveryAudio?.isAvailableForRetry() == true)
            fixture.openEntry = true
            var opened = false
            controller.openMeetingWindow = { opened = true }
            controller.retryMeetingProcessing(entry)
            XCTAssertTrue(opened)
            XCTAssertEqual(controller.mainWindowNavigationRequest?.meetingID, id)
        }
        let controller = launch()
        let history = try XCTUnwrap(controller.meetingHistoryStore)
        try history.load()
        let entry = try XCTUnwrap(history.entries.first)
        XCTAssertEqual(entry.id, id)
        let view = NSHostingController(rootView: MeetingsView(controller: controller, meetingHistoryStore: history))
        _ = view.view
        let model = controller.selectedModel
        let directory = controller.userModelDirectory
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data([1]).write(to: directory.appendingPathComponent(model.localArtifactFileName))
        for companion in model.requiredCompanionArtifacts {
            let folder = directory.appendingPathComponent(companion.localPath)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Data([1]).write(to: folder.appendingPathComponent("metadata.json"))
        }
        try Data([1]).write(to: directory.appendingPathComponent(".voicepen-download-complete"))
        controller.refreshPermissionState()
        XCTAssertTrue(controller.isModelInstalled)
        let retry = try XCTUnwrap(controller.retryMeetingProcessing(entry))
        await retry.value
        XCTAssertEqual(history.entries.map(\.id), [id])
        XCTAssertEqual(history.entries.first?.status, .completed)
        XCTAssertFalse(history.entries.first?.transcriptText.isEmpty ?? true)
    }

    func testSnapshotReturnsToReadyWithoutOpeningMenu() async {
        await withStatusItemController { controller, statusItem in
            let readyState = statusItem.state

            for _ in 0..<3 {
                controller.appState = .preparingModel("test")
                let processingState = VoicePenStatusItemController(controller: controller).state
                await finishPendingStatusUpdates()
                XCTAssertEqual(statusItem.state, processingState)

                controller.appState = .ready
                await finishPendingStatusUpdates()
                XCTAssertEqual(statusItem.state, readyState)
            }
        }
    }

    func testSnapshotReflectsWarningAndMeetingStatesWithoutOpeningMenu() async {
        await withStatusItemController { controller, statusItem in
            let finalStates: [AppState] = [
                .error("test"), .missingModel, .meetingRecording, .meetingProcessing
            ]

            for finalState in finalStates {
                controller.appState = .preparingModel("test")
                await finishPendingStatusUpdates()

                controller.appState = finalState
                let expectedState = VoicePenStatusItemController(controller: controller).state
                await finishPendingStatusUpdates()
                XCTAssertEqual(statusItem.state, expectedState)
            }
        }
    }

    func testRapidChangesRefreshToLatestCommittedSnapshot() async {
        await withStatusItemController { controller, statusItem in
            controller.appState = .preparingModel("test")
            controller.appState = .meetingRecording
            controller.appState = .meetingProcessing
            controller.appState = .ready
            controller.lastFinalText = "Dictation result"
            let expectedState = VoicePenStatusItemController(controller: controller).state

            await finishPendingStatusUpdates()

            XCTAssertEqual(statusItem.state, expectedState)
            XCTAssertTrue(statusItem.state.showsStartDictation)
            XCTAssertTrue(statusItem.state.hasLatestTranscriptionText)
        }
    }

    func testMenuSamplesElapsedTimeOnlyDuringRecording() async {
        await withStatusItemController { controller, _ in
            let menu = NSMenu()
            let tray = VoicePenStatusItemController(controller: controller, menu: menu)
            controller.appState = .meetingRecording
            for (elapsed, label) in [(65.0, "01:05"), (3_723.0, "1:02:03")] {
                controller.meetingElapsedTime = elapsed
                tray.menuWillOpen(menu)
                XCTAssertTrue(menu.items.contains { !$0.isEnabled && $0.title.contains(label) })
            }
            for state in [AppState.meetingProcessing, .ready] {
                controller.appState = state
                tray.menuWillOpen(menu)
                XCTAssertFalse(menu.items.contains { $0.title.contains("1:02:03") })
            }
        }
    }

    private func withStatusItemController(
        _ body: @MainActor (AppController, VoicePenStatusItemController) async -> Void
    ) async {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("voicepen-status-item-tests-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }

        let controller = AppController.live(
            paths: AppPaths(applicationSupportDirectory: root, temporaryDirectory: root),
            userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml"))
        )
        controller.appState = .ready
        let statusItem = VoicePenStatusItemController(controller: controller)

        await body(controller, statusItem)
    }

    private func finishPendingStatusUpdates() async {
        await withCheckedContinuation { continuation in
            DispatchQueue.main.async {
                continuation.resume()
            }
        }
    }
}

@MainActor
private final class HostedMeetingFixture: MeetingRecordingClient, UserPromptPresenter, PermissionsClient {
    let root: URL
    let started = XCTestExpectation(description: "Synthetic microphone started")
    var openEntry = false
    var offeredModel: String?
    var microphonePermissionStatus: MicrophonePermissionStatus { .authorized }
    var hasAccessibilityPermission: Bool { true }
    var hasSystemAudioRecordingPermission: Bool { true }
    var sourceStatus: MeetingSourceStatus { .idle }

    init(root: URL) { self.root = root }
    func requestAccessibilityPermission() {}
    func requestMicrophonePermission() async -> Bool { true }
    func requestSystemAudioRecordingPermission() {}
    func start() async throws { started.fulfill() }
    func cancel() async throws {}

    func stop() async throws -> MeetingRecordingResult {
        let file = root.appendingPathComponent("input.wav")
        let samples = (0..<32_000).map { Float(sin(Double($0) * 0.1) * 0.25) }
        let duration = try AVFoundationMeetingAudioFileIO().writeMonoSamples(samples, to: file)
        return MeetingRecordingResult(
            startedAt: Date().addingTimeInterval(-duration), endedAt: Date(),
            chunks: [MeetingAudioChunk(url: file, source: .microphone, startOffset: 0, duration: duration)],
            sourceFlags: MeetingSourceFlags(microphoneCaptured: true), errorMessage: nil)
    }

    func showAlert(
        messageText: String, informativeText: String, style: NSAlert.Style,
        buttons: [String], activateBeforeShowing: Bool
    ) -> NSApplication.ModalResponse {
        if buttons.count == 2 { return .alertFirstButtonReturn }
        let name = ModelManifest.fallback.recommendedModel.displayName
        if informativeText.contains(name) { offeredModel = name }
        XCTAssertEqual(buttons.count, 3)
        XCTAssertTrue(buttons.allSatisfy { !$0.isEmpty })
        return openEntry ? .alertThirdButtonReturn : .alertSecondButtonReturn
    }
}

private nonisolated final class HostedDictationRecorder: AudioRecordingClient {
    func currentLevel() -> Double? { nil }
    nonisolated func startRecording() async throws {
        XCTFail("Meeting recovery must not start dictation")
    }

    nonisolated func stopRecording() async throws -> RecordingResult? { nil }
}

private final class HostedMeetingASR: TranscriptionClient {
    nonisolated func transcribe(_ request: TranscriptionRequest) async throws -> TranscriptionClientResult {
        TranscriptionClientResult(text: "Synthetic meeting")
    }
}
