import Foundation

nonisolated enum MeetingQuietReason: Equatable, Sendable {
    case microphone, systemAudio, both, unavailable
}

nonisolated struct MeetingQuietPolicy {
    private var microphone = Source()
    private var system = Source()
    private var lastUpdate: TimeInterval?

    init() {}

    mutating func update(status: MeetingSourceStatus, now: TimeInterval) -> MeetingQuietReason? {
        if let lastUpdate, !(0...2).contains(now - lastUpdate) {
            self = Self()
        }
        lastUpdate = now
        guard !status.hasFailedSource else {
            self = Self()
            return nil
        }

        microphone.update(
            health: status.microphone, level: status.microphoneLevel,
            sample: status.microphoneSampleTime, threshold: 0.1, now: now)
        system.update(
            health: status.systemAudio, level: status.systemAudioLevel,
            sample: status.systemAudioSampleTime, threshold: 0.025, now: now)
        switch (microphone.quiet, system.quiet) {
        case (true, true): return .both
        case (true, false): return .microphone
        case (false, true): return .systemAudio
        case (false, false): return microphone.missing || system.missing ? .unavailable : nil
        }
    }

    private struct Source {
        var quiet = false
        var missing = false
        var quietSince: TimeInterval?
        var missingSince: TimeInterval?
        var firstActive: TimeInterval?
        var lastActive: TimeInterval?

        mutating func update(
            health: MeetingSourceHealth, level: Double?, sample: TimeInterval?,
            threshold: Double, now: TimeInterval
        ) {
            guard health == .capturing else {
                self = Self()
                return
            }
            guard let level, (0...1).contains(level), let sample, (0...2).contains(now - sample) else {
                let start = missingSince ?? now
                self = Self()
                missingSince = start
                missing = now - start >= 1800
                return
            }

            missingSince = nil
            missing = false
            if let lastActive, sample - lastActive > 2 {
                firstActive = nil
            }
            // Require distinct active samples at least a second apart, even across a window boundary.
            if level >= threshold {
                firstActive = firstActive ?? sample
                lastActive = sample
                if let firstActive, sample - firstActive >= 1 {
                    quietSince = nil
                    quiet = false
                    return
                }
            }
            let start = quietSince ?? now
            quietSince = start
            quiet = now - start >= 900
        }
    }
}
