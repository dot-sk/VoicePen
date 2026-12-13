import Foundation

@_cdecl("prepare_audio")
public func prepareAudio(_ input: UnsafePointer<Float>, _ count: Int, _ result: UnsafeMutablePointer<Float>, _ info: UnsafeMutablePointer<Int>) {
    let source = Array(UnsafeBufferPointer(start: input, count: count))
    let pcm = WhisperOptimalAudioProcessor().process(samples: source, sampleRate: 16_000)
    result.update(from: pcm, count: count)
    let energies = stride(from: 0, to: count, by: 480).map { start -> Float in
        let frame = pcm[start..<min(start + 480, count)]
        return 10 * log10(frame.reduce(Float.zero) { $0 + $1 * $1 } / Float(frame.count) + 1e-12)
    }
    let db = max(-55, energies.sorted()[energies.count / 10] + 12)
    info[0] = energies.contains { $0 > db } ? 1 : 0
    info[1] = AudioSilenceTrimmer.containsSpeech(samples: pcm, sampleRate: 16_000, threshold: pow(10, db / 20), minimumSpeechDuration: 0.16) ? 1 : 0
    if let analysis = AudioSilenceTrimmer.analyze(samples: pcm, sampleRate: 16_000, minimumSpeechDuration: 0.16) {
        let range = analysis.trimRange(sampleCount: count, sampleRate: 16_000) ?? 0..<count
        info[2] = range.lowerBound
        info[3] = range.upperBound
    } else {
        info[2] = 0
        info[3] = 0
    }
}

@_cdecl("classify_text")
public func classifyText(_ input: UnsafePointer<CChar>) -> Int32 {
    let raw = String(cString: input).trimmed
    if raw.isEmpty { return 0 }
    let cleaned = TranscriptionPostFilter.sanitize(raw)
    if cleaned.isEmpty { return 1 }
    return cleaned.contains { $0.isLetter || $0.isNumber } ? 3 : 2
}
