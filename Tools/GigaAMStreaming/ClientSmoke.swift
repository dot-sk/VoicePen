import AVFoundation
import AppKit
import Foundation
import SwiftUI

@testable import VoicePenCore

@main
struct ClientSmoke {
    @MainActor static func main() async throws {
        let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
        let manifest = try JSONDecoder().decode(ModelManifest.self, from: Data(contentsOf: root.appendingPathComponent("VoicePen/Resources/model-manifest.json")))
        guard let model = manifest.compatibleModels.first(where: { $0.id == TranscribeNativeContext.modelID }) else { throw TranscribeError.incompatibleModel }
        let paths = AppPaths(applicationSupportDirectory: root.appendingPathComponent(".local/stream-test-\(UUID().uuidString)"))
        let files = FileManager.default
        try files.createDirectory(at: paths.userModelDirectory(for: model.id), withIntermediateDirectories: true)
        defer { try? files.removeItem(at: paths.applicationSupportDirectory) }
        try files.linkItem(
            at: root.appendingPathComponent(".local/asr-quality/v4-probe/v4-Q8_0.gguf"), to: paths.userModelFile(for: model.id, fileName: model.localArtifactFileName))
        try JSONEncoder().encode(TranscribeInstallationIdentity(model: model)).write(to: paths.userModelCompletionMarker(for: model.id))
        let meeting = CommandLine.arguments.contains("--meeting")
        let fixture = meeting ? "dots" : "ru"
        let data = try Data(contentsOf: root.appendingPathComponent(".local/gigaam-stream-native/\(fixture).pcm"))
        let pcm = data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        if CommandLine.arguments.contains("--test-overlay") { try await checkOverlay() }
        if CommandLine.arguments.contains("--pipeline") { return try await runPipeline(paths: paths, model: model, pcm: pcm) }
        let native = TranscribeTranscriptionClient(paths: paths)
        let router = RoutingTranscriptionClient(modelProvider: { model }, whisperCppClient: native, nativeClient: native)
        let prepared = try await router.prepareTranscription()
        if meeting {
            return try await replayMeeting(native: native, model: model, pcm: pcm)
        }
        guard let denoiser = RNNoiseAudioDenoiser(modelURL: RNNoiseAudioDenoiser.bundledModelURL()) else { throw TranscribeError.invalidAudio }
        var controls: [Int: String] = [:]
        for (size, enabled) in [(997, false), (997, true), (1600, false), (1600, true)] {
            let clock = ContinuousClock()
            let setup = clock.now
            let preview = enabled ? DictationPreview() : nil
            guard let stream = router.makeDictationStream(preview: preview) else { throw TranscribeError.unsupportedOptions }
            let suppression = size == 1600
            let source = try MicrophoneSourceSession(
                inputFormat: AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)!,
                denoiser: suppression ? denoiser : nil, meter: LiveRecordingMeter(), dictationStream: stream,
                onRaw: { _ in }, onFailure: { stream.cancel() })
            let origin = clock.now
            let first = Task { @MainActor () -> Duration? in
                guard let preview else { return nil }
                for await draft in preview.updates where !draft.isEmpty { return origin.duration(to: clock.now) }
                return nil
            }
            for start in stride(from: 0, to: pcm.count, by: size) {
                let end = min(start + size, pcm.count)
                let buffer = try MonoPCM(samples: Array(pcm[start..<end]), sampleRate: 16_000).makeBuffer()
                try await clock.sleep(until: origin.advanced(by: .seconds(Double(end) / 16_000)))
                source.append(buffer)
            }
            let released = clock.now
            preview?.invalidate()
            let processed = try source.finish()
            guard (processed != nil) == suppression, source.writtenFrames == pcm.count else { throw TranscribeError.invalidAudio }
            guard let result = try await stream.finish(for: prepared.selectedModel, expectedSamples: pcm.count, language: "auto"),
                result.modelMetadata?.modelId == model.id, !result.text.isEmpty
            else { throw TranscribeError.incompleteOutput }
            let final = released.duration(to: clock.now)
            let firstDraft = await first.value
            if enabled {
                guard let firstDraft, firstDraft < origin.duration(to: released), controls[size] == result.text else {
                    throw TranscribeError.incompleteOutput
                }
            } else {
                controls[size] = result.text
            }
            print(
                "GigaAM Swift stream OK, setup=\(setup.duration(to: origin)), firstDraft=\(String(describing: firstDraft)), end-to-final=\(final), rnnoise=\(suppression), packet=\(size), frames=\(pcm.count), words=\(result.text.split(separator: " ").count)"
            )
        }
    }

    static func replayMeeting(native: TranscribeTranscriptionClient, model: ModelManifestModel, pcm: [Float]) async throws {
        var mixer = try IncrementalMeetingMixer(gains: [.microphone: 1, .systemAudio: 1], scale: 1)
        let (packets, input) = AsyncStream<[Float]>.makeStream(bufferingPolicy: .bufferingOldest(32))
        let consumer = Task {
            try await native.stream(model: model, packets: packets, preview: nil, meeting: true)
        }
        defer {
            input.finish()
            consumer.cancel()
        }
        let clock = ContinuousClock()
        let start = clock.now
        func emit(_ samples: [Float]) throws {
            guard case .enqueued = input.yield(samples) else { throw TranscribeError.resourceExhausted }
        }
        for offset in stride(from: 0, to: pcm.count, by: 1_600) {
            let end = min(offset + 1_600, pcm.count)
            try await clock.sleep(until: start.advanced(by: .seconds(Double(end) / 16_000)))
            let active: MeetingSourceKind = offset < pcm.count / 2 ? .microphone : .systemAudio
            try mixer.append(Array(pcm[offset..<end]), source: active, at: offset, emit: emit)
            try mixer.silence(offset..<end, source: active == .microphone ? .systemAudio : .microphone, emit: emit)
        }
        try mixer.verifyCoverage(sampleCount: pcm.count)
        let stopped = clock.now
        input.finish()
        let result = try await consumer.value
        let words = result.segments.flatMap(\.words)
        guard result.executionDiagnostics?.inputSampleCount == pcm.count, !words.isEmpty,
            zip(words, words.dropFirst()).allSatisfy({ $0.startTime <= $1.startTime }),
            let first = words.first, let last = words.last, first.startTime < 2,
            last.endTime > Double(pcm.count) / 16_000 - 2
        else { throw TranscribeError.incompleteOutput }
        print(
            "Meeting replay frames=\(mixer.committed), peak=\(mixer.highWaterMark), words=\(words.count), first=\(first.startTime), last=\(last.endTime), tail=\(stopped.duration(to: clock.now))"
        )
    }

    @MainActor static func checkOverlay() async throws {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 280, height: 48), styleMask: [.titled], backing: .buffered, defer: false)
        let field = NSTextField(string: "Disposable focus check")
        window.contentView = field
        window.center()
        window.makeKeyAndOrderFront(nil)
        defer { window.orderOut(nil) }
        field.selectText(nil)
        guard let editor = field.currentEditor() else { throw TranscribeError.incompleteOutput }
        editor.selectedRange = NSRange(location: 2, length: 4)
        let clipboardVersion = NSPasteboard.general.changeCount
        let keyWindow = app.keyWindow
        let overlay = BottomOverlayWindowController(recordingWaveformProvider: { .zero })
        var cancelled = false
        overlay.onCancelTranscription = { cancelled = true }
        overlay.show(.recordingStarting)
        guard let panel = app.windows.first(where: { $0 is NSPanel && $0.isVisible }), panel.ignoresMouseEvents else {
            throw TranscribeError.incompleteOutput
        }
        let anchor = panel.frame
        overlay.show(.recording)
        defer { overlay.hide(after: 0) }
        let examples = [
            "", "Важно различать глаголы", "Давай обсудим это завтра утром, когда все будут на связи",
            String(repeating: "слово English 👩🏽‍💻 ", count: 45) + "последние слова",
            String(repeating: "я", count: 600) + "конец", String(repeating: "строка\n", count: 99) + "сотая строка", "Да", ""
        ]
        for (index, draft) in examples.enumerated() {
            overlay.updatePreview(draft)
            try await Task.sleep(for: .milliseconds(250))
            guard panel.isVisible, panel.ignoresMouseEvents, panel.frame == anchor, app.keyWindow === keyWindow,
                let view = panel.contentView
            else { throw TranscribeError.incompleteOutput }
            if CommandLine.arguments.contains("--render-examples") {
                try render(view, name: String(index))
            }
            guard window.firstResponder === editor, editor.selectedRange == NSRange(location: 2, length: 4),
                field.stringValue == "Disposable focus check", NSPasteboard.general.changeCount == clipboardVersion
            else { throw TranscribeError.incompleteOutput }
        }
        overlay.updatePreview("Последняя гипотеза")
        try await Task.sleep(for: .milliseconds(200))
        overlay.updatePreview("")
        overlay.update(.transcribing(stage: .loadingModel, progress: nil))
        try await Task.sleep(for: .milliseconds(250))
        guard panel.frame == anchor, !panel.ignoresMouseEvents, let content = panel.contentView else { throw TranscribeError.incompleteOutput }
        if CommandLine.arguments.contains("--render-examples") { try render(content, name: "processing") }
        try pressCancel(in: panel)
        try await Task.sleep(for: .milliseconds(150))
        guard cancelled else { throw TranscribeError.incompleteOutput }
        for (name, state) in [
            ("progress", OverlayState.transcribing(stage: .transcribing, progress: 0.6)),
            ("done", .done(message: "Inserted")), ("error", .error(message: "Test error"))
        ] {
            overlay.update(state)
            overlay.updatePreview("late")
            try await Task.sleep(for: .milliseconds(200))
            guard panel.frame == anchor, panel.ignoresMouseEvents == !state.isInteractive
            else { throw TranscribeError.incompleteOutput }
            if CommandLine.arguments.contains("--render-examples") { try render(content, name: name) }
        }
        if CommandLine.arguments.contains("--render-examples") {
            try await renderVariants(anchor: anchor)
        }
        print("Overlay anchor, interaction, focus, selection and clipboard OK, displays=\(NSScreen.screens.count)")
    }

    @MainActor static func pressCancel(in panel: NSWindow) throws {
        // Target only the trailing Cancel button in this disposable window.
        let point = NSPoint(x: panel.frame.width / 2 + 60, y: panel.frame.height / 2 + 12)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            guard
                let event = NSEvent.mouseEvent(
                    with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                    windowNumber: panel.windowNumber, context: nil, eventNumber: 1, clickCount: 1, pressure: 1)
            else { throw TranscribeError.incompleteOutput }
            panel.sendEvent(event)
        }
    }

    @MainActor static func render(_ view: NSView, name: String) throws {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { throw TranscribeError.incompleteOutput }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        let output = URL(fileURLWithPath: CommandLine.arguments[0]).deletingLastPathComponent()
        guard let data = bitmap.representation(using: .png, properties: [:]) else { throw TranscribeError.incompleteOutput }
        try data.write(to: output.appendingPathComponent("example-\(name).png"))
    }

    @MainActor static func renderVariants(anchor: CGRect) async throws {
        let panel = NSPanel(contentRect: anchor, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.ignoresMouseEvents = true
        panel.level = .floating
        defer { panel.orderOut(nil) }
        let caption = DictationCaption(confirmed: "Давай обсудим это завтра утром, когда все будут ", provisional: "на связи")
        for (name, dark, opaque, high) in [
            ("color", false, false, false), ("light", false, false, false), ("dark", true, false, false),
            ("opaque", true, true, false), ("contrast", true, false, true)
        ] {
            let view = NSHostingView(
                rootView: Group {
                    if opaque || high {
                        OverlayBubbleView(content: .caption(caption), opaque: opaque, increasedContrast: high)
                    } else {
                        VoicePenDictationHUD(bubble: .caption(caption), isRecording: true, waveformProvider: { SIMD4(repeating: 1) })
                    }
                }
                .frame(width: anchor.width, height: anchor.height)
                .background {
                    if name == "color" {
                        LinearGradient(colors: [.indigo, .teal, .orange], startPoint: .topLeading, endPoint: .bottomTrailing)
                    } else {
                        dark ? Color.black : Color.white
                    }
                }
                .environment(\.colorScheme, dark ? .dark : .light))
            panel.contentView = view
            panel.orderFrontRegardless()
            try await Task.sleep(for: .milliseconds(350))
            try render(view, name: name)
        }
    }
}
