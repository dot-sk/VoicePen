import AVFoundation
import Foundation
import VoicePenGigaAM

private func milliseconds() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

@main struct SwitchProbe {
    static func main() async throws {
        let home = URL.homeDirectory.appendingPathComponent("Library/Application Support")
        let giga = home.appendingPathComponent("VoicePen Dev/Models/gigaam-v4-e2e-rnnt-q8_0/gigaam-v4-e2e-rnnt-Q8_0.gguf")
        let nemotron = URL(fileURLWithPath: ".local/lid/ggml/en.gguf")
        struct Entry: Decodable {
            let label: String
            let path: String
        }
        let entries = try JSONDecoder().decode([Entry].self, from: Data(contentsOf: URL(fileURLWithPath: ".local/lid/sample.json")))
        func audio(_ language: String) throws -> URL {
            for entry in entries where entry.label == language {
                let url = URL(fileURLWithPath: entry.path)
                if (48000...96000).contains(try AVAudioFile(forReading: url).length) { return url }
            }
            throw CocoaError(.fileNoSuchFile)
        }
        if CommandLine.arguments.contains("--nemotron-only") {
            try await testNemotron(nemotron, audio("en"))
            return
        }
        let ru = try AVAudioFile(forReading: audio("ru"))
        let en = try audio("en")
        let buffer = AVAudioPCMBuffer(pcmFormat: ru.processingFormat, frameCapacity: AVAudioFrameCount(ru.length))!
        try ru.read(into: buffer)
        print("frames", ru.length, try AVAudioFile(forReading: en).length)
        for _ in 0..<4 {
            try testNative(giga, buffer, name: "GigaAM", timestamps: true)
            if !CommandLine.arguments.contains("--giga-only") { try await testNemotron(nemotron, en) }
            fflush(stdout)
        }
        try testNative(giga, buffer, name: "GigaAM", timestamps: true)
    }

    static func testNative(_ url: URL, _ audio: AVAudioPCMBuffer, name: String, timestamps: Bool) throws {
        var params = transcribe_model_load_params()
        transcribe_model_load_params_init(&params)
        params.backend = TRANSCRIBE_BACKEND_METAL
        var model: OpaquePointer?
        let start = milliseconds()
        guard transcribe_model_load_file(url.path, &params, &model) == TRANSCRIBE_OK else { throw CocoaError(.fileReadUnknown) }
        defer { transcribe_model_free(model) }
        let ready = milliseconds()
        var timings: [Int] = []
        for _ in 0..<4 {
            let time = milliseconds()
            var session: OpaquePointer?
            var config = transcribe_session_params()
            transcribe_session_params_init(&config)
            config.n_threads = 4
            guard transcribe_session_init(model, &config, &session) == TRANSCRIBE_OK else { throw CocoaError(.fileReadUnknown) }
            defer { transcribe_session_free(session) }
            var run = transcribe_run_params()
            transcribe_run_params_init(&run)
            run.timestamps = timestamps ? TRANSCRIBE_TIMESTAMPS_TOKEN : TRANSCRIBE_TIMESTAMPS_NONE
            guard transcribe_run(session, audio.floatChannelData![0], Int32(audio.frameLength), &run) == TRANSCRIBE_OK else { throw CocoaError(.fileReadUnknown) }
            timings.append(Int(milliseconds() - time))
        }
        print(name, Int(ready - start), timings)
    }

    static func testNemotron(_ model: URL, _ audio: URL) async throws {
        let file = try AVAudioFile(forReading: audio)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        try testNative(model, buffer, name: "Nemotron", timestamps: false)
    }
}
