import SwiftUI

struct VoicePenDictationHUD: View {
    let bubble: OverlayBubble?
    let isRecording: Bool
    let waveformProvider: RecordingWaveformProvider
    var captureStart: ContinuousClock.Instant?
    var cancelAction: (() -> Void)?
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            if let bubble {
                OverlayBubbleView(
                    content: bubble, opaque: opaque, increasedContrast: contrast == .increased,
                    cancelAction: cancelAction
                )
                .frame(width: 376, height: 60, alignment: .bottom)
                .position(x: 188, y: 30)
            }
            if isRecording {
                ListeningMicrophoneIndicatorView(waveformProvider: waveformProvider, captureStart: captureStart)
                    .position(x: 188, y: 82)
            }
        }
        .frame(width: 376, height: 104)
        .allowsHitTesting(!isRecording)
    }
}

struct OverlayBubbleView: View {
    let content: OverlayBubble
    let opaque: Bool
    let increasedContrast: Bool
    var cancelAction: (() -> Void)?
    private static let width: CGFloat = 332
    private static let font = NSFont.systemFont(ofSize: 15, weight: .regular)

    var body: some View {
        message
            .font(.system(size: 14))
            .foregroundStyle(ink)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: solid ? .clear : .black.opacity(0.65), radius: 0.8, y: 0.5)
            .padding(.horizontal, 18)
            .padding(.vertical, 7)
            .background { OverlayBubbleSurface(shape: Capsule(style: .circular), solid: solid) }
            .frame(maxWidth: Self.width + 36)
            .environment(\.colorScheme, solid ? .light : .dark)
    }

    private var solid: Bool { opaque || increasedContrast }
    private var ink: Color { solid ? .black : .white }

    @ViewBuilder private var message: some View {
        switch content {
        case let .caption(caption):
            Text(styledCaption(caption))
                .font(Font(Self.font))
                .lineLimit(2)
                .truncationMode(.head)
        case let .processing(stage, progress):
            HStack(spacing: 8) {
                if let progress {
                    ProgressView(value: progress, total: 1).progressViewStyle(.circular)
                } else {
                    ProgressView()
                }
                Text(stage.rawValue)
                if stage == .loadingModel, let progress {
                    Text(progress, format: .percent.precision(.fractionLength(0))).monospacedDigit()
                }
                if let cancelAction {
                    Button(action: cancelAction) {
                        Image(systemName: "xmark")
                            .font(.system(size: 12, weight: .medium))
                            .frame(width: 26, height: 26)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel transcription")
                    .help("Cancel transcription")
                }
            }
            .controlSize(.small)
        case let .noSpeech(microphone):
            VStack(spacing: 2) {
                Text("No speech detected").fontWeight(.medium)
                Text("Check \(microphone ?? "your microphone") in Settings")
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .accessibilityElement(children: .combine)
        case let .done(message):
            Label(message, systemImage: "checkmark")
                .lineLimit(2)
        case let .error(message):
            VStack(spacing: 1) {
                Label("VoicePen needs attention", systemImage: "exclamationmark.triangle")
                Text(message).font(.system(size: 12)).lineLimit(2)
            }
        }
    }

    private func styledCaption(_ caption: DictationCaption) -> AttributedString {
        let visible = Self.visibleEnding(caption.confirmed + caption.provisional)
        let liveCount = min(visible.count, caption.provisional.count)
        var stable = AttributedString(String(visible.dropLast(liveCount)))
        stable.foregroundColor = ink
        var live = AttributedString(String(visible.suffix(liveCount)))
        live.foregroundColor = ink.opacity(solid ? 0.8 : 0.9)
        stable.append(live)
        return stable
    }

    // Multiline head truncation can keep the first paragraph and omit the newest one.
    static func visibleEnding(_ text: String) -> String {
        let size = CGSize(width: width, height: .greatestFiniteMagnitude)
        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        let maxHeight = 2 * ceil(("Ag" as NSString).size(withAttributes: attributes).height)
        func fits(_ candidate: String) -> Bool {
            let rect = (candidate as NSString).boundingRect(
                with: size, options: [.usesLineFragmentOrigin, .usesFontLeading], attributes: attributes)
            return rect.height <= maxHeight
        }

        guard !fits(text) else { return text }
        let characters = Array(text)
        // An ellipsis can wrap onto a line of its own before an unbroken word.
        let marker = text.contains(where: \.isWhitespace) ? "…" : ""
        var low = 0
        var high = characters.count
        while low < high {
            let count = (low + high + 1) / 2
            if fits(marker + String(characters.suffix(count))) {
                low = count
            } else {
                high = count - 1
            }
        }
        return marker + String(characters.suffix(low))
    }
}

struct OverlayBubbleSurface<Shape: InsettableShape>: View {
    let shape: Shape
    let solid: Bool

    var body: some View {
        if solid {
            shape.fill(.white)
        } else {
            highlights
                .background(Color(red: 0.08, green: 0.09, blue: 0.12).opacity(0.8))
                .background { blurredBackdrop.opacity(0.9) }
                .clipShape(shape.inset(by: 0.5))
                .overlay {
                    shape.inset(by: 0.5)
                        .strokeBorder(
                            LinearGradient(
                                colors: [.white.opacity(0.65), .white.opacity(0.1), .white.opacity(0.38)],
                                startPoint: .topLeading, endPoint: .bottomTrailing),
                            lineWidth: 0.8)
                }
        }
    }

    private var highlights: some View {
        LinearGradient(
            stops: [
                .init(color: .white.opacity(0.24), location: 0),
                .init(color: .clear, location: 0.32),
                .init(color: .black.opacity(0.09), location: 0.88),
                .init(color: .white.opacity(0.12), location: 1)
            ],
            startPoint: .top, endPoint: .bottom
        )
    }

    @ViewBuilder private var blurredBackdrop: some View {
        #if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                Color.clear.glassEffect(.clear, in: shape)
            } else {
                legacySurface
            }
        #else
            legacySurface
        #endif
    }

    private var legacySurface: some View {
        shape.fill(.thinMaterial)
    }
}

#if DEBUG
    struct VoicePenDictationHUD_Previews: PreviewProvider {
        static var previews: some View {
            VStack(spacing: 24) {
                VoicePenDictationHUD(bubble: nil, isRecording: true, waveformProvider: { SIMD4(repeating: 0) })
                VoicePenDictationHUD(
                    bubble: .caption(.init(provisional: "Давай обсудим")), isRecording: true, waveformProvider: { SIMD4(repeating: 0.3) })
                VoicePenDictationHUD(
                    bubble: .caption(.init(confirmed: "Давай обсудим это завтра утром, когда все будут ", provisional: "на связи")),
                    isRecording: true, waveformProvider: { SIMD4(repeating: 0.68) })
                VoicePenDictationHUD(
                    bubble: .caption(.init(provisional: String(repeating: "Строка\n", count: 99) + "Последние слова")),
                    isRecording: true, waveformProvider: { SIMD4(repeating: 1) })
                VoicePenDictationHUD(
                    bubble: .processing(.loadingModel, nil), isRecording: false, waveformProvider: { .zero }, cancelAction: {})
            }
            .padding(32)
            .background(.indigo.opacity(0.3))
        }
    }
#endif
