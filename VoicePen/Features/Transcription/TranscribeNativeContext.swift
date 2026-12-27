import Foundation

#if canImport(VoicePenGigaAM)
    import VoicePenGigaAM
#endif

nonisolated enum TranscribeNativeContext {
    static let packageID = "voicepen-gigaam-v4-1"
    static let modelID = VoicePenConfig.gigaAMModelId

    static func checkStatus(_ status: Int32) throws {
        switch status {
        case 0: return
        case 4, 5, 6: throw TranscribeError.incompatibleModel
        case 7: throw TranscribeError.resourceExhausted
        case 8: throw TranscribeError.metalUnavailable
        case 9, 21: throw TranscribeError.invalidAudio
        case 10...12, 15, 16, 20: throw TranscribeError.unsupportedOptions
        case 13: throw CancellationError()
        case 17: throw TranscribeError.inputTooLong
        case 18, 19: throw TranscribeError.incompleteOutput
        default: throw TranscribeError.nativeStatus(status)
        }
    }

    static func load(path: String, model: ModelManifestModel) throws -> TranscribeLoadedContext {
        let profile = try TranscribeModelProfile(model: model)
        try profile.validateIdentity(model)
        guard let sha256 = model.sha256, let byteSize = model.byteSize else { throw TranscribeError.incompatibleModel }
        try VerifiedModelAssetDownloader().verify(
            ModelAssetRemoteFile(downloadURL: model.downloadURL ?? "", byteSize: byteSize, sha256: sha256),
            at: URL(fileURLWithPath: path)
        )
        #if canImport(VoicePenGigaAM)
            let native = try TranscribeNativeModel(path: path, expected: model)
            return TranscribeLoadedContext(
                beginStream: { try native.beginStream(token: $0) },
                beginMeetingStream: { token in try MeetingDecoder { try native.beginStream(token: token, includeTimestamps: true) } },
                transcribe: { samples, token, includeTimestamps in
                    try native.transcribe(samples: samples, token: token, includeTimestamps: includeTimestamps)
                }
            )
        #else
            throw TranscribeError.packageUnavailable
        #endif
    }
}

#if canImport(VoicePenGigaAM)
    nonisolated private final class TranscribeNativeModel: @unchecked Sendable {
        private let model: OpaquePointer
        private let packageID: String
        private let profile: TranscribeModelProfile
        private let gapDetector = SileroSpeechDetector()

        init(path: String, expected: ModelManifestModel) throws {
            let profile = try TranscribeModelProfile(model: expected)
            var params = transcribe_model_load_params()
            transcribe_model_load_params_init(&params)
            params.backend = TRANSCRIBE_BACKEND_METAL
            var loaded: OpaquePointer?
            try Self.check(transcribe_model_load_file(path, &params, &loaded))
            guard let loaded else { throw TranscribeError.incompatibleModel }
            do {
                var capabilities = transcribe_capabilities()
                transcribe_capabilities_init(&capabilities)
                try Self.check(transcribe_model_get_capabilities(loaded, &capabilities))
                let languages = (0..<Int(capabilities.n_languages)).compactMap { index -> String? in
                    guard let code = capabilities.languages?[index] else { return nil }
                    return String(cString: code)
                }
                guard String(cString: transcribe_model_arch_string(loaded)) == profile.architecture,
                    String(cString: transcribe_version()) == "0.5.2",
                    String(cString: transcribe_version_commit()) == "1690f288+voicepen-gigaam-v4-1",
                    capabilities.native_sample_rate == 16_000,
                    capabilities.max_timestamp_kind == TRANSCRIBE_TIMESTAMPS_TOKEN,
                    !capabilities.supports_translate,
                    Set(languages) == Set(expected.supportedLanguageCodes)
                else { throw TranscribeError.incompatibleModel }
                guard String(cString: transcribe_model_backend(loaded)).hasPrefix("MTL") else { throw TranscribeError.metalUnavailable }
                guard String(cString: transcribe_model_variant_string(loaded)) == profile.variant else { throw TranscribeError.incompatibleModel }
                AppLogger.info(
                    "Native ASR loaded: model=\(expected.id), revision=\(expected.version), backend=\(String(cString: transcribe_model_backend(loaded))), package=\(expected.runtimePackageID ?? "unknown"), profile=\(profile.variant), language=\(profile.language), decoding=greedy-rnnt"
                )
            } catch {
                transcribe_model_free(loaded)
                throw error
            }
            model = loaded
            self.profile = profile
            packageID = expected.runtimePackageID ?? ""
        }

        deinit { transcribe_model_free(model) }

        private func makeSession(token: NativeAbortToken) throws -> OpaquePointer {
            var params = transcribe_session_params()
            transcribe_session_params_init(&params)
            params.n_threads = 4
            var session: OpaquePointer?
            try Self.check(transcribe_session_init(model, &params, &session))
            guard let session else { throw TranscribeError.incompatibleModel }
            transcribe_set_abort_callback(
                session,
                { pointer in
                    guard let pointer else { return true }
                    return Unmanaged<NativeAbortToken>.fromOpaque(pointer).takeUnretainedValue().isCanceled
                }, Unmanaged.passUnretained(token).toOpaque())
            return session
        }

        func beginStream(token: NativeAbortToken, includeTimestamps: Bool = false) throws -> any NativeDictationSession {
            guard !includeTimestamps || profile.capabilities.timestamps else { throw TranscribeError.incompatibleModel }
            let session = try makeSession(token: token)
            let stream = Stream(owner: self, session: session, token: token, includeTimestamps: includeTimestamps)
            var run = transcribe_run_params()
            transcribe_run_params_init(&run)
            run.timestamps = includeTimestamps ? TRANSCRIBE_TIMESTAMPS_TOKEN : TRANSCRIBE_TIMESTAMPS_NONE
            var params = transcribe_stream_params()
            transcribe_stream_params_init(&params)
            try Self.check(transcribe_stream_begin(session, &run, &params))
            return stream
        }

        // Accessed only by the ordered packet consumer, with the shared native gate per call.
        nonisolated private final class Stream: NativeDictationSession, @unchecked Sendable {
            let owner: TranscribeNativeModel
            let session: OpaquePointer
            let token: NativeAbortToken
            let includeTimestamps: Bool
            var sampleCount = 0
            private var recoveryAudio: [Float]?

            init(owner: TranscribeNativeModel, session: OpaquePointer, token: NativeAbortToken, includeTimestamps: Bool) {
                self.includeTimestamps = includeTimestamps
                recoveryAudio = owner.profile == .gigaAM && !includeTimestamps ? [] : nil
                self.owner = owner
                self.session = session
                self.token = token
            }

            deinit {
                transcribe_set_abort_callback(session, nil, nil)
                transcribe_session_free(session)
            }

            func feed(_ samples: [Float], preview: DictationPreview?) throws {
                guard !token.isCanceled else { throw CancellationError() }
                guard let count = Int32(exactly: samples.count), samples.allSatisfy(\.isFinite) else { throw TranscribeError.invalidAudio }
                if let preview, preview.isActive {
                    var update = transcribe_stream_update()
                    transcribe_stream_update_init(&update)
                    try TranscribeNativeModel.check(
                        samples.withUnsafeBufferPointer {
                            transcribe_stream_feed(session, $0.baseAddress, count, &update)
                        })
                    if update.result_changed { publishPreview(preview) }
                } else {
                    try TranscribeNativeModel.check(
                        samples.withUnsafeBufferPointer {
                            transcribe_stream_feed(session, $0.baseAddress, count, nil)
                        })
                }
                sampleCount += samples.count
                if sampleCount > GigaAMGapRecovery.sampleLimit {
                    recoveryAudio = nil
                } else {
                    recoveryAudio?.append(contentsOf: samples)
                }
            }

            private func publishPreview(_ preview: DictationPreview) {
                var snapshot = transcribe_stream_text()
                transcribe_stream_text_init(&snapshot)
                guard transcribe_stream_get_text(session, &snapshot).rawValue == 0,
                    let length = Int(exactly: snapshot.full_text_bytes)
                else {
                    preview.invalidate()
                    return
                }
                guard length > 0 else { return preview.publish("") }
                guard let text = snapshot.full_text else { return preview.invalidate() }
                let bytes = UnsafeRawPointer(text).assumingMemoryBound(to: UInt8.self)
                preview.publishUTF8(UnsafeBufferPointer(start: bytes, count: length))
            }

            func finish() throws -> TranscriptionClientResult {
                guard !token.isCanceled else { throw CancellationError() }
                try TranscribeNativeModel.check(transcribe_stream_finalize(session, nil))
                let result = try owner.result(
                    session, sampleCount: sampleCount, includeTimestamps: includeTimestamps, recoveryAudio: recoveryAudio, token: token)
                if includeTimestamps && !result.text.isEmpty && result.segments.isEmpty {
                    throw TranscribeError.incompleteOutput
                }
                return result
            }
        }

        func transcribe(samples: [Float], token: NativeAbortToken, includeTimestamps: Bool) throws -> TranscriptionClientResult {
            let session = try makeSession(token: token)
            defer { transcribe_session_free(session) }
            defer { transcribe_set_abort_callback(session, nil, nil) }
            var run = transcribe_run_params()
            transcribe_run_params_init(&run)
            run.timestamps = includeTimestamps ? TRANSCRIBE_TIMESTAMPS_TOKEN : TRANSCRIBE_TIMESTAMPS_NONE
            let status = samples.withUnsafeBufferPointer { transcribe_run(session, $0.baseAddress, Int32($0.count), &run) }
            if token.isCanceled { throw CancellationError() }
            try Self.check(status)
            return try result(session, sampleCount: samples.count, includeTimestamps: includeTimestamps)
        }

        private func result(
            _ session: OpaquePointer, sampleCount: Int, includeTimestamps: Bool, recoveryAudio: [Float]? = nil, token: NativeAbortToken? = nil
        ) throws -> TranscriptionClientResult {
            let text = String(cString: transcribe_full_text(session))
            var alignedTokens: [GigaAMAlignedToken] = []
            if profile == .gigaAM && !text.isEmpty {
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
                let duration = Double(sampleCount) / 16_000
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
                "Native ASR recognition completed: frontend_ms=\(timings.mel_ms), encoder_ms=\(timings.encode_ms), rnnt_ms=\(timings.decode_ms), samples=\(sampleCount), encoder=Metal, frontend=host, rnnt=host"
            )
            let original = TranscriptionClientResult(
                text: text,
                segments: segments,
                executionDiagnostics: TranscriptionExecutionDiagnostics(
                    packageID: packageID, inputSampleCount: sampleCount, nativeBackend: String(cString: transcribe_model_backend(model)),
                    loadMilliseconds: Double(timings.load_ms), frontendMilliseconds: Double(timings.mel_ms), encoderMilliseconds: Double(timings.encode_ms),
                    decodingMilliseconds: Double(timings.decode_ms)),
                confidence: profile == .gigaAM ? GigaAMConfidence.extract(text: text, tokens: alignedTokens) : nil)
            guard let recoveryAudio, let token else { return original }
            return try GigaAMGapRecovery.recover(
                original, tokens: alignedTokens, samples: recoveryAudio,
                speech: gapDetector.containsGapSpeech, cancelled: { token.isCanceled },
                decode: { clip in
                    try self.transcribe(samples: clip, token: token, includeTimestamps: false).text
                })
        }

        private static func check(_ status: transcribe_status) throws {
            try TranscribeNativeContext.checkStatus(Int32(status.rawValue))
        }
    }
#endif
