import SwiftUI

struct ListeningMicrophoneIndicatorView: View {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorSchemeContrast) private var contrast
    let waveformProvider: RecordingWaveformProvider
    var captureStart: ContinuousClock.Instant?

    var body: some View {
        let solid = opaque || contrast == .increased
        HStack(spacing: 0) {
            RecordingLevelBarLayerView(waveformProvider: waveformProvider)
                .id(captureStart)
                .frame(width: 25, height: 22)
                .accessibilityLabel("VoicePen is listening")
            if let captureStart {
                CaptureTimeLabel(start: captureStart)
                    .id(captureStart)
            }
        }
        .fixedSize()
        .padding(.horizontal, 12)
        .frame(height: 33)
        .background {
            if solid {
                Capsule().fill(Color.black)
            } else {
                OverlayBubbleSurface(shape: Capsule(), solid: false)
            }
        }
        .environment(\.colorScheme, .dark)
        .accessibilityElement(children: .combine)
    }
}

private struct CaptureTimeLabel: View {
    let start: ContinuousClock.Instant
    @State private var label: String?

    var body: some View {
        Text(label ?? "")
            .font(.system(size: 13, weight: .medium).monospacedDigit())
            .foregroundStyle(.white)
            .padding(.leading, label == nil ? 0 : 8)
            .accessibilityHidden(label == nil)
            .task(id: start) {
                let clock = ContinuousClock()
                var next = start + .seconds(30)
                while !Task.isCancelled {
                    do {
                        try await clock.sleep(until: next)
                    } catch {
                        return
                    }
                    let now = clock.now
                    label = OverlayViewModel.elapsedLabel(since: start, at: now)
                    next = start + .seconds(start.duration(to: now).components.seconds + 1)
                }
            }
    }
}

private struct RecordingLevelBarLayerView: NSViewRepresentable {
    let waveformProvider: RecordingWaveformProvider

    func makeNSView(context: Context) -> RecordingLevelBarNSView {
        let view = RecordingLevelBarNSView()
        view.waveformProvider = waveformProvider
        return view
    }

    func updateNSView(_ nsView: RecordingLevelBarNSView, context: Context) {
        nsView.waveformProvider = waveformProvider
    }
}

@MainActor
private final class RecordingLevelBarNSView: NSView {
    private let bars = (0..<4).map { _ in CALayer() }
    private var displayLink: CADisplayLink?
    private var displayedLevels = SIMD4<Double>.zero
    private var lastFrameTime: CFTimeInterval?
    var waveformProvider: RecordingWaveformProvider = { .zero }

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setupLayers()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        setupLayers()
    }

    override func layout() {
        super.layout()
        updateBars()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()

        if window == nil {
            stopAnimating()
        } else {
            startAnimating()
        }
    }

    private func startAnimating() {
        guard displayLink == nil, window != nil else { return }

        let displayLink = displayLink(target: self, selector: #selector(displayFrame(_:)))
        displayLink.add(to: .main, forMode: .common)
        self.displayLink = displayLink
    }

    private func stopAnimating() {
        displayLink?.invalidate()
        displayLink = nil
        lastFrameTime = nil
    }

    private func setupLayers() {
        wantsLayer = true
        layer?.masksToBounds = false

        for bar in bars {
            bar.backgroundColor = NSColor(srgbRed: 1, green: 0.698, blue: 0.592, alpha: 1).cgColor
            bar.cornerRadius = 2
            layer?.addSublayer(bar)
        }
    }

    @objc
    private func displayFrame(_ displayLink: CADisplayLink) {
        let previousFrameTime = lastFrameTime ?? (displayLink.timestamp - displayLink.duration)
        let measuredDelta = displayLink.timestamp - previousFrameTime
        let deltaTime = max(
            1.0 / 240.0,
            min(1.0 / 30.0, measuredDelta > 0 ? measuredDelta : displayLink.duration)
        )
        lastFrameTime = displayLink.timestamp

        let target = waveformProvider()
        for index in bars.indices {
            let delta = target[index] - displayedLevels[index]
            let timeConstant = delta > 0 ? 0.018 : 0.032
            let response = 1 - exp(-deltaTime / timeConstant)
            displayedLevels[index] += abs(delta) < 0.002 ? delta : delta * response
        }
        updateBars()
    }

    private func updateBars() {
        guard bounds.width > 0, bounds.height > 0 else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for (index, bar) in bars.enumerated() {
            let height = 4 + 17 * displayedLevels[index]
            bar.bounds = CGRect(x: 0, y: 0, width: 4, height: height)
            bar.position = CGPoint(x: bounds.midX + (CGFloat(index) - 1.5) * 7, y: bounds.midY)
        }
        CATransaction.commit()
    }
}

struct RecordingWaveformView: View {
    @State private var animate = false

    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<5, id: \.self) { index in
                Capsule()
                    .frame(
                        width: 4,
                        height: animate ? CGFloat(14 + index * 3) : CGFloat(8 + index)
                    )
                    .animation(
                        .easeInOut(duration: 0.45)
                            .repeatForever()
                            .delay(Double(index) * 0.08),
                        value: animate
                    )
            }
        }
        .frame(height: 30)
        .onAppear {
            animate = true
        }
    }
}
