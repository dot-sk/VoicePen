import AppKit
import Combine
import QuartzCore

@MainActor
final class ListikStatusIcon {
    typealias Status = VoicePenStatusMenuModel.Status

    private let recordingDot = RecordingDot()
    private var motionObserver: AnyCancellable?

    func apply(_ status: Status, to button: NSStatusBarButton) {
        let label: String
        switch status {
        case .idle: label = "VoicePen"
        case .recordingMeeting: label = "VoicePen — Recording meeting"
        case .dictating: label = "VoicePen — Dictating"
        case .processing: label = "VoicePen — Processing"
        case .needsAttention: label = "VoicePen — Needs attention"
        }

        button.image = Self.image(for: status)
        button.toolTip = label
        button.setAccessibilityLabel(label)

        guard status == .recordingMeeting else {
            motionObserver = nil
            recordingDot.layer?.removeAnimation(forKey: "pulse")
            recordingDot.removeFromSuperview()
            return
        }

        // Keep the red dot out of the system-tinted template and pass clicks through to the menu.
        recordingDot.frame = NSRect(x: button.bounds.midX + 3, y: button.bounds.midY - 9, width: 6, height: 6)
        recordingDot.autoresizingMask = [.minXMargin, .maxXMargin, .minYMargin, .maxYMargin]
        recordingDot.wantsLayer = true
        recordingDot.layer?.backgroundColor = NSColor.systemRed.cgColor
        recordingDot.layer?.cornerRadius = 3
        button.addSubview(recordingDot)
        updateRecordingPulse()
        motionObserver = NSWorkspace.shared.notificationCenter
            .publisher(for: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.updateRecordingPulse() }
    }

    private final class RecordingDot: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    private func updateRecordingPulse() {
        guard let layer = recordingDot.layer, recordingDot.superview != nil else { return }
        guard !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            layer.removeAnimation(forKey: "pulse")
            return
        }

        let pulse = CABasicAnimation(keyPath: "opacity")
        pulse.fromValue = 1
        pulse.toValue = 0.62
        pulse.duration = 1
        pulse.autoreverses = true
        pulse.repeatCount = .infinity
        layer.add(pulse, forKey: "pulse")
    }

    // A one-point grid keeps the eyes, fold and pencil distinct at menu bar size.
    nonisolated private static let silhouette = [
        "....................",
        "...########.........",
        "..#########.#.......",
        ".##########.##......",
        ".##########.###.....",
        ".##########.........",
        ".##############.....",
        ".###..####..###..##.",
        ".###..####..###.###.",
        ".###..####..##.###..",
        ".############..##...",
        "#########.##..##....",
        "#######..##..###.##.",
        ".##########.###.###.",
        ".#########.###.###..",
        ".##########...##....",
        "..###.####..###.....",
        "...................."
    ]

    private static func image(for status: Status) -> NSImage {
        let icon = NSImage(size: NSSize(width: 20, height: 18), flipped: true) { _ in
            NSColor.black.setFill()
            for (y, row) in silhouette.enumerated() {
                for (x, pixel) in row.enumerated() where pixel == "#" {
                    if status != .idle && y < 7 && x >= 12 { continue }
                    NSRect(x: x, y: y, width: 1, height: 1).fill()
                }
            }

            switch status {
            case .idle, .recordingMeeting:
                break
            case .dictating:
                NSRect(x: 12, y: 2, width: 2, height: 3).fill()
                NSRect(x: 15, y: 0, width: 2, height: 6).fill()
                NSRect(x: 18, y: 1, width: 2, height: 3).fill()
            case .processing:
                for x in [12, 15, 18] {
                    NSRect(x: x, y: 2, width: 2, height: 2).fill()
                }
            case .needsAttention:
                NSRect(x: 16, y: 0, width: 2, height: 4).fill()
                NSRect(x: 16, y: 5, width: 2, height: 1).fill()
            }
            return true
        }
        icon.isTemplate = true
        return icon
    }
}
