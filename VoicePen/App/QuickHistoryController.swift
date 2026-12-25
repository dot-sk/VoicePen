import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation
import Observation
import SwiftUI

@MainActor
final class QuickHistoryController {
    private weak var controller: AppController?
    private static weak var current: QuickHistoryController?
    private var registration: EventHotKeyRef?
    private var eventHandler: EventHandlerRef?
    private(set) var panel: QuickHistoryPanel?

    init(controller: AppController) {
        self.controller = controller
    }

    func install() {
        guard registration == nil else { return }
        Self.installShortcut(register: registerShortcut) {
            let alert = NSAlert()
            alert.messageText = "Quick History shortcut unavailable"
            alert.informativeText = "Control-Shift-H could not be registered. You can still open Quick History from Commands."
            alert.runModal()
        }
    }

    static func installShortcut(register: () -> Bool, conflict: () -> Void) {
        if !register() { conflict() }
    }

    private func registerShortcut() -> Bool {
        let target = GetEventDispatcherTarget()
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(
            target,
            { _, event, _ in
                var id = EventHotKeyID()
                guard let event,
                    GetEventParameter(
                        event, UInt32(kEventParamDirectObject), UInt32(typeEventHotKeyID),
                        nil, MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
                    id.signature == 0x5650_4851, id.id == 1
                else { return OSStatus(eventNotHandledErr) }
                Task { @MainActor in QuickHistoryController.current?.show() }
                return noErr
            }, 1, &type, nil, &eventHandler)
        guard status == noErr,
            RegisterEventHotKey(
                UInt32(kVK_ANSI_H), UInt32(controlKey | shiftKey),
                EventHotKeyID(signature: 0x5650_4851, id: 1), target, 0, &registration) == noErr
        else {
            if let eventHandler { RemoveEventHandler(eventHandler) }
            eventHandler = nil
            return false
        }
        Self.current = self
        return true
    }

    func show() {
        guard panel == nil, let controller else { return }
        let target = QuickHistoryTarget.capture()
        let panel = QuickHistoryPanel(
            contentRect: NSRect(x: 0, y: 0, width: 530, height: 344),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        self.panel = panel
        let state = QuickHistorySelection(entries: controller.historyStore.entries)
        let run: (QuickHistory.Action) -> Void = { [weak self, weak panel, weak controller] action in
            guard let self, let panel, let controller, self.panel === panel else { return }
            let selected = state.selected
            self.panel = nil
            panel.orderOut(nil)
            let outcome = QuickHistory.perform(
                action, selected: selected, entries: controller.historyStore.entries,
                insert: { target?.insert($0) == true }, copy: controller.copyToClipboard)
            switch outcome {
            case .dismiss: break
            case .unavailable:
                self.showError("The dictation is no longer available.")
            case .offerCopy:
                let alert = NSAlert()
                alert.messageText = "Could not insert in the original field"
                alert.informativeText = "Copy the dictation and paste it into your document."
                alert.addButton(withTitle: "Copy")
                alert.addButton(withTitle: "Cancel")
                if alert.runModal() == .alertFirstButtonReturn, let selected,
                    let text = QuickHistory.resolve(selected, in: controller.historyStore.entries)
                {
                    controller.copyToClipboard(text)
                }
            }
        }
        panel.keyAction = { event in
            switch Int(event.keyCode) {
            case kVK_Escape: run(.cancel)
            case kVK_Return, kVK_ANSI_KeypadEnter:
                if state.selected != nil { run(.insert) }
            case kVK_UpArrow: state.move(-1)
            case kVK_DownArrow: state.move(1)
            case kVK_ANSI_C where event.modifierFlags.contains(.command): run(.copy)
            default: return false
            }
            return true
        }
        panel.didResign = { [weak self, weak panel] in
            guard let self, self.panel === panel else { return }
            self.panel = nil
            panel?.orderOut(nil)
        }
        panel.contentView = NSHostingView(rootView: QuickHistoryView(state: state, perform: run))
        panel.hasShadow = true
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.level = .floating
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .canJoinAllApplications]
        if let frame = (NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main)?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: frame.midX - panel.frame.width / 2, y: frame.midY - panel.frame.height / 2))
        }
        panel.makeKeyAndOrderFront(nil)
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.runModal()
    }
}

private struct QuickHistoryTarget {
    let pid: pid_t
    let field: AXUIElement

    static func capture() -> Self? {
        guard AXIsProcessTrusted(), let process = NSWorkspace.shared.frontmostApplication,
            process.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else { return nil }
        let app = AXUIElementCreateApplication(process.processIdentifier)
        var object: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &object) == .success,
            let object, CFGetTypeID(object) == AXUIElementGetTypeID()
        else { return nil }
        // Swift cannot conditionally cast CF objects. The type ID check above validates the element.
        // swiftlint:disable:next force_cast
        return Self(pid: process.processIdentifier, field: object as! AXUIElement)
    }

    func insert(_ text: String) -> Bool {
        guard let current = Self.capture(), current.pid == pid, CFEqual(current.field, field) else { return false }
        var writable = DarwinBoolean(false)
        let attribute = kAXSelectedTextAttribute as CFString
        guard AXUIElementIsAttributeSettable(field, attribute, &writable) == .success, writable.boolValue else { return false }
        // An AX write targets the original field even if focus changes between verification and delivery.
        return AXUIElementSetAttributeValue(field, attribute, text as CFString) == .success
    }
}

final class QuickHistoryPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    var keyAction: ((NSEvent) -> Bool)?
    var didResign: (() -> Void)?

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, keyAction?(event) == true { return }
        super.sendEvent(event)
    }

    override func resignKey() {
        super.resignKey()
        didResign?()
    }
}

@Observable @MainActor
private final class QuickHistorySelection {
    let entries: [VoiceHistoryEntry]
    var rows: [VoiceHistoryEntry]
    var index = 0
    var query = "" {
        didSet {
            let term = query.trimmed
            rows = term.isEmpty ? entries : entries.filter { $0.finalText.localizedStandardContains(term) }
            index = 0
        }
    }

    init(entries: [VoiceHistoryEntry]) {
        let usable = QuickHistory.results(entries, query: "")
        self.entries = usable
        rows = usable
    }

    var selected: VoiceHistoryEntry? { rows.indices.contains(index) ? rows[index] : nil }

    func move(_ step: Int) {
        guard !rows.isEmpty else { return }
        index = (index + step + rows.count) % rows.count
    }
}

private struct QuickHistoryView: View {
    @Bindable var state: QuickHistorySelection
    let perform: (QuickHistory.Action) -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(spacing: 10) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search recent dictations", text: $state.query)
                    .textFieldStyle(.plain)
                    .focused($focused)
                Button {
                    perform(.cancel)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .help("Close (Esc)")
            }
            .font(.title3)
            .padding(.horizontal, 8)
            Divider()
            if state.rows.isEmpty {
                ContentUnavailableView(state.query.isEmpty ? "No dictations yet" : "No results", systemImage: "magnifyingglass")
                    .frame(maxHeight: .infinity)
            } else {
                ScrollViewReader { reader in
                    ScrollView {
                        LazyVStack(spacing: 2) {
                            ForEach(state.rows) { row in
                                Button {
                                    guard let index = state.rows.firstIndex(where: { $0.id == row.id }) else { return }
                                    state.index = index
                                    perform(.insert)
                                } label: {
                                    HStack {
                                        Text(row.finalText).lineLimit(1).truncationMode(.tail)
                                        Spacer()
                                        Text(row.createdAt, style: .relative)
                                            .foregroundStyle(.secondary)
                                            .help(row.createdAt.formatted(date: .complete, time: .standard))
                                            .accessibilityHint(row.createdAt.formatted(date: .complete, time: .standard))
                                    }
                                    .padding(10)
                                    .background(Color.accentColor.opacity(state.selected?.id == row.id ? 0.22 : 0), in: RoundedRectangle(cornerRadius: 9))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(state.selected?.id == row.id ? .isSelected : [])
                                .id(row.id)
                            }
                        }
                    }
                    .onChange(of: state.selected?.id) { _, id in if let id { reader.scrollTo(id) } }
                }
            }
            Divider()
            HStack {
                Text("↑ ↓  Navigate")
                Spacer()
                Button("⌘C  Copy") { perform(.copy) }
                Button("↩  Insert") { perform(.insert) }
            }
            .disabled(state.selected == nil)
            .font(.callout)
            .foregroundStyle(.secondary)
            .buttonStyle(.plain)
        }
        .padding(16)
        .frame(width: 530, height: 344)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20))
        .onAppear { focused = true }
    }
}
