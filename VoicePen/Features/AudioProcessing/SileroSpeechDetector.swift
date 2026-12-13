import Foundation
import whisper

// whisper_vad_context owns mutable LSTM state and its score buffer. Reset on every recording.
nonisolated final class SileroSpeechDetector: @unchecked Sendable {
    private let modelURL: URL?
    private let lock = NSLock()
    private var context: OpaquePointer?

    init(modelURL: URL? = WhisperCppVoiceActivityDetection.bundledModelURL()) {
        self.modelURL = modelURL
    }

    deinit {
        if let context { whisper_vad_free(context) }
    }

    func containsSpeech(_ samples: [Float]) -> Bool? {
        evaluate(samples, decision: Self.decision)
    }

    func containsConfidentSpeech(_ samples: [Float]) -> Bool? {
        evaluate(Self.recoveryEvidence(samples), decision: Self.confidentDecision)
    }

    static func recoveryEvidence(_ samples: [Float]) -> [Float] {
        let peak = samples.reduce(Float.zero) { max($0, abs($1)) }
        guard peak > 0.0001, peak < 0.1 else { return samples }
        return samples.map { $0 * 5 }
    }

    private func evaluate(_ samples: [Float], decision: (UnsafeBufferPointer<Float>) -> Bool?) -> Bool? {
        guard let modelURL, !samples.isEmpty, let count = Int32(exactly: samples.count),
            samples.allSatisfy(\.isFinite)
        else { return nil }

        return lock.withLock {
            if context == nil {
                var params = whisper_vad_default_context_params()
                params.use_gpu = false
                params.n_threads = 1
                context = whisper_vad_init_from_file_with_params(modelURL.path, params)
            }
            guard let context, whisper_vad_detect_speech(context, samples, count),
                let buffer = whisper_vad_probs(context)
            else { return nil }
            let frames = Int(whisper_vad_n_probs(context))
            guard frames > 0 else { return nil }
            return decision(UnsafeBufferPointer(start: buffer, count: frames))
        }
    }

    static func confidentDecision(_ scores: some Collection<Float>) -> Bool? {
        guard !scores.isEmpty, scores.allSatisfy({ (0...1).contains($0) }) else { return nil }
        var consecutive = 0
        for score in scores {
            consecutive = score >= 0.9 ? consecutive + 1 : 0
            if consecutive >= 3 { return true }
        }
        return false
    }

    static func decision(_ scores: some Collection<Float>) -> Bool? {
        guard !scores.isEmpty, scores.allSatisfy({ (0...1).contains($0) }) else { return nil }
        return scores.contains { $0 >= 0.5 }
    }
}
