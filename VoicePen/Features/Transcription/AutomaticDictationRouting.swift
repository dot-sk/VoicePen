import Foundation

nonisolated enum DictationLanguagePolicy {
    static func language(_ probabilities: [String: Float], frames: Int) -> String? {
        guard frames >= 32_000, probabilities.values.allSatisfy({ (0...1).contains($0) }),
            abs(probabilities.values.reduce(0, +) - 1) < 0.001,
            let best = probabilities.max(by: { $0.value < $1.value }),
            best.key == "ru" || best.key == "en",
            best.value >= (frames < 80_000 ? 0.75 : 0.60)
        else { return nil }
        return best.key
    }

    static func speechOnly(_ samples: [Float]) -> [Float] {
        guard !samples.isEmpty, samples.allSatisfy(\.isFinite) else { return [] }
        let pcm = samples.prefix(80_000).map { min(1, max(-1, $0)) }
        let energies = stride(from: 0, to: pcm.count, by: 480).map { start -> Float in
            let frame = pcm[start..<min(start + 480, pcm.count)]
            let power = frame.reduce(Float.zero) { $0 + $1 * $1 } / Float(frame.count)
            return 10 * log10(power + 1e-12)
        }
        let threshold = max(-55, energies.sorted()[energies.count / 10] + 12)
        var speech = [Float]()
        var copiedThrough = 0
        for index in energies.indices where energies[index] > threshold {
            let start = max(copiedThrough, (index - 7) * 480)
            let end = min(pcm.count, (index + 8) * 480)
            speech.append(contentsOf: pcm[start..<end])
            copiedThrough = end
        }
        return speech
    }
}

@MainActor
struct AutomaticDictationRouting {
    nonisolated struct Route: Equatable, Sendable {
        let model: ModelManifestModel
        let detectedLanguage: String?
    }

    let selection: () -> RecognitionSelection
    let installed: () -> [ModelManifestModel]
    var timeout: Duration = .seconds(1)
    let detect: @Sendable (URL) async throws -> String?

    func route(audioURL: URL, fallback: ModelManifestModel) async throws -> Route? {
        try Task.checkCancellation()
        guard fallback.supportedLanguageCodes.contains("multilingual") else { return nil }
        let snapshot = selection()
        let models = installed()
        guard snapshot.modelID == fallback.id, models.contains(where: { $0.id == fallback.id }) else { return nil }
        let detected = try? await AsyncOperationTimeout.run(
            timeout: timeout, timeoutError: { TranscriptionError.transcriptionTimedOut },
            operation: { try await detect(audioURL) })
        try Task.checkCancellation()
        guard let detected, ["ru", "en"].contains(detected),
            let choice = snapshot.selectingLanguage(
                detected, models: models, recommendedID: fallback.id, installedIDs: Set(models.map(\.id))),
            let model = models.first(where: { $0.id == choice.modelID })
        else { return Route(model: fallback, detectedLanguage: nil) }
        return Route(model: model, detectedLanguage: detected)
    }
}
