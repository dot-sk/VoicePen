#if DEBUG
    import CryptoKit
    import Darwin
    import Foundation

    // Local experiment only. Neither the detector nor its weights are bundled with VoicePen.
    actor LocalTinyLID {
        private let directory: URL
        private var model: TinyLIDModel?

        init(directory: URL) {
            self.directory = directory
        }

        func detect(_ url: URL) throws -> String? {
            try Task.checkCancellation()
            let input = try MonoPCM.read(from: url, maximumFrames: 80_000)
            guard input.sampleRate == 16_000 else { return nil }
            let speech = DictationLanguagePolicy.speechOnly(input.samples)
            guard speech.count >= 32_000 else { return nil }
            if model == nil { model = try TinyLIDModel(directory: directory) }
            try Task.checkCancellation()
            guard let scores = model?.predict(speech) else { return nil }
            return DictationLanguagePolicy.language(scores, frames: speech.count)
        }
    }

    nonisolated private final class TinyLIDModel {
        private typealias Load = @convention(c) (UnsafeRawPointer?, Int) -> OpaquePointer?
        private typealias Free = @convention(c) (OpaquePointer) -> Void
        private typealias Count = @convention(c) (OpaquePointer) -> UInt32
        private typealias Code = @convention(c) (OpaquePointer, UInt32) -> UnsafePointer<CChar>?
        private typealias Predict = @convention(c) (OpaquePointer, UnsafePointer<Float>?, Int, UInt32, Int32, UnsafeMutablePointer<Float>?) -> Int32

        private let library: UnsafeMutableRawPointer
        private let handle: OpaquePointer
        private let free: Free
        private let run: Predict
        private let languages: [String]

        init?(directory: URL) throws {
            let data = try Data(contentsOf: directory.appendingPathComponent("tinylid.bin"))
            guard SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == "36d47bdbbb0280e9eb2c73342445dd6b89707ee768d3edd32b5c07275698fd27",
                let library = dlopen(directory.appendingPathComponent("liblid.dylib").path, RTLD_NOW | RTLD_LOCAL)
            else { return nil }
            guard let loadSymbol = dlsym(library, "tinylid_load"), let freeSymbol = dlsym(library, "tinylid_free"),
                let countSymbol = dlsym(library, "tinylid_num_languages"), let codeSymbol = dlsym(library, "tinylid_language"),
                let predictSymbol = dlsym(library, "tinylid_predict"),
                let handle = data.withUnsafeBytes({ unsafeBitCast(loadSymbol, to: Load.self)($0.baseAddress, $0.count) })
            else {
                dlclose(library)
                return nil
            }
            let count = unsafeBitCast(countSymbol, to: Count.self)(handle)
            let code = unsafeBitCast(codeSymbol, to: Code.self)
            let free = unsafeBitCast(freeSymbol, to: Free.self)
            let languages = (0..<count).compactMap { code(handle, $0).map { String(cString: $0) } }
            guard languages.count == count, Set(languages).count == count,
                languages.contains("ru"), languages.contains("en")
            else {
                free(handle)
                dlclose(library)
                return nil
            }
            self.library = library
            self.handle = handle
            self.free = free
            self.run = unsafeBitCast(predictSymbol, to: Predict.self)
            self.languages = languages
        }

        deinit {
            free(handle)
            dlclose(library)
        }

        func predict(_ samples: [Float]) -> [String: Float]? {
            var scores = [Float](repeating: 0, count: languages.count)
            guard run(handle, samples, samples.count, 16_000, 0, &scores) == 0 else { return nil }
            return Dictionary(uniqueKeysWithValues: zip(languages, scores))
        }
    }
#endif
