import Foundation
import XCTest

@testable import VoicePen

final class NemotronHostedIntegrationTests: XCTestCase {
    @MainActor
    func testEnglishReleaseAcceptance() async throws {
        guard let directory = ProcessInfo.processInfo.environment["VOICEPEN_ENGLISH_ACCEPTANCE"] else {
            throw XCTSkip("No public English acceptance corpus configured")
        }
        let root = URL(fileURLWithPath: directory, isDirectory: true)
        let manifest = try LocalModelManifestStore().loadManifest()
        let model = try XCTUnwrap(manifest.compatibleModels.first { $0.backendKind == .nemotron })
        let path = root.appendingPathComponent("en.gguf").path
        let references = try JSONDecoder().decode([String: String].self, from: Data(contentsOf: root.appendingPathComponent("refs.json")))
        XCTAssertEqual(references.count, 73)
        let files = references.keys.sorted()
        let reader = AVFoundationMeetingAudioFileIO()
        let temporary = FileManager.default.temporaryDirectory.appendingPathComponent("english-check-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let paths = AppPaths(applicationSupportDirectory: temporary)
        try FileManager.default.createDirectory(at: paths.userModelDirectory(for: model.id), withIntermediateDirectories: true)
        try FileManager.default.linkItem(at: URL(fileURLWithPath: path), to: paths.userModelFile(for: model.id, fileName: model.localArtifactFileName))
        try JSONEncoder().encode(TranscribeInstallationIdentity(model: model)).write(to: paths.userModelCompletionMarker(for: model.id))
        var loads = [Double]()
        var times = [Double]()
        var words = 0
        var edits = 0
        for cycle in 0..<4 {
            let start = ProcessInfo.processInfo.systemUptime
            let client = TranscribeTranscriptionClient(paths: paths)
            let prepared = try await client.prepareTranscription(model: model, decodingProfile: .standard)
            func recognize(_ url: URL) async throws -> TranscriptionClientResult {
                try await prepared.transcribe(.init(audioURL: url, glossaryPrompt: "", language: "en"))
            }
            func recognizeSamples(_ input: [Float]) async throws -> TranscriptionClientResult {
                let url = temporary.appendingPathComponent("signal.wav")
                try MonoPCM(samples: input, sampleRate: 16_000).write(to: url)
                let result = try await recognize(url)
                XCTAssertEqual(result.executionDiagnostics?.inputSampleCount, input.count)
                return result
            }
            loads.append((ProcessInfo.processInfo.systemUptime - start) * 1000)
            for name in files.prefix(cycle == 0 ? files.count : 1) {
                let before = ProcessInfo.processInfo.systemUptime
                let url = root.appendingPathComponent("fixtures/" + name)
                let result = try await recognize(url)
                if cycle == 0 {
                    times.append((ProcessInfo.processInfo.systemUptime - before) * 1000)
                    let expected = tokens(try XCTUnwrap(references[name]))
                    words += expected.count
                    edits += distance(expected, tokens(result.text))
                }
                XCTAssertTrue(result.executionDiagnostics?.nativeBackend.hasPrefix("MTL") == true)
                XCTAssertFalse(result.text.isEmpty)
            }
            guard cycle == 0 else { continue }
            for (folder, count, minimum) in [("words", 96, 92), ("independent", 160, 150), ("conditioned", 251, 241)] {
                let urls = try FileManager.default.contentsOfDirectory(
                    at: root.appendingPathComponent(folder + "/fixtures"), includingPropertiesForKeys: nil
                ).filter { $0.pathExtension == "wav" }.sorted { $0.lastPathComponent < $1.lastPathComponent }
                XCTAssertEqual(urls.count, count)
                var correct = 0
                var empty = 0
                for url in urls {
                    let result = try await recognize(url)
                    let label = String(url.lastPathComponent.split(separator: "-").dropLast().last ?? "")
                    if tokens(result.text) == [label] { correct += 1 }
                    if result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { empty += 1 }
                }
                print("English acceptance \(folder) correct=\(correct)/\(count) empty=\(empty)")
                XCTAssertGreaterThanOrEqual(correct, minimum)
            }
            let negatives = try FileManager.default.contentsOfDirectory(
                at: root.appendingPathComponent("noise"), includingPropertiesForKeys: nil
            ).filter { $0.pathExtension == "f32" }
            XCTAssertEqual(negatives.count, 441)
            var falseTexts = 0
            for file in negatives {
                let bytes = try Data(contentsOf: file)
                let samples = bytes.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
                let result = try await recognizeSamples(samples)
                if !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { falseTexts += 1 }
            }
            print("English acceptance negative controls with text=\(falseTexts)/\(negatives.count)")
            XCTAssertEqual(falseTexts, 0)
            for word in ["two", "three"] {
                let source = try reader.readMonoSamples(from: root.appendingPathComponent("short/fixtures/" + word + ".wav"), targetSampleRate: 16_000)
                for samples in [source, source + [Float](repeating: 0, count: max(0, 35_840 - source.count))] {
                    let result = try await recognizeSamples(samples)
                    let actual = tokens(result.text)
                    XCTAssertTrue(actual == [word] || actual == [word == "two" ? "2" : "3"])
                    XCTAssertEqual(result.executionDiagnostics?.inputSampleCount, samples.count)
                }
            }
            for count in [8000, 35_840, 71_680] {
                let result = try await recognizeSamples([Float](repeating: 0, count: count))
                XCTAssertTrue(result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        print("English acceptance edits=\(edits)/\(words) loads_ms=\(loads) times_ms=\(times)")
        XCTAssertEqual(words, 1150)
        XCTAssertLessThanOrEqual(edits, 57)
        XCTAssertLessThan(loads.dropFirst().sorted()[1], 22_258)
    }

    private func tokens(_ text: String) -> [String] {
        text.lowercased().filter { $0 != "'" && $0 != "’" }
            .split { !$0.isASCII || !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    private func distance(_ expected: [String], _ actual: [String]) -> Int {
        var row = Array(0...actual.count)
        for (wordIndex, word) in expected.enumerated() {
            var next = [wordIndex + 1]
            for (tokenIndex, token) in actual.enumerated() {
                next.append(min(next[tokenIndex] + 1, row[tokenIndex + 1] + 1, row[tokenIndex] + (word == token ? 0 : 1)))
            }
            row = next
        }
        return row[actual.count]
    }
}

extension NemotronHostedIntegrationTests {
    @MainActor
    func testVerifiedReplacementInApplicationBundle() async throws {
        guard let directory = ProcessInfo.processInfo.environment["VOICEPEN_ENGLISH_ACCEPTANCE"] else {
            throw XCTSkip("No model fixture configured")
        }
        let manifest = try LocalModelManifestStore().loadManifest()
        let model = try XCTUnwrap(manifest.compatibleModels.first { $0.backendKind == .nemotron })
        XCTAssertNotNil(model.remoteFile)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("english-upgrade-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let paths = AppPaths(applicationSupportDirectory: root)
        let modelDirectory = paths.userModelDirectory(for: model.id)
        try FileManager.default.createDirectory(at: modelDirectory, withIntermediateDirectories: true)
        let legacy = modelDirectory.appendingPathComponent("metadata.json")
        let unrelated = modelDirectory.appendingPathComponent("keep")
        try Data("legacy".utf8).write(to: legacy)
        try Data("keep".utf8).write(to: unrelated)
        XCTAssertFalse(model.isInstalled(paths: paths))
        let file = URL(fileURLWithPath: directory).appendingPathComponent("en.gguf")
        let client = TranscribeModelDownloadClient(paths: paths, assetDownloader: HostedEnglishDownload(source: file))
        _ = try await client.downloadModel(model) { _ in }
        XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
        XCTAssertEqual(try Data(contentsOf: unrelated), Data("keep".utf8))
        XCTAssertTrue(model.isInstalled(paths: AppPaths(applicationSupportDirectory: root)))
        let transcriber = TranscribeTranscriptionClient(paths: paths)
        let request = TranscriptionRequest(
            audioURL: URL(fileURLWithPath: directory).appendingPathComponent("fixtures/000.wav"),
            glossaryPrompt: "", language: "en")
        let result = try await transcriber.transcribe(request, model: model, decodingProfile: .standard)
        XCTAssertFalse(result.text.isEmpty)
        await transcriber.releaseResources(except: nil)
    }
}

nonisolated private struct HostedEnglishDownload: ModelAssetDownloading {
    let source: URL

    func download(_ asset: ModelAssetRemoteFile, to destinationURL: URL, label: String, progress: @escaping @Sendable (Double?) -> Void) async throws {
        try FileManager.default.copyItem(at: source, to: destinationURL)
    }
}
