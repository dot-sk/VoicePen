import AVFoundation
import AppKit
import Foundation

@testable import VoicePenCore

// Live recorder with a deterministic microphone. Start is acknowledged on the first 10 ms buffer.
private final class ReplayCapture: CoreAudioMicrophoneCapturing, @unchecked Sendable {
    let inputFormat = AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!
    var isPrepared = true
    let pcm: [Float]
    private var send: (@Sendable (AVAudioPCMBuffer) -> Void)?

    init(pcm: [Float]) { self.pcm = pcm }
    func prepare() throws {}
    func teardown() {}
    func stop() { send = nil }
    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        send = onBuffer
        try feed(0..<160)
    }

    func feed(_ range: Range<Int>) throws {
        send?(try MonoPCM(samples: Array(pcm[range]), sampleRate: 16_000).makeBuffer())
    }
}

@MainActor
private final class ReplayTarget: TextInsertionClient, OverlayPresenter {
    let field = NSTextField(string: "")
    let overlay = BottomOverlayWindowController()
    var inserted = 0
    var firstDisplay: ContinuousClock.Instant?

    func insert(_ text: String, action: TextInsertionAction) {
        field.stringValue = text
        inserted += 1
    }

    func show(_ state: OverlayState) { overlay.show(state) }
    func update(_ state: OverlayState) { overlay.update(state) }
    func hide(after delay: TimeInterval) { overlay.hide(after: delay) }

    func updatePreview(_ text: String) {
        overlay.updatePreview(text)
        if firstDisplay == nil, !text.isEmpty {
            NSApp.windows.first(where: { $0 is NSPanel && $0.isVisible })?.displayIfNeeded()
            firstDisplay = .now
        }
    }
}

extension ClientSmoke {
    @MainActor static func runPipeline(paths: AppPaths, model: ModelManifestModel, pcm: [Float]) async throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let native = TranscribeTranscriptionClient(
            paths: paths,
            readSamples: { _ in
                // A batch fallback must fail this check, even if it would return identical text.
                throw TranscribeError.incompleteOutput
            })
        let router = RoutingTranscriptionClient(modelProvider: { model }, whisperCppClient: native, nativeClient: native)
        _ = try await router.prepareTranscription()
        let root = paths.applicationSupportDirectory
        let detector = SileroSpeechDetector()
        let preprocessor = LiveAudioPreprocessingClient(outputDirectory: root, detectSpeech: { detector.containsSpeech($0) })
        let dictionary = DictionaryStore(dictionaryURL: root.appendingPathComponent("smoke.sqlite"))
        let clock = ContinuousClock()
        var baseline: String?
        for index in 0..<3 {
            let capture = ReplayCapture(pcm: pcm)
            let recorder = LiveAudioRecordingClient(tempDirectory: root, microphoneCapture: capture)
            let target = ReplayTarget()
            let pipeline = DictationPipeline(
                recorder: recorder, audioPreprocessor: preprocessor, transcriber: router, dictionaryStore: dictionary,
                inserter: target, overlay: target, developerModesEnabledProvider: { false })
            let start = clock.now
            try await pipeline.start()
            let ready = clock.now
            for index in stride(from: 160, to: pcm.count, by: 160) {
                try await clock.sleep(until: ready.advanced(by: .seconds(Double(index) / 16_000)))
                try capture.feed(index..<min(index + 160, pcm.count))
            }
            let release = clock.now
            guard target.inserted == 0, target.field.stringValue.isEmpty,
                target.firstDisplay != nil
            else { throw TranscribeError.incompleteOutput }
            let result = try await pipeline.stopAndProcess(releasedAt: release)
            guard target.inserted == 1, result.finalText == target.field.stringValue, !result.finalText.isEmpty,
                let latency = result.timings?.releaseToInsertion
            else { throw TranscribeError.incompleteOutput }
            if let baseline, result.finalText != baseline { throw TranscribeError.incompleteOutput }
            baseline = result.finalText
            let first = target.firstDisplay.map { start.duration(to: $0) }
            print(
                "Pipeline OK, warmup=\(index == 0), preview=automatic, startup=\(start.duration(to: ready)), firstDisplay=\(String(describing: first)), releaseToInsertion=\(latency)s"
            )
            try await clock.sleep(for: .milliseconds(350))
        }
    }
}
