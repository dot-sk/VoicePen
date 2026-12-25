import AppKit
import XCTest

@testable import VoicePen

@MainActor
final class DictationSpaceTests: XCTestCase {
    func testRecordingFollowsSpaceWithoutTakingFocusOrRevivingAfterDismissal() throws {
        let overlay = BottomOverlayWindowController()
        let keyWindow = NSApp.keyWindow
        let foreground = NSWorkspace.shared.frontmostApplication
        overlay.show(.recordingStarting)
        let panel = try XCTUnwrap(overlay.panel)
        defer { panel.orderOut(nil) }
        XCTAssertTrue(panel.isVisible && panel.isOnActiveSpace)
        XCTAssertTrue(NSApp.keyWindow === keyWindow)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication, foreground)

        overlay.update(.recording)
        overlay.updatePreview("draft")
        let frame = panel.frame
        panel.orderOut(nil)
        let workspace = NSWorkspace.shared
        workspace.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: workspace)
        XCTAssertTrue(panel.isVisible && panel.isOnActiveSpace)
        XCTAssertEqual(panel.frame, frame)
        XCTAssertEqual(overlay.viewModel.draft.provisional, "draft")
        XCTAssertTrue(NSApp.keyWindow === keyWindow)
        XCTAssertEqual(NSWorkspace.shared.frontmostApplication, foreground)

        overlay.hide(after: 0)
        panel.orderOut(nil)
        workspace.notificationCenter.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: workspace)
        XCTAssertFalse(panel.isVisible)
    }
}
