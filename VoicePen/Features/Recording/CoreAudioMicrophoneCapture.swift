@preconcurrency import AVFoundation
import AudioToolbox
import CoreAudio
import Foundation

nonisolated protocol CoreAudioMicrophoneCapturing: AnyObject, Sendable {
    var inputFormat: AVAudioFormat { get }
    var inputDeviceName: String? { get }
    var isPrepared: Bool { get }
    func prepare() throws
    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws
    func stop()
    func teardown()
    func invalidatePreparedState()
}

extension CoreAudioMicrophoneCapturing {
    nonisolated var inputDeviceName: String? { nil }
    nonisolated func invalidatePreparedState() { teardown() }
}

nonisolated enum CoreAudioMicrophoneCaptureError: LocalizedError, Equatable {
    case missingDefaultInputDevice
    case selectedInputDeviceUnavailable(String)
    case couldNotCreateComponent
    case componentInstance
    case invalidInputFormat
    case failedToEnableInput
    case failedToDisableOutput
    case failedToSetCurrentDevice
    case failedToSetInputFormat
    case failedToConfigureCallback
    case initializeFailed(OSStatus)
    case startFailed(OSStatus)
    case unsupportedFormat

    var errorDescription: String? {
        switch self {
        case .missingDefaultInputDevice:
            return "No default input device is available for microphone capture."
        case let .selectedInputDeviceUnavailable(name):
            return "The selected microphone \"\(name)\" is unavailable. Reconnect it or choose another microphone in Settings."
        case .couldNotCreateComponent:
            return "Failed to create HAL Audio Unit component."
        case .componentInstance:
            return "Failed to create HAL Audio Unit instance."
        case .invalidInputFormat:
            return "Default input format is unavailable."
        case .failedToEnableInput:
            return "Failed to enable HAL input."
        case .failedToDisableOutput:
            return "Failed to disable HAL output bus."
        case .failedToSetCurrentDevice:
            return "Failed to select the input device for HAL capture."
        case .failedToSetInputFormat:
            return "Failed to configure HAL input format."
        case .failedToConfigureCallback:
            return "Failed to configure HAL input callback."
        case let .initializeFailed(status):
            return "Failed to initialize HAL microphone unit: OSStatus(\(status))."
        case let .startFailed(status):
            return "Failed to start HAL microphone unit: OSStatus(\(status))."
        case .unsupportedFormat:
            return "Audio unit input format is unsupported."
        }
    }
}

protocol CoreAudioMicrophoneComponentFinding: Sendable {
    nonisolated func findHALOutputComponent() -> AudioComponent?
}

nonisolated protocol CoreAudioMicrophoneAudioUnitManaging: Sendable {
    func makeInstance(component: AudioComponent) -> (status: OSStatus, unit: AudioUnit?)
    func setProperty(
        unit: AudioUnit,
        propertyID: AudioUnitPropertyID,
        scope: AudioUnitScope,
        element: AudioUnitElement,
        data: UnsafeRawPointer,
        dataSize: UInt32
    ) -> OSStatus
    func getProperty(
        unit: AudioUnit,
        propertyID: AudioUnitPropertyID,
        scope: AudioUnitScope,
        element: AudioUnitElement,
        data: UnsafeMutableRawPointer,
        dataSize: UnsafeMutablePointer<UInt32>
    ) -> OSStatus
    func initialize(unit: AudioUnit) -> OSStatus
    func uninitialize(unit: AudioUnit)
    func dispose(unit: AudioUnit)
    func start(unit: AudioUnit) -> OSStatus
    func stop(unit: AudioUnit)
    func renderInput(
        unit: AudioUnit,
        actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        timeStamp: UnsafePointer<AudioTimeStamp>,
        busNumber: UInt32,
        frameCount: UInt32,
        data: UnsafeMutablePointer<AudioBufferList>
    ) -> OSStatus
}

struct DefaultCoreAudioMicrophoneComponentFinder: CoreAudioMicrophoneComponentFinding {
    nonisolated func findHALOutputComponent() -> AudioComponent? {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_Output,
            componentSubType: kAudioUnitSubType_HALOutput,
            componentManufacturer: kAudioUnitManufacturer_Apple,
            componentFlags: 0,
            componentFlagsMask: 0
        )
        return AudioComponentFindNext(nil, &description)
    }
}

struct LiveCoreAudioMicrophoneAudioUnitManager: CoreAudioMicrophoneAudioUnitManaging {
    func makeInstance(component: AudioComponent) -> (status: OSStatus, unit: AudioUnit?) {
        var unit: AudioUnit?
        let status = AudioComponentInstanceNew(component, &unit)
        return (status, unit)
    }

    func setProperty(
        unit: AudioUnit,
        propertyID: AudioUnitPropertyID,
        scope: AudioUnitScope,
        element: AudioUnitElement,
        data: UnsafeRawPointer,
        dataSize: UInt32
    ) -> OSStatus {
        AudioUnitSetProperty(unit, propertyID, scope, element, data, dataSize)
    }

    func getProperty(
        unit: AudioUnit,
        propertyID: AudioUnitPropertyID,
        scope: AudioUnitScope,
        element: AudioUnitElement,
        data: UnsafeMutableRawPointer,
        dataSize: UnsafeMutablePointer<UInt32>
    ) -> OSStatus {
        AudioUnitGetProperty(unit, propertyID, scope, element, data, dataSize)
    }

    func initialize(unit: AudioUnit) -> OSStatus {
        AudioUnitInitialize(unit)
    }

    func uninitialize(unit: AudioUnit) {
        AudioUnitUninitialize(unit)
    }

    func dispose(unit: AudioUnit) {
        AudioComponentInstanceDispose(unit)
    }

    func start(unit: AudioUnit) -> OSStatus {
        AudioOutputUnitStart(unit)
    }

    func stop(unit: AudioUnit) {
        AudioOutputUnitStop(unit)
    }

    func renderInput(
        unit: AudioUnit,
        actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        timeStamp: UnsafePointer<AudioTimeStamp>,
        busNumber: UInt32,
        frameCount: UInt32,
        data: UnsafeMutablePointer<AudioBufferList>
    ) -> OSStatus {
        AudioUnitRender(unit, actionFlags, timeStamp, busNumber, frameCount, data)
    }
}

nonisolated struct MicrophoneCaptureDiagnostics: Sendable, Equatable {
    var renderedFrames: UInt64 = 0
    var missingFrames: UInt64 = 0
    var buffersWithoutSampleTime: UInt64 = 0
    var lastRenderStatus: OSStatus = noErr
}

nonisolated final class CoreAudioMicrophoneCapture: CoreAudioMicrophoneCapturing, @unchecked Sendable {
    private struct State {
        let inputFormat: AVAudioFormat
        let callback: @Sendable (AVAudioPCMBuffer) -> Void
    }

    private let callbackQueue: DispatchQueue
    private let callbackQueueKey = DispatchSpecificKey<Void>()
    private let callbackSubmissionGroup = DispatchGroup()
    private let inputDeviceResolver: AudioInputDeviceResolving
    private let componentFinder: CoreAudioMicrophoneComponentFinding
    private let audioUnitManager: CoreAudioMicrophoneAudioUnitManaging
    private let lifecycleLock = NSRecursiveLock()
    private let lock = NSLock()
    private var preparedDevice: AudioInputDevice?
    private var preparedNativeFormat: AudioStreamBasicDescription?
    private var diagnostics = MicrophoneCaptureDiagnostics()
    private var nextSampleTime: Double?
    private var unit: AudioUnit?
    private var isPreparedValue = false
    private var isCapturing = false
    private var state: State?

    private let fallbackInputFormat: AVAudioFormat
    private(set) var inputFormat: AVAudioFormat

    init(
        inputDeviceResolver: AudioInputDeviceResolving = AudioInputSelectionCoordinator(
            provider: CoreAudioInputDeviceProvider()
        ),
        componentFinder: CoreAudioMicrophoneComponentFinding = DefaultCoreAudioMicrophoneComponentFinder(),
        audioUnitManager: CoreAudioMicrophoneAudioUnitManaging = LiveCoreAudioMicrophoneAudioUnitManager(),
        callbackQueue: DispatchQueue = DispatchQueue(label: "voicepen.core-audio-microphone-capture")
    ) {
        self.inputDeviceResolver = inputDeviceResolver
        self.componentFinder = componentFinder
        self.audioUnitManager = audioUnitManager
        self.callbackQueue = callbackQueue
        self.fallbackInputFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 16_000,
            channels: 1,
            interleaved: false
        )!
        self.inputFormat = fallbackInputFormat
        callbackQueue.setSpecific(key: callbackQueueKey, value: ())
    }

    var isPrepared: Bool {
        lock.lock()
        defer { lock.unlock() }
        return isPreparedValue
    }

    var inputDeviceName: String? {
        lock.withLock { preparedDevice?.name }
    }

    var captureDiagnostics: MicrophoneCaptureDiagnostics {
        lock.lock()
        defer { lock.unlock() }
        return diagnostics
    }

    func prepare() throws {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        lock.lock()
        let capturing = isCapturing
        lock.unlock()
        guard !capturing else { return }

        let device: AudioInputDevice
        do {
            device = try resolveSelectedInputDevice()
            if let unit, let preparedDevice, preparedDevice.id == device.id,
                preparedDevice.uid == device.uid,
                let preparedNativeFormat,
                preparedNativeFormat.matchesInput(try resolveInputFormat(on: unit))
            {
                return
            }
        } catch {
            teardown()
            throw error
        }
        teardown()
        guard let component = componentFinder.findHALOutputComponent() else {
            throw CoreAudioMicrophoneCaptureError.couldNotCreateComponent
        }
        let instance = audioUnitManager.makeInstance(component: component)
        guard instance.status == noErr, let unit = instance.unit else {
            if let unit = instance.unit { audioUnitManager.dispose(unit: unit) }
            AppLogger.error("Microphone create failed: OSStatus(\(instance.status))")
            throw CoreAudioMicrophoneCaptureError.componentInstance
        }
        do {
            try enableInput(on: unit)
            try disableOutput(on: unit)
            try setCurrentInputDevice(unit: unit, device.id)
            let defaultFormat = try resolveInputFormat(on: unit)
            let format = try configureInputFormat(on: unit, defaultFormat: defaultFormat)
            let initialized = audioUnitManager.initialize(unit: unit)
            guard initialized == noErr else {
                throw CoreAudioMicrophoneCaptureError.initializeFailed(initialized)
            }
            lock.lock()
            self.unit = unit
            inputFormat = format
            preparedDevice = device
            preparedNativeFormat = defaultFormat
            state = nil
            isPreparedValue = true
            lock.unlock()
        } catch {
            audioUnitManager.dispose(unit: unit)
            throw error
        }
    }

    func start(onBuffer: @escaping @Sendable (AVAudioPCMBuffer) -> Void) throws {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        lock.lock()
        guard isPreparedValue, let unit else {
            lock.unlock()
            throw CoreAudioMicrophoneCaptureError.invalidInputFormat
        }
        guard !isCapturing else {
            lock.unlock()
            return
        }
        state = State(inputFormat: inputFormat, callback: onBuffer)
        diagnostics = MicrophoneCaptureDiagnostics()
        nextSampleTime = nil
        isCapturing = true
        lock.unlock()

        var callbackStruct = AURenderCallbackStruct(
            inputProc: Self.micRenderCallback,
            inputProcRefCon: Unmanaged.passUnretained(self).toOpaque()
        )
        let setCallbackStatus = audioUnitManager.setProperty(
            unit: unit,
            propertyID: kAudioOutputUnitProperty_SetInputCallback,
            scope: kAudioUnitScope_Global,
            element: 0,
            data: &callbackStruct,
            dataSize: UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        )
        guard setCallbackStatus == noErr else {
            AppLogger.error("Microphone callback configuration failed: OSStatus(\(setCallbackStatus))")
            teardown()
            throw CoreAudioMicrophoneCaptureError.failedToConfigureCallback
        }
        let startStatus = audioUnitManager.start(unit: unit)
        guard startStatus == noErr else {
            teardown()
            AppLogger.error("Microphone start failed: OSStatus(\(startStatus))")
            throw CoreAudioMicrophoneCaptureError.startFailed(startStatus)
        }
    }

    func stop() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        lock.lock()
        guard isPreparedValue, isCapturing, let unit else {
            lock.unlock()
            return
        }
        isCapturing = false
        lock.unlock()
        audioUnitManager.stop(unit: unit)
        clearCallback(on: unit)
        callbackSubmissionGroup.wait()
        drainCallbackQueue()
        lock.lock()
        state = nil
        let snapshot = diagnostics
        lock.unlock()
        AppLogger.info(
            "Microphone capture: frames=\(snapshot.renderedFrames), missing-frames=\(snapshot.missingFrames), untimestamped-buffers=\(snapshot.buffersWithoutSampleTime), last-render-status=\(snapshot.lastRenderStatus)"
        )
    }

    func invalidatePreparedState() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        lock.lock()
        let capturing = isCapturing
        preparedDevice = nil
        preparedNativeFormat = nil
        lock.unlock()
        if !capturing { teardown() }
    }

    func teardown() {
        lifecycleLock.lock()
        defer { lifecycleLock.unlock() }
        stop()
        lock.lock()
        let unitToDispose = unit
        unit = nil
        isPreparedValue = false
        isCapturing = false
        inputFormat = fallbackInputFormat
        state = nil
        preparedDevice = nil
        preparedNativeFormat = nil
        lock.unlock()
        if let unitToDispose {
            audioUnitManager.uninitialize(unit: unitToDispose)
            audioUnitManager.dispose(unit: unitToDispose)
        }
    }

    private func clearCallback(on unit: AudioUnit) {
        var callbackStruct = AURenderCallbackStruct()
        let callbackSize = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        _ = audioUnitManager.setProperty(
            unit: unit,
            propertyID: kAudioOutputUnitProperty_SetInputCallback,
            scope: kAudioUnitScope_Global,
            element: 0,
            data: &callbackStruct,
            dataSize: callbackSize
        )
    }

    private func drainCallbackQueue() {
        guard DispatchQueue.getSpecific(key: callbackQueueKey) == nil else { return }
        callbackQueue.sync {}
    }

    private func resolveSelectedInputDevice() throws -> AudioInputDevice {
        let device: AudioInputDevice
        do {
            device = try inputDeviceResolver.resolveSelectedInputDevice()
        } catch AudioInputSelectionError.missingSystemDefault {
            throw CoreAudioMicrophoneCaptureError.missingDefaultInputDevice
        } catch let AudioInputSelectionError.selectedDeviceUnavailable(name) {
            throw CoreAudioMicrophoneCaptureError.selectedInputDeviceUnavailable(name)
        }
        guard device.id != kAudioObjectUnknown else {
            throw CoreAudioMicrophoneCaptureError.missingDefaultInputDevice
        }
        return device
    }

    private func resolveInputFormat(on unit: AudioUnit) throws -> AudioStreamBasicDescription {
        var asbd = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = audioUnitManager.getProperty(
            unit: unit,
            propertyID: kAudioUnitProperty_StreamFormat,
            scope: kAudioUnitScope_Input,
            element: 1,
            data: &asbd,
            dataSize: &size
        )
        guard status == noErr else {
            AppLogger.error("Microphone read input format failed: OSStatus(\(status))")
            throw CoreAudioMicrophoneCaptureError.invalidInputFormat
        }
        return asbd
    }

    private func float32InputFormat(from inputFormat: AudioStreamBasicDescription) throws -> AVAudioFormat {
        var format = inputFormat
        guard format.mChannelsPerFrame > 0 else {
            throw CoreAudioMicrophoneCaptureError.invalidInputFormat
        }

        format.mChannelsPerFrame = 1
        let bytesPerFrame = UInt32(MemoryLayout<Float32>.size)
        format.mFormatID = kAudioFormatLinearPCM
        format.mFormatFlags = kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved
        format.mBitsPerChannel = 32
        format.mBytesPerPacket = bytesPerFrame
        format.mBytesPerFrame = bytesPerFrame
        format.mFramesPerPacket = 1

        guard let converted = AVAudioFormat(streamDescription: &format) else {
            throw CoreAudioMicrophoneCaptureError.unsupportedFormat
        }
        return converted
    }

    private func nativeInputFormat(from inputFormat: AudioStreamBasicDescription) throws -> AVAudioFormat {
        var format = inputFormat
        guard format.mSampleRate > 0, format.mChannelsPerFrame > 0,
            let nativeFormat = AVAudioFormat(streamDescription: &format)
        else {
            throw CoreAudioMicrophoneCaptureError.unsupportedFormat
        }
        return nativeFormat
    }

    private func configureInputFormat(
        on unit: AudioUnit,
        defaultFormat: AudioStreamBasicDescription
    ) throws -> AVAudioFormat {
        let floatFormat = try float32InputFormat(from: defaultFormat)
        do {
            try setInputStreamFormat(unit: unit, floatFormat)
            return floatFormat
        } catch CoreAudioMicrophoneCaptureError.failedToSetInputFormat {
            return try nativeInputFormat(from: defaultFormat)
        }
    }

    private func setInputStreamFormat(unit: AudioUnit, _ format: AVAudioFormat) throws {
        var asbd = format.streamDescription.pointee
        let size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        let status = audioUnitManager.setProperty(
            unit: unit,
            propertyID: kAudioUnitProperty_StreamFormat,
            scope: kAudioUnitScope_Output,
            element: 1,
            data: &asbd,
            dataSize: size
        )
        guard status == noErr else {
            AppLogger.error("Microphone set input format failed: OSStatus(\(status))")
            throw CoreAudioMicrophoneCaptureError.failedToSetInputFormat
        }
    }

    private func enableInput(on unit: AudioUnit) throws {
        var enableInput: UInt32 = 1
        let size = UInt32(MemoryLayout<UInt32>.size)
        let status = audioUnitManager.setProperty(
            unit: unit,
            propertyID: kAudioOutputUnitProperty_EnableIO,
            scope: kAudioUnitScope_Input,
            element: 1,
            data: &enableInput,
            dataSize: size
        )
        guard status == noErr else {
            AppLogger.error("Microphone enable input failed: OSStatus(\(status))")
            throw CoreAudioMicrophoneCaptureError.failedToEnableInput
        }
    }

    private func disableOutput(on unit: AudioUnit) throws {
        var disableOutput: UInt32 = 0
        let size = UInt32(MemoryLayout<UInt32>.size)
        let status = audioUnitManager.setProperty(
            unit: unit,
            propertyID: kAudioOutputUnitProperty_EnableIO,
            scope: kAudioUnitScope_Output,
            element: 0,
            data: &disableOutput,
            dataSize: size
        )
        guard status == noErr else {
            AppLogger.error("Microphone disable output failed: OSStatus(\(status))")
            throw CoreAudioMicrophoneCaptureError.failedToDisableOutput
        }
    }

    private func setCurrentInputDevice(unit: AudioUnit, _ deviceID: AudioDeviceID) throws {
        var device = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let status = audioUnitManager.setProperty(
            unit: unit,
            propertyID: kAudioOutputUnitProperty_CurrentDevice,
            scope: kAudioUnitScope_Global,
            element: 0,
            data: &device,
            dataSize: size
        )
        guard status == noErr else {
            AppLogger.error("Microphone select input device failed: OSStatus(\(status))")
            throw CoreAudioMicrophoneCaptureError.failedToSetCurrentDevice
        }
    }

    nonisolated private func renderInputBuffer(
        actionFlags: UnsafeMutablePointer<AudioUnitRenderActionFlags>,
        timeStamp: UnsafePointer<AudioTimeStamp>,
        frameCount: UInt32
    ) -> OSStatus {
        lock.lock()
        let isCapturing = isCapturing
        let state = state
        let unit = unit
        guard isCapturing,
            let state,
            let unit,
            let inputBuffer = AVAudioPCMBuffer(
                pcmFormat: state.inputFormat,
                frameCapacity: AVAudioFrameCount(frameCount)
            )
        else {
            lock.unlock()
            return noErr
        }
        callbackSubmissionGroup.enter()
        lock.unlock()
        defer { callbackSubmissionGroup.leave() }

        inputBuffer.frameLength = AVAudioFrameCount(frameCount)
        let renderStatus = audioUnitManager.renderInput(
            unit: unit,
            actionFlags: actionFlags,
            timeStamp: timeStamp,
            busNumber: 1,
            frameCount: frameCount,
            data: inputBuffer.mutableAudioBufferList
        )
        lock.lock()
        if renderStatus == noErr {
            diagnostics.renderedFrames += UInt64(frameCount)
            if timeStamp.pointee.mFlags.contains(.sampleTimeValid) {
                let sampleTime = timeStamp.pointee.mSampleTime
                if sampleTime.isFinite {
                    if let nextSampleTime, sampleTime > nextSampleTime {
                        diagnostics.missingFrames += UInt64((sampleTime - nextSampleTime).rounded())
                    }
                    nextSampleTime = sampleTime + Double(frameCount)
                } else {
                    diagnostics.buffersWithoutSampleTime += 1
                    nextSampleTime = nil
                }
            } else {
                diagnostics.buffersWithoutSampleTime += 1
                nextSampleTime = nil
            }
        } else {
            diagnostics.lastRenderStatus = renderStatus
        }
        lock.unlock()
        guard renderStatus == noErr else { return renderStatus }

        callbackQueue.async { [callback = state.callback, inputBuffer] in
            callback(inputBuffer)
        }
        return noErr
    }

    private static let micRenderCallback: AURenderCallback = {
        inRefCon, ioActionFlags, inTimeStamp, _, inNumberFrames, _ in
        let capture = Unmanaged<CoreAudioMicrophoneCapture>.fromOpaque(inRefCon).takeUnretainedValue()
        return capture.renderInputBuffer(
            actionFlags: ioActionFlags,
            timeStamp: inTimeStamp,
            frameCount: inNumberFrames
        )
    }
}

private extension AudioStreamBasicDescription {
    nonisolated func matchesInput(_ other: Self) -> Bool {
        mSampleRate == other.mSampleRate && mFormatID == other.mFormatID
            && mFormatFlags == other.mFormatFlags && mChannelsPerFrame == other.mChannelsPerFrame
            && mBytesPerFrame == other.mBytesPerFrame && mBitsPerChannel == other.mBitsPerChannel
            && mBytesPerPacket == other.mBytesPerPacket && mFramesPerPacket == other.mFramesPerPacket
    }
}
