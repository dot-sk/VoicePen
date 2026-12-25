import AppKit
import Observation
import STTextView
import SwiftUI

struct TranscriptTextEditor: View {
    let heading: TranscriptHeading
    let text: String
    let textSnapshot: TranscriptTextSnapshot
    let selectionResetID: UUID
    let copyAction: () -> Void
    var isSecondaryText = false
    var isCopyDisabled = false
    var reviewHints: [WordConfidence] = []
    var addToDictionary: ((String) -> Void)?
    @State private var finder = TranscriptMatches()
    @State private var query = ""
    @State private var source = TranscriptSelectionSource()
    @Environment(\.voicePenTheme) private var theme
    @State private var copyFeedbackTrigger = 0
    @FocusState private var isFinding: Bool

    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                headingView
                ReadOnlyTranscriptTextView(
                    text: text,
                    textSnapshot: textSnapshot,
                    selectionResetID: selectionResetID,
                    foregroundColor: isSecondaryText ? .secondaryLabelColor : .labelColor,
                    copyFullTranscriptAction: copyTranscriptWithFeedback,
                    isMeeting: heading.isMeeting,
                    reviewHints: reviewHints,
                    finder: finder,
                    source: source,
                    addToDictionary: addToDictionary
                )
                .frame(maxWidth: .infinity)
                .clipped()
                if let addToDictionary {
                    HStack(spacing: 9) {
                        Button("Add to Dictionary") {
                            if let word = source.selected { addToDictionary(word) }
                        }
                        .controlSize(.large)
                        .disabled(!source.hasSelection)
                        .help("Add selected words to the dictionary")
                        if !source.hasSelection {
                            Text("Select text to add a rule")
                                .font(.callout)
                                .foregroundStyle(theme.textSecondary)
                        }
                    }
                    .padding(.top, 28)
                }
            }
            .frame(maxWidth: 610, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 38)
            .padding(.top, 26)
            findBar
                .frame(maxWidth: 640)
                .padding(.horizontal, 22)
                .padding(.top, 16)
                .padding(.bottom, 16)
        }
        .onChange(of: query) { _, value in finder = TranscriptMatches(text: text, query: value) }
        .onChange(of: selectionResetID) { _, _ in
            query = ""
            finder = TranscriptMatches()
        }
        .onChange(of: textSnapshot) { _, _ in finder = TranscriptMatches(text: text, query: query) }
        .background {
            TranscriptCopyShortcutMonitor(
                isEnabled: !isCopyDisabled,
                copyFullTranscriptAction: copyTranscriptWithFeedback
            )
            .frame(width: 0, height: 0)
        }
    }

    private var headingView: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 10) {
                Text(heading.title)
                    .font(.system(size: 25, weight: .bold))
                    .tracking(-0.65)
                    .accessibilityAddTraits(.isHeader)
                    .help(heading.exactDate)
                Text(heading.summary)
                    .font(.system(size: 13))
                    .foregroundStyle(theme.textSecondary)
            }
            Spacer(minLength: 0)
            CopyButton(
                title: "Copy (⌘C)",
                isDisabled: isCopyDisabled,
                feedbackTrigger: copyFeedbackTrigger,
                action: copyAction
            )
            .transcriptGlassButton()
        }
        .padding(.bottom, 25)
    }

    private var findBar: some View {
        HStack(spacing: 10) {
            TextField("Find in transcript", text: $query)
                .textFieldStyle(.plain)
                .focused($isFinding)
                .onSubmit { finder.advance(1) }
                .font(.system(size: 14))
            if !query.isEmpty {
                Text(finder.selected == nil ? "No matches" : "\(finder.index + 1) / \(finder.ranges.count)")
                    .foregroundStyle(theme.textSecondary)
                    .monospacedDigit()
                Button {
                    query = ""
                } label: {
                    Label("Clear search", systemImage: "xmark.circle.fill").labelStyle(.iconOnly)
                }
                .foregroundStyle(theme.textSecondary)
                .help("Clear search")
                Button {
                    finder.advance(-1)
                } label: {
                    Label("Previous match", systemImage: "arrow.up").labelStyle(.iconOnly)
                }
                .disabled(finder.ranges.isEmpty)
                .help("Previous match")
            }
            Button {
                if query.isEmpty { isFinding = true } else { finder.advance(1) }
            } label: {
                Label(query.isEmpty ? "Find in transcript" : "Next match", systemImage: "arrow.down")
                    .labelStyle(.iconOnly)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 30, height: 30)
                    .background(theme.actionFill, in: Circle())
            }
            .disabled(!query.isEmpty && finder.ranges.isEmpty)
            .help(query.isEmpty ? "Find in transcript" : "Next match (↩)")
        }
        .buttonStyle(.plain)
        .padding(.leading, 20)
        .padding(.trailing, 9)
        .frame(height: 46)
        .background {
            if #available(macOS 26, *) {
                Color.clear.glassEffect(.regular, in: Capsule())
            } else {
                Capsule().fill(.regularMaterial)
            }
        }
        .overlay {
            if isFinding { Capsule().stroke(theme.blue, lineWidth: 2) }
        }
    }

    private func copyTranscriptWithFeedback() {
        guard !isCopyDisabled else {
            return
        }

        copyAction()
        copyFeedbackTrigger += 1
    }
}

private struct ReadOnlyTranscriptTextView: NSViewRepresentable {
    let text: String
    let textSnapshot: TranscriptTextSnapshot
    let selectionResetID: UUID
    let foregroundColor: NSColor
    let copyFullTranscriptAction: () -> Void
    let isMeeting: Bool
    let reviewHints: [WordConfidence]
    let finder: TranscriptMatches
    let source: TranscriptSelectionSource
    let addToDictionary: ((String) -> Void)?

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = CopyableTranscriptSTTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder

        guard let textView = scrollView.documentView as? CopyableTranscriptSTTextView else {
            return scrollView
        }

        textView.isEditable = false
        textView.isSelectable = true
        textView.allowsUndo = false
        textView.backgroundColor = .clear
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = true
        textView.highlightSelectedLine = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticTextCompletionEnabled = false
        textView.textContainer.lineFragmentPadding = 0
        textView.copyFullTranscriptAction = copyFullTranscriptAction
        textView.addCorrection = addToDictionary
        source.view = textView

        applyStyle(to: textView)
        applyText(to: textView, refreshDocument: true)
        context.coordinator.recordDisplayedTranscript(selectionResetID: selectionResetID, textSnapshot: textSnapshot)
        context.coordinator.resetSelection(in: textView)
        context.coordinator.recordStyle(hints: reviewHints, color: foregroundColor)

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? CopyableTranscriptSTTextView else {
            return
        }

        textView.backgroundColor = .clear
        textView.copyFullTranscriptAction = copyFullTranscriptAction
        textView.addCorrection = addToDictionary
        source.view = textView

        let textDidChange = !context.coordinator.isDisplaying(textSnapshot)
        let shouldResetSelection = context.coordinator.shouldResetSelection(
            selectionResetID: selectionResetID,
            textSnapshot: textSnapshot
        )

        let searchChanged = context.coordinator.matches != finder
        let styleDidChange = !context.coordinator.isDisplayingStyle(hints: reviewHints, color: foregroundColor)
        if textDidChange || styleDidChange || searchChanged {
            context.coordinator.matches = finder
            let selection = textView.textSelection
            applyStyle(to: textView)
            applyText(to: textView, refreshDocument: textDidChange || styleDidChange)
            if !textDidChange && !shouldResetSelection { textView.textSelection = selection }
            context.coordinator.recordStyle(hints: reviewHints, color: foregroundColor)
        } else {
            applyStyle(to: textView)
        }

        if shouldResetSelection || textDidChange {
            context.coordinator.resetSelection(in: textView)
            context.coordinator.recordDisplayedTranscript(selectionResetID: selectionResetID, textSnapshot: textSnapshot)
        }
        if searchChanged, !shouldResetSelection, let match = finder.selected {
            textView.scrollRangeToVisible(match)
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSScrollView, context: Context) -> CGSize? {
        let width = proposal.width ?? nsView.frame.width
        let height = proposal.height ?? nsView.frame.height
        guard addToDictionary != nil, textSnapshot.metrics.characterCount < 1_000,
            width.isFinite, width > 0, let textView = nsView.documentView as? CopyableTranscriptSTTextView
        else { return CGSize(width: width, height: height) }

        let contentHeight = context.coordinator.contentHeight(of: textView.formattedTranscript, width: width)
        return CGSize(width: width, height: min(height, contentHeight))
    }

    private func applyStyle(to textView: STTextView) {
        if !textView.textColor.isEqual(foregroundColor) {
            textView.textColor = foregroundColor
        }
        if !textView.font.isEqual(Self.editorFont) {
            textView.font = Self.editorFont
        }
    }

    private func applyText(to textView: CopyableTranscriptSTTextView, refreshDocument: Bool) {
        if refreshDocument {
            textView.originalText = text
            textView.formattedTranscript =
                isMeeting
                ? TranscriptReviewText.meetingText(text, font: Self.editorFont, foregroundColor: foregroundColor)
                : TranscriptReviewText.attributedText(text, hints: reviewHints, font: Self.editorFont, foregroundColor: foregroundColor)
        }
        if finder.ranges.isEmpty {
            textView.attributedText = textView.formattedTranscript
        } else {
            let highlighted = NSMutableAttributedString(attributedString: textView.formattedTranscript)
            for (index, range) in finder.ranges.enumerated() where NSMaxRange(range) <= highlighted.length {
                let color = NSColor.systemYellow.withAlphaComponent(index == finder.index ? 0.62 : 0.24)
                highlighted.addAttribute(.backgroundColor, value: color, range: range)
            }
            textView.attributedText = highlighted
        }
        textView.toolTip = reviewHints.isEmpty ? nil : TranscriptReviewText.explanation
        textView.setAccessibilityHelp(reviewHints.isEmpty ? nil : TranscriptReviewText.explanation)
        textView.needsLayout = true
        textView.needsDisplay = true
        textView.enclosingScrollView?.contentView.needsDisplay = true
        textView.enclosingScrollView?.needsDisplay = true
    }

    private static var editorFont: NSFont {
        NSFont.systemFont(ofSize: 16, weight: .regular)
    }

    @MainActor
    final class Coordinator {
        var matches = TranscriptMatches()
        private var displayedSelectionResetID: UUID?
        private(set) var displayedTextRevision: Int?
        private var displayedTextFingerprint: Int?
        private var displayedHints: [WordConfidence] = []
        private var displayedColor: NSColor?
        private var measuredTextSize: CGSize?

        func contentHeight(of transcript: NSAttributedString, width: CGFloat) -> CGFloat {
            if let measuredTextSize, measuredTextSize.width == width { return measuredTextSize.height }
            let bounds = transcript.boundingRect(
                with: CGSize(width: width, height: .greatestFiniteMagnitude),
                options: [.usesLineFragmentOrigin, .usesFontLeading]
            )
            let height = ceil(bounds.height) + 10
            measuredTextSize = CGSize(width: width, height: height)
            return height
        }

        func recordStyle(hints: [WordConfidence], color: NSColor) {
            displayedHints = hints
            displayedColor = color
        }

        func isDisplayingStyle(hints: [WordConfidence], color: NSColor) -> Bool {
            displayedHints == hints && displayedColor?.isEqual(color) == true
        }

        func recordDisplayedTranscript(selectionResetID: UUID, textSnapshot: TranscriptTextSnapshot) {
            measuredTextSize = nil
            displayedSelectionResetID = selectionResetID
            displayedTextRevision = textSnapshot.revision
            displayedTextFingerprint = textSnapshot.fingerprint
        }

        func isDisplaying(_ textSnapshot: TranscriptTextSnapshot) -> Bool {
            displayedTextRevision == textSnapshot.revision && displayedTextFingerprint == textSnapshot.fingerprint
        }

        func shouldResetSelection(selectionResetID: UUID, textSnapshot: TranscriptTextSnapshot) -> Bool {
            guard let displayedSelectionResetID, let displayedTextRevision else {
                return true
            }

            if displayedSelectionResetID != selectionResetID || displayedTextRevision != textSnapshot.revision || displayedTextFingerprint != textSnapshot.fingerprint {
                return true
            }

            return false
        }

        func resetSelection(in textView: STTextView) {
            textView.textSelection = NSRange(location: 0, length: 0)
        }
    }
}

@Observable @MainActor
private final class TranscriptSelectionSource {
    @ObservationIgnored weak var view: CopyableTranscriptSTTextView? {
        didSet {
            guard view !== oldValue else { return }
            if let oldValue { NotificationCenter.default.removeObserver(self, name: STTextView.didChangeSelectionNotification, object: oldValue) }
            if let view {
                NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged(_:)), name: STTextView.didChangeSelectionNotification, object: view)
            }
        }
    }
    var hasSelection = false
    var selected: String? { view?.selectedWords }

    @objc private func selectionChanged(_ notification: Notification) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            hasSelection = (view?.textSelection.length ?? 0) > 0
        }
    }
}

private final class CopyableTranscriptSTTextView: STTextView {
    var originalText = ""
    var formattedTranscript = NSAttributedString(string: "")
    var addCorrection: ((String) -> Void)?
    var selectedWords: String? {
        guard let word = TranscriptReviewText.selectedPlainText(originalText, range: textSelection)?.trimmed, !word.isEmpty else { return nil }
        return word
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event)
        if addCorrection != nil, selectedWords != nil {
            menu?.addItem(withTitle: "Add to Dictionary", action: #selector(addSelectedWords), keyEquivalent: "").target = self
        }
        return menu
    }

    @objc private func addSelectedWords() {
        if let selectedWords { addCorrection?(selectedWords) }
    }

    var copyFullTranscriptAction: (() -> Void)?

    override var mouseDownCanMoveWindow: Bool {
        false
    }

    override func copy(_ sender: Any?) {
        if textSelection.length > 0 {
            if let selected = TranscriptReviewText.selectedPlainText(originalText, range: textSelection) {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(selected, forType: .string)
            }
            return
        }

        copyFullTranscriptAction?()
    }
}

private struct TranscriptCopyShortcutMonitor: NSViewRepresentable {
    let isEnabled: Bool
    let copyFullTranscriptAction: () -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView(frame: .zero)
        context.coordinator.attach(to: view)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        context.coordinator.isEnabled = isEnabled
        context.coordinator.copyFullTranscriptAction = copyFullTranscriptAction
        context.coordinator.attach(to: view)
    }

    static func dismantleNSView(_ view: NSView, coordinator: Coordinator) {
        coordinator.detach()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isEnabled: isEnabled,
            copyFullTranscriptAction: copyFullTranscriptAction
        )
    }

    final class Coordinator {
        private static let copyKeyCode: UInt16 = 8

        var isEnabled: Bool
        var copyFullTranscriptAction: () -> Void
        private weak var view: NSView?
        private var monitor: Any?

        init(isEnabled: Bool, copyFullTranscriptAction: @escaping () -> Void) {
            self.isEnabled = isEnabled
            self.copyFullTranscriptAction = copyFullTranscriptAction
        }

        func attach(to view: NSView) {
            self.view = view
            guard monitor == nil else {
                return
            }

            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                self?.handle(event) ?? event
            }
        }

        func detach() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
            view = nil
        }

        private func handle(_ event: NSEvent) -> NSEvent? {
            guard
                isEnabled,
                Self.isCopyShortcut(event),
                let window = view?.window,
                window.isKeyWindow
            else {
                return event
            }

            if let eventWindow = event.window, eventWindow !== window {
                return event
            }

            guard !Self.firstResponderHandlesOwnCopy(window.firstResponder) else {
                return event
            }

            copyFullTranscriptAction()
            return nil
        }

        private static func isCopyShortcut(_ event: NSEvent) -> Bool {
            guard event.keyCode == Self.copyKeyCode else {
                return false
            }

            let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
            let disallowedFlags: NSEvent.ModifierFlags = [.control, .option, .shift]
            return flags.contains(.command) && flags.isDisjoint(with: disallowedFlags)
        }

        private static func firstResponderHandlesOwnCopy(_ responder: NSResponder?) -> Bool {
            if let textView = responder as? STTextView {
                return textView.textSelection.length > 0
            }

            return responder is NSText || responder is NSTextField
        }
    }
}
