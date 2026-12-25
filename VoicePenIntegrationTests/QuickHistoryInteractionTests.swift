import AppKit
import XCTest

@testable import VoicePen

@MainActor
final class QuickHistoryInteractionTests: XCTestCase {
    func testRecallAndEscapePreserveTheOriginalWindowAndClipboard() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(applicationSupportDirectory: root, temporaryDirectory: root)
        try paths.createRequiredDirectories()
        let controller = AppController.live(paths: paths, userConfigStore: UserConfigStore(configURL: root.appendingPathComponent("config.toml")))
        let field = NSTextField(string: "original")
        let original = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 240, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
        original.isReleasedWhenClosed = false
        defer { original.close() }
        original.contentView = field
        original.makeKeyAndOrderFront(nil)
        original.makeFirstResponder(field)
        let clipboardVersion = NSPasteboard.general.changeCount
        let history = controller.quickHistory
        history.show()
        let panel = try XCTUnwrap(history.panel)
        defer { panel.orderOut(nil) }
        XCTAssertTrue(panel.isVisible)
        XCTAssertTrue(panel.styleMask.contains(.nonactivatingPanel))
        let escape = try XCTUnwrap(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [],
                timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: "\u{1B}",
                charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        panel.sendEvent(escape)
        XCTAssertNil(history.panel)
        XCTAssertFalse(panel.isVisible)
        XCTAssertEqual(field.stringValue, "original")
        XCTAssertEqual(NSPasteboard.general.changeCount, clipboardVersion)
    }
}
