import AppKit
import SwiftUI

@MainActor
final class BottomOverlayWindowController: NSObject, OverlayPresenter {
    private var anchor = RecordingDisplayAnchor()
    private var panel: NSPanel?
    private var hostingController: NSHostingController<VoicePenOverlayView>?
    private let viewModel: OverlayViewModel
    private var fadingOut = false
    var onCancelTranscription: (() -> Void)? {
        get { viewModel.onCancelTranscription }
        set { viewModel.onCancelTranscription = newValue }
    }

    init(recordingLevelProvider: @escaping @Sendable () -> Double? = { nil }) {
        viewModel = OverlayViewModel(recordingLevelProvider: recordingLevelProvider)
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    func show(_ state: OverlayState) {
        update(state)
    }

    func update(_ state: OverlayState) {
        let shouldAnimateIn = fadingOut || panel?.isVisible != true || panel?.alphaValue == 0

        ensurePanel(size: OverlayState.panelSize)

        fadingOut = false
        viewModel.apply(state)
        positionPanel()
        panel?.ignoresMouseEvents = !state.isInteractive

        guard shouldAnimateIn else { return }

        panel?.alphaValue = 0
        panel?.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.12
            panel?.animator().alphaValue = 1
        }
    }

    func updatePreview(_ text: String) {
        viewModel.updatePreview(text)
    }

    func hide(after delay: TimeInterval) {
        anchor = RecordingDisplayAnchor()
        let token = viewModel.beginHide()

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.viewModel.hideToken == token else { return }
            guard let panel = self.panel else { return }

            self.fadingOut = true
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                panel.animator().alphaValue = 0
            } completionHandler: {
                MainActor.assumeIsolated {
                    guard self.viewModel.completeHide(token) else { return }
                    self.fadingOut = false
                    panel.orderOut(nil)
                }
            }
        }
    }

    private func ensurePanel(size: CGSize) {
        guard panel == nil else { return }

        let hostingController = NSHostingController(rootView: VoicePenOverlayView(viewModel: viewModel))
        hostingController.sizingOptions = []
        hostingController.view.frame = NSRect(origin: .zero, size: size)
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor

        let panel = NSPanel(
            contentRect: hostingController.view.frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = hostingController
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        panel.isReleasedWhenClosed = false

        self.panel = panel
        self.hostingController = hostingController
    }

    @objc private func screensChanged() {
        guard panel?.isVisible == true, !fadingOut else { return }
        positionPanel()
    }

    private func positionPanel() {
        guard let panel else { return }
        let screens = NSScreen.screens
        let pointer = NSEvent.mouseLocation
        let preferred = screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        let state = viewModel.state
        guard let id = anchor.select(state, available: screens.map(\.displayID), preferred: preferred?.displayID),
            let screen = screens.first(where: { $0.displayID == id })
        else { return }
        let frame = screen.visibleFrame
        let size = OverlayState.panelSize
        let origin = NSPoint(x: frame.midX - size.width / 2, y: frame.minY + 28)
        panel.setFrame(NSRect(origin: origin, size: size), display: true)
    }
}

struct RecordingDisplayAnchor {
    private var display: CGDirectDisplayID?
    private var previous: OverlayState = .hidden

    mutating func select(
        _ state: OverlayState, available: [CGDirectDisplayID], preferred: CGDirectDisplayID?
    ) -> CGDirectDisplayID? {
        defer { previous = state }
        if state == .hidden {
            display = nil
            return nil
        }
        let newPress = state.isRecording && !previous.isRecording
        if !newPress, let display, available.contains(display) { return display }
        let selected = preferred.flatMap { available.contains($0) ? $0 : nil } ?? available.first
        display = selected
        return selected
    }
}

private extension NSScreen {
    var displayID: CGDirectDisplayID {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value ?? 0
    }
}
