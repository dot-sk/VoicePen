import AppKit
import Combine
import SwiftUI

@MainActor
final class MeetingQuietPanelController: NSObject, ObservableObject {
    var onAction: (UUID, MeetingQuietPrompt.Action) -> Void = { _, _ in }
    private(set) var panel: NSPanel?
    @Published private(set) var capture: MeetingCaptureSnapshot?
    @Published private(set) var expanded = false
    @Published private(set) var insideWindow = false
    private(set) var collapseTask: Task<Void, Never>?
    private var host: NSHostingController<MeetingQuietPill>?
    private var display: NSScreen?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(
            self, selector: #selector(position),
            name: NSApplication.didChangeScreenParametersNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(workspaceChanged),
            name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
    }

    func setWindowActive(_ active: Bool) {
        guard active != insideWindow else { return }
        collapseTask?.cancel()
        expanded = false
        insideWindow = active
        display = nil
        render()
    }

    func show(_ next: MeetingCaptureSnapshot?) {
        guard capture != next else { return }
        if capture?.id != next?.id || capture?.prompt?.id != next?.prompt?.id {
            collapseTask?.cancel()
            expanded = false
            if capture?.id != next?.id { display = nil }
        }
        capture = next
        render()
    }

    func inspect() {
        guard capture != nil else { return }
        collapseTask?.cancel()
        expanded.toggle()
        render()
    }

    func hover(_ inside: Bool) {
        collapseTask?.cancel()
        guard capture != nil else { return }
        if inside {
            if capture?.prompt != nil && !expanded { inspect() }
        } else if expanded {
            collapseTask = Task { [weak self] in
                try? await Task.sleep(for: .milliseconds(180))
                guard !Task.isCancelled, let self else { return }
                expanded = false
                render()
            }
        }
    }

    func perform(_ action: MeetingQuietPrompt.Action, id: UUID) {
        guard expanded, capture?.actionID == id else { return }
        onAction(id, action)
    }

    fileprivate func pill(_ snapshot: MeetingCaptureSnapshot) -> MeetingQuietPill {
        MeetingQuietPill(
            capture: snapshot, expanded: expanded,
            inspect: { [weak self] in self?.inspect() },
            hover: { [weak self] in self?.hover($0) },
            action: { [weak self] in self?.perform($0, id: snapshot.actionID) })
    }

    private func render() {
        guard let capture, !insideWindow else {
            panel?.orderOut(nil)
            return
        }
        let view = pill(capture)
        if let host {
            host.rootView = view
        } else {
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []
            let panel = NSPanel(
                contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered, defer: false)
            panel.contentViewController = host
            panel.acceptsMouseMovedEvents = true
            panel.backgroundColor = .clear
            panel.isOpaque = false
            panel.hidesOnDeactivate = false
            panel.canHide = false
            panel.isReleasedWhenClosed = false
            panel.level = .floating
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            self.host = host
            self.panel = panel
        }
        position()
        if panel?.isVisible != true { panel?.orderFrontRegardless() }
    }

    @objc private func workspaceChanged() {
        display = nil
        position()
    }

    @objc private func position() {
        guard let capture, !insideWindow, let panel else { return }
        if display == nil || !NSScreen.screens.contains(where: { $0 == display }) {
            display = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        }
        guard let visible = display?.visibleFrame else { return }
        let size = MeetingQuietPill.size(expanded: expanded, reminder: capture.prompt != nil)
        let frame = CGRect(
            x: visible.maxX - size.width - 16, y: visible.maxY - size.height - 12,
            width: size.width, height: size.height)
        if panel.frame != frame { panel.setFrame(frame, display: true) }
    }
}

struct MeetingCaptureIndicator: View {
    @ObservedObject var presenter: MeetingQuietPanelController

    var body: some View {
        WindowProbe(presenter: presenter)
            .frame(width: 0, height: 0)
            .overlay(alignment: .topTrailing) {
                if let capture = presenter.capture, presenter.insideWindow {
                    presenter.pill(capture)
                }
            }
    }

    private struct WindowProbe: NSViewRepresentable {
        let presenter: MeetingQuietPanelController

        func makeNSView(context: Context) -> ProbeView {
            let view = ProbeView()
            view.presenter = presenter
            return view
        }

        func updateNSView(_ nsView: ProbeView, context: Context) {}

        final class ProbeView: NSView {
            weak var presenter: MeetingQuietPanelController?

            override func viewDidMoveToWindow() {
                super.viewDidMoveToWindow()
                let center = NotificationCenter.default
                center.removeObserver(self)
                if let window {
                    center.addObserver(self, selector: #selector(activate), name: NSWindow.didBecomeKeyNotification, object: window)
                    for name in [NSWindow.didResignKeyNotification, NSWindow.willCloseNotification, NSWindow.didMiniaturizeNotification] {
                        center.addObserver(self, selector: #selector(deactivate), name: name, object: window)
                    }
                }
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    presenter?.setWindowActive(window?.isKeyWindow == true)
                }
            }

            @objc private func activate() { presenter?.setWindowActive(true) }
            @objc private func deactivate() { presenter?.setWindowActive(false) }
        }
    }
}

struct MeetingQuietPill: View {
    let capture: MeetingCaptureSnapshot
    let expanded: Bool
    let inspect: () -> Void
    let hover: (Bool) -> Void
    let action: (MeetingQuietPrompt.Action) -> Void
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulse = false

    static func size(expanded: Bool, reminder: Bool) -> CGSize {
        expanded ? CGSize(width: 320, height: reminder ? 172 : 148) : CGSize(width: reminder ? 140 : 112, height: 36)
    }

    private var detail: String? {
        switch capture.prompt?.reason {
        case .microphone: "Microphone quiet for at least 15 min"
        case .systemAudio: "System audio quiet for at least 15 min"
        case .both: "Both sources quiet for at least 15 min"
        case .unavailable: "Audio activity unavailable"
        case nil: nil
        }
    }

    private var timer: String { MeetingDurationFormatter.recordingText(TimeInterval(capture.elapsed)) }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: expanded ? 22 : 18, style: .continuous)
        let solid = opaque || contrast == .increased
        let size = Self.size(expanded: expanded, reminder: capture.prompt != nil)
        VStack(spacing: 8) {
            Button(action: inspect) {
                HStack(spacing: 9) {
                    Circle().fill(.red)
                        .frame(width: 9, height: 9)
                        .overlay {
                            if !reduceMotion {
                                Circle().stroke(.red.opacity(pulse ? 0 : 0.9), lineWidth: 1.5)
                                    .scaleEffect(pulse ? 1.9 : 1)
                                    .animation(.easeOut(duration: 1.4).repeatForever(autoreverses: false), value: pulse)
                                    .onAppear { pulse = true }
                            }
                        }
                    if expanded {
                        Text("Meeting recording")
                        Spacer()
                    } else if detail != nil {
                        Image(systemName: "bell.fill")
                    }
                    Text(timer).monospacedDigit()
                }
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity, minHeight: 28)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Meeting recording")
            .accessibilityValue(Text([timer, detail].compactMap { $0 }.joined(separator: ", ")))
            .help("Show or hide recording controls")
            if expanded {
                if let detail { Text(detail).frame(maxWidth: .infinity, alignment: .leading) }
                HStack {
                    Label(capture.microphone.title, systemImage: "mic")
                        .accessibilityLabel("Microphone: \(capture.microphone.title)")
                    Spacer()
                    Label(capture.systemAudio.title, systemImage: "waveform")
                        .accessibilityLabel("System audio: \(capture.systemAudio.title)")
                }
                Text("Recording limit · \(capture.limitMinutes) min")
                    .font(.caption)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    if capture.prompt != nil {
                        Button("Keep Recording") { action(.keepRecording) }
                    } else {
                        Button("Close", action: inspect)
                    }
                    Spacer()
                    Button("Stop", systemImage: "stop.fill") { action(.stop) }
                        .tint(.red).accessibilityLabel("Stop recording")
                }
                .buttonStyle(.bordered)
                .tint(nil)
                .controlSize(.large)
            }
        }
        .padding(.horizontal, expanded ? 18 : 8)
        .frame(width: size.width, height: size.height)
        .foregroundStyle(solid ? Color.black : Color.white)
        .shadow(color: solid ? .clear : .black.opacity(0.65), radius: 0.8, y: 0.5)
        .background { OverlayBubbleSurface(shape: shape, solid: solid) }
        .environment(\.colorScheme, solid ? .light : .dark)
        .contentShape(shape)
        .onHover(perform: hover)
    }
}
