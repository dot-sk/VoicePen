import Foundation

/// One instance per meeting. Input is aligned mono PCM at 16 kHz, off the capture callbacks.
nonisolated struct MeetingStreamingLeveler: Sendable {
    private struct Source: Sendable {
        private var energy = 0.0
        private var frames = 0
        private var reference = 0.0
        private var gain: Float = 1
        private var target: Float = 1

        mutating func balance(_ sample: Float) -> Float {
            energy += Double(sample) * Double(sample)
            frames += 1
            // A fixed 10 ms clock keeps packet boundaries inaudible. Ignore pauses
            // and let a louder syllable reduce the gain faster than a soft one raises it.
            if frames == 160 {
                let rms = sqrt(energy / Double(frames))
                if rms > 0.001 {
                    reference = max(rms, reference * 0.985)
                    target = MeetingSourceLevelNormalizer.gain(referenceRMS: reference)
                }
                frames = 0
                energy = 0
            }
            gain += (target - gain) * (target < gain ? 0.006 : 0.0004)
            return sample * gain
        }
    }

    private let enabled: Bool
    private var microphoneLevel = Source()
    private var systemLevel = Source()
    private var envelope: Float = 0

    init(enabled: Bool = true) {
        self.enabled = enabled
    }

    mutating func process(microphone: [Float], systemAudio: [Float]) -> [Float] {
        // Float resampling can overshoot full scale. Allow 12 dB of input headroom
        // so a transient does not invalidate an otherwise complete meeting.
        func valid(_ sample: Float) -> Bool { sample.isFinite && abs(sample) <= 4 }
        guard microphone.count == systemAudio.count,
            microphone.allSatisfy(valid), systemAudio.allSatisfy(valid)
        else { return [] }

        var output: [Float] = []
        output.reserveCapacity(microphone.count)
        for index in microphone.indices {
            let local = microphoneLevel.balance(microphone[index])
            let remote = systemLevel.balance(systemAudio[index])
            var sample = (local + remote) * 0.8
            if enabled {
                let magnitude = abs(sample)
                // Approximately 5 ms attack and 250 ms release, with up to 6 dB makeup.
                envelope += (magnitude - envelope) * (magnitude > envelope ? 0.0125 : 0.00025)
                sample *= 2 * sqrt(0.063 / max(0.063, envelope))
            }
            // A soft knee keeps the mix linear below 0.75 and bounds even simultaneous peaks.
            let excess = abs(sample) - 0.75
            if excess > 0 {
                sample = copysign(0.75 + 0.2 * excess / (0.2 + excess), sample)
            }
            output.append(sample)
        }
        return output
    }
}
