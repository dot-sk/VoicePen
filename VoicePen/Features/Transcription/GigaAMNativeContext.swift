import Foundation

#if canImport(VoicePenGigaAM)
    import VoicePenGigaAM
#endif

nonisolated enum GigaAMNativeContext {
    static let packageID = "voicepen-gigaam-v4-1"
    static let modelID = VoicePenConfig.gigaAMModelId

    static func checkStatus(_ status: Int32) throws {
        switch status {
        case 0: return
        case 4, 5, 6: throw GigaAMError.incompatibleModel
        case 7: throw GigaAMError.resourceExhausted
        case 8: throw GigaAMError.metalUnavailable
        case 9, 21: throw GigaAMError.invalidAudio
        case 10...12, 15, 16, 20: throw GigaAMError.unsupportedOptions
        case 13: throw CancellationError()
        case 17: throw GigaAMError.inputTooLong
        case 18, 19: throw GigaAMError.incompleteOutput
        default: throw GigaAMError.nativeStatus(status)
        }
    }

    static func load(path: String, model: ModelManifestModel) throws -> GigaAMLoadedContext {
        guard model.id == modelID, model.backendKind == .gigaAM, let sha256 = model.sha256, let byteSize = model.byteSize,
            model.runtimePackageID == packageID, model.capabilities?.timestamps == true,
            Set(model.supportedLanguageCodes) == ["en", "ru"]
        else {
            throw GigaAMError.incompatibleModel
        }
        try VerifiedModelAssetDownloader().verify(
            ModelAssetRemoteFile(downloadURL: model.downloadURL ?? "", byteSize: byteSize, sha256: sha256),
            at: URL(fileURLWithPath: path)
        )
        #if canImport(VoicePenGigaAM)
            let native = try GigaAMNativeModel(path: path, expected: model)
            return GigaAMLoadedContext { samples, token, includeTimestamps in
                try native.transcribe(samples: samples, token: token, includeTimestamps: includeTimestamps)
            }
        #else
            throw GigaAMError.packageUnavailable
        #endif
    }
}

#if canImport(VoicePenGigaAM)
    nonisolated private final class GigaAMNativeModel: @unchecked Sendable {
        private let model: OpaquePointer
        private let packageID: String

        init(path: String, expected: ModelManifestModel) throws {
            var params = transcribe_model_load_params()
            transcribe_model_load_params_init(&params)
            params.backend = TRANSCRIBE_BACKEND_METAL
            var loaded: OpaquePointer?
            try Self.check(transcribe_model_load_file(path, &params, &loaded))
            guard let loaded else { throw GigaAMError.incompatibleModel }
            do {
                var capabilities = transcribe_capabilities()
                transcribe_capabilities_init(&capabilities)
                try Self.check(transcribe_model_get_capabilities(loaded, &capabilities))
                let languages = (0..<Int(capabilities.n_languages)).compactMap { index -> String? in
                    guard let code = capabilities.languages?[index] else { return nil }
                    return String(cString: code)
                }
                guard String(cString: transcribe_model_arch_string(loaded)) == "gigaam",
                    String(cString: transcribe_version()) == "0.5.2",
                    String(cString: transcribe_version_commit()) == "1690f288+voicepen-gigaam-v4-1",
                    capabilities.native_sample_rate == 16_000,
                    capabilities.max_timestamp_kind == TRANSCRIBE_TIMESTAMPS_TOKEN,
                    !capabilities.supports_translate, !capabilities.supports_streaming,
                    Set(languages) == Set(expected.supportedLanguageCodes)
                else { throw GigaAMError.incompatibleModel }
                guard String(cString: transcribe_model_backend(loaded)).hasPrefix("MTL") else { throw GigaAMError.metalUnavailable }
                guard String(cString: transcribe_model_variant_string(loaded)) == "gigaam-v4-e2e-rnnt" else { throw GigaAMError.incompatibleModel }
                AppLogger.info(
                    "GigaAM native loaded: backend=\(String(cString: transcribe_model_backend(loaded))), package=\(expected.runtimePackageID ?? "unknown"), profile=v4-e2e-rnnt-q8_0, language=auto, decoding=greedy-rnnt, native_timestamps=token"
                )
            } catch {
                transcribe_model_free(loaded)
                throw error
            }
            model = loaded
            packageID = expected.runtimePackageID ?? ""
        }

        deinit { transcribe_model_free(model) }

        func transcribe(samples: [Float], token: NativeAbortToken, includeTimestamps: Bool) throws -> TranscriptionClientResult {
            var params = transcribe_session_params()
            transcribe_session_params_init(&params)
            params.n_threads = 4
            var session: OpaquePointer?
            try Self.check(transcribe_session_init(model, &params, &session))
            guard let session else { throw GigaAMError.incompatibleModel }
            defer { transcribe_session_free(session) }
            transcribe_set_abort_callback(
                session,
                { pointer in
                    guard let pointer else { return true }
                    return Unmanaged<NativeAbortToken>.fromOpaque(pointer).takeUnretainedValue().isCanceled
                }, Unmanaged.passUnretained(token).toOpaque())
            defer { transcribe_set_abort_callback(session, nil, nil) }
            var run = transcribe_run_params()
            transcribe_run_params_init(&run)
            run.timestamps = includeTimestamps ? TRANSCRIBE_TIMESTAMPS_TOKEN : TRANSCRIBE_TIMESTAMPS_NONE
            let status = samples.withUnsafeBufferPointer { transcribe_run(session, $0.baseAddress, Int32($0.count), &run) }
            if token.isCanceled { throw CancellationError() }
            try Self.check(status)
            let text = String(cString: transcribe_full_text(session))
            var alignedTokens: [GigaAMAlignedToken] = []
            if !text.isEmpty {
                let tokenCount = max(0, Int(transcribe_n_tokens(session)))
                alignedTokens.reserveCapacity(tokenCount)
                for index in 0..<tokenCount {
                    var nativeToken = transcribe_token()
                    transcribe_token_init(&nativeToken)
                    let tokenStatus = transcribe_get_token(session, Int32(index), &nativeToken)
                    guard tokenStatus.rawValue == 0, let tokenText = nativeToken.text else {
                        alignedTokens.removeAll()
                        break
                    }
                    alignedTokens.append(
                        GigaAMAlignedToken(
                            text: String(cString: tokenText),
                            startMilliseconds: nativeToken.t0_ms,
                            endMilliseconds: nativeToken.t1_ms,
                            probability: nativeToken.p
                        ))
                }
            }
            let segments: [TranscriptionSegment]
            if includeTimestamps && !text.isEmpty {
                let duration = Double(samples.count) / 16_000
                if transcribe_returned_timestamp_kind(session) == TRANSCRIBE_TIMESTAMPS_TOKEN,
                    let alignedSegments = GigaAMTokenAlignment.segments(text: text, tokens: alignedTokens, duration: duration)
                {
                    segments = alignedSegments
                } else {
                    AppLogger.info("GigaAM token alignment unavailable; returning text without timing")
                    segments = []
                }
            } else {
                segments = []
            }
            var timings = transcribe_timings()
            transcribe_timings_init(&timings)
            try Self.check(transcribe_get_timings(session, &timings))
            AppLogger.info(
                "GigaAM recognition completed: frontend_ms=\(timings.mel_ms), encoder_ms=\(timings.encode_ms), rnnt_ms=\(timings.decode_ms), samples=\(samples.count), encoder=Metal, frontend=host, rnnt=host"
            )
            return TranscriptionClientResult(
                text: text,
                segments: segments,
                executionDiagnostics: TranscriptionExecutionDiagnostics(
                    packageID: packageID, inputSampleCount: samples.count, nativeBackend: String(cString: transcribe_model_backend(model)),
                    loadMilliseconds: Double(timings.load_ms), frontendMilliseconds: Double(timings.mel_ms), encoderMilliseconds: Double(timings.encode_ms),
                    decodingMilliseconds: Double(timings.decode_ms)),
                confidence: GigaAMConfidence.extract(text: text, tokens: alignedTokens))
        }

        private static func check(_ status: transcribe_status) throws {
            try GigaAMNativeContext.checkStatus(Int32(status.rawValue))
        }
    }
#endif

nonisolated enum GigaAMTokenAlignment {
    static func segments(text: String, tokens: [GigaAMAlignedToken], duration: TimeInterval) -> [TranscriptionSegment]? {
        guard let aligned = alignedWords(text: text, tokens: tokens, duration: duration) else { return nil }
        var result: [TranscriptionSegment] = []
        var startIndex = aligned.startIndex
        for index in aligned.indices.dropFirst() {
            let first = aligned[startIndex]
            let previous = aligned[index - 1]
            let next = aligned[index]
            if next.word.endTime - first.word.startTime > 20 || next.word.startTime - previous.word.endTime > 3
                || text[first.range.lowerBound..<next.range.upperBound].count > 240
            {
                result.append(makeSegment(text: text, words: aligned[startIndex..<index]))
                startIndex = index
            }
        }
        result.append(makeSegment(text: text, words: aligned[startIndex...]))
        return result
    }

    static func segment(text: String, tokens: [GigaAMAlignedToken], duration: TimeInterval) -> TranscriptionSegment? {
        guard let aligned = alignedWords(text: text, tokens: tokens, duration: duration) else { return nil }
        return makeSegment(text: text, words: aligned[...])
    }

    private typealias AlignedWord = (word: TranscriptionWord, range: Range<String.Index>)

    private static func makeSegment(text: String, words: ArraySlice<AlignedWord>) -> TranscriptionSegment {
        let first = words[words.startIndex]
        let last = words[words.index(before: words.endIndex)]
        return TranscriptionSegment(
            text: String(text[first.range.lowerBound..<last.range.upperBound]),
            startTime: first.word.startTime,
            endTime: last.word.endTime,
            words: words.map(\.word)
        )
    }

    private static func alignedWords(text: String, tokens: [GigaAMAlignedToken], duration: TimeInterval) -> [AlignedWord]? {
        guard duration.isFinite, duration > 0,
            let pieces = GigaAMTokenText.matchingPieces(text: text, tokens: tokens)
        else { return nil }

        var spans: [(bytes: Range<Int>, start: TimeInterval, end: TimeInterval)] = []
        spans.reserveCapacity(tokens.count)
        var byteOffset = 0
        var previousStart: Int64 = 0
        var previousEnd: Int64 = 0
        let durationMilliseconds = duration * 1_000
        // A final 40 ms encoder frame can end after the last source sample.
        let maxFrameEnd = durationMilliseconds.rounded(.up) + 39
        for (token, piece) in zip(tokens, pieces) where !piece.isEmpty {
            guard token.startMilliseconds >= previousStart, token.endMilliseconds >= previousEnd,
                token.endMilliseconds >= token.startMilliseconds, Double(token.startMilliseconds) < durationMilliseconds,
                Double(token.endMilliseconds) <= maxFrameEnd
            else { return nil }
            previousStart = token.startMilliseconds
            previousEnd = token.endMilliseconds
            let endByte = byteOffset + piece.count
            spans.append(
                (
                    byteOffset..<endByte,
                    min(Double(token.startMilliseconds) / 1_000, duration),
                    min(Double(token.endMilliseconds) / 1_000, duration)
                ))
            byteOffset = endByte
        }

        var words: [AlignedWord] = []
        var spanIndex = 0
        var previousWordEnd = text.startIndex
        var previousEndByte = 0
        for word in text.split(whereSeparator: \.isWhitespace) {
            let startByte = previousEndByte + text.utf8.distance(from: previousWordEnd, to: word.startIndex)
            let endByte = startByte + word.utf8.count
            while spans[spanIndex].bytes.upperBound <= startByte { spanIndex += 1 }
            let start = spans[spanIndex].start
            while spans[spanIndex].bytes.upperBound < endByte { spanIndex += 1 }
            words.append(
                (
                    TranscriptionWord(text: String(word), startTime: start, endTime: spans[spanIndex].end),
                    word.startIndex..<word.endIndex
                ))
            previousWordEnd = word.endIndex
            previousEndByte = endByte
        }
        return words.isEmpty ? nil : words
    }
}
