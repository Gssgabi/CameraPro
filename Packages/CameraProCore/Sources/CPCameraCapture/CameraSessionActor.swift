import AVFoundation
import CoreImage
import CoreMedia
import Foundation
import Metal
import UIKit
import CPCoreModels
import CPColorManagement
import CPLUTEngine
import CPMetalPipeline
import CPMaskEngine
import CPAutoMode
import CPStabilizeAndRestore
import CPAudioAndAI

public enum CPCaptureCodec: String, Codable, CaseIterable, Identifiable, Sendable {
    case hevc10Bit = "HEVC 10-bit (H.265)"
    case hevc8Bit = "HEVC 8-bit"
    case h264 = "H.264 (Compatibilidade)"
    case proRes422HQ = "Apple ProRes 422 HQ"
    case proRes422 = "Apple ProRes 422"
    case proRes422LT = "Apple ProRes 422 LT"
    case proRes422Proxy = "Apple ProRes 422 Proxy"

    public var id: String { rawValue }

    public var avCodecType: AVVideoCodecType {
        switch self {
        case .hevc10Bit, .hevc8Bit: return .hevc
        case .h264: return .h264
        case .proRes422HQ: return .proRes422HQ
        case .proRes422: return .proRes422
        case .proRes422LT: return .proRes422LT
        case .proRes422Proxy: return .proRes422Proxy
        }
    }
}

public enum CPPhotoCaptureFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    case heif = "HEIF 10-bit"
    case jpeg = "JPEG"
    case bayerRAW = "Bayer RAW (DNG)"
    case appleProRAW = "Apple ProRAW (DNG 12-bit)"

    public var id: String { rawValue }
}

public enum CPAspectCaptureRatio: String, Codable, CaseIterable, Identifiable, Sendable {
    case widescreen16x9 = "16:9"
    case vertical9x16 = "9:16"
    case openGate4x3 = "4:3 Open Gate"
    case square1x1 = "1:1"
    case cinemaScope239 = "2.39:1 Anamórfico"

    public var id: String { rawValue }

    public var numericRatio: CGFloat {
        switch self {
        case .widescreen16x9: return 16.0 / 9.0
        case .vertical9x16: return 9.0 / 16.0
        case .openGate4x3: return 4.0 / 3.0
        case .square1x1: return 1.0
        case .cinemaScope239: return 2.39
        }
    }
}

public struct CPRackFocusKeyframe: Codable, Equatable, Sendable {
    public let lensPosition: Float // 0.0 (perto) ... 1.0 (infinito)
    public let durationSeconds: Double
    public init(lensPosition: Float, durationSeconds: Double) {
        self.lensPosition = lensPosition
        self.durationSeconds = durationSeconds
    }
}

public struct CPCameraSettingsState: Codable, Equatable, Sendable {
    public var iso: Float = 100
    public var autoISO: Bool = true
    public var shutterSpeedSeconds: Double = 1.0 / 48.0
    public var shutterAngleDegrees: Double = 180.0
    public var autoMotionShutterEnabled: Bool = true
    public var autoShutter: Bool = true
    public var focusPosition: Float = 0.5
    public var autoFocusContinuous: Bool = true
    public var focusLocked: Bool = false
    public var exposureLocked: Bool = false
    public var exposureBiasEV: Float = 0.0
    public var zoomFactor: CGFloat = 1.0
    public var macroModeEnabled: Bool = false
    public var torchLevel: Float = 0.0
    public var flashModeRaw: Int = AVCaptureDevice.FlashMode.off.rawValue
    public var auxiliaryScreenLightIntensity: Float = 0.0
    public var videoWidth: Int = 3840
    public var videoHeight: Int = 2160
    public var fps: Double = 24.0
    public var offSpeedConformFPS: Double = 24.0
    public var bitrateMbps: Double = 85.0
    public var codec: CPCaptureCodec = .hevc10Bit
    public var photoFormat: CPPhotoCaptureFormat = .heif
    public var aspectRatio: CPAspectCaptureRatio = .widescreen16x9
    public var openGateEnabled: Bool = false
    public var logProfile: CPColorProfile = .cpLog10
    public var recordingOutputMode: CPRecordingOutputMode = .cleanOriginalOnly
    public var internalBitDepth: CPInternalBitDepthMode = .float16
    public var preRecEnabled: Bool = false
    public var preRecBufferSeconds: Double = 6.0
    public var slowShutterLightTrailsDecay: Float = 0.0
    public var externalStorageBookmarkPath: String?
    public var timecodeDropFrame: Bool = false

    public init() {}
}

public struct CPTimecodeSnapshot: Equatable, Sendable {
    public let hours: Int
    public let minutes: Int
    public let seconds: Int
    public let frames: Int
    public let fps: Double
    public let isDropFrame: Bool

    public var formattedString: String {
        let sep = isDropFrame ? ";" : ":"
        return String(format: "%02d:%02d:%02d%@%02d", hours, minutes, seconds, sep, frames)
    }

    public static func from(seconds elapsed: Double, fps: Double, dropFrame: Bool = false) -> CPTimecodeSnapshot {
        let nominalFPS = max(Int(fps.rounded()), 1)
        let totalFrames = max(Int((elapsed * fps).rounded(.down)), 0)
        let frames = totalFrames % nominalFPS
        let totalSec = totalFrames / nominalFPS
        let s = totalSec % 60
        let m = (totalSec / 60) % 60
        let h = (totalSec / 3600) % 24
        return CPTimecodeSnapshot(hours: h, minutes: m, seconds: s, frames: frames, fps: fps, isDropFrame: dropFrame)
    }
}

/// Buffer circular Pre-REC (Seção 25): retém pelo menos 6 segundos de CMSampleBuffers comprimidos/não comprimidos antes do aperto no REC.
public final class PreRecCircularBuffer: @unchecked Sendable {
    private var samples: [(timestamp: Double, buffer: CMSampleBuffer)] = []
    private let lock = NSLock()
    public var retentionSeconds: Double = 6.0

    public init(retentionSeconds: Double = 6.0) {
        self.retentionSeconds = max(retentionSeconds, 6.0)
    }

    public func append(_ sampleBuffer: CMSampleBuffer) {
        let ts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
        guard ts.isFinite else { return }
        lock.lock()
        samples.append((ts, sampleBuffer))
        let cutoff = ts - retentionSeconds
        if let firstValid = samples.firstIndex(where: { $0.timestamp >= cutoff }), firstValid > 0 {
            samples.removeFirst(firstValid)
        }
        lock.unlock()
    }

    public func drainAll() -> [CMSampleBuffer] {
        lock.lock()
        let out = samples.map { $0.buffer }
        samples.removeAll()
        lock.unlock()
        return out
    }

    public var bufferedDurationSeconds: Double {
        lock.lock()
        defer { lock.unlock() }
        guard let first = samples.first?.timestamp, let last = samples.last?.timestamp else { return 0 }
        return max(last - first, 0)
    }
}

public struct CPRecordingResult: Sendable {
    public let originalURL: URL?
    public let processedURL: URL?
    public let sidecarURL: URL
    public let durationSeconds: Double
    public let droppedFrames: Int
}

public final class CameraSessionController: NSObject, @unchecked Sendable {
    public static let shared = CameraSessionController()

    public let captureSession = AVCaptureSession()
    public private(set) var currentDevice: AVCaptureDevice?
    private let sessionQueue = DispatchQueue(label: "com.camerapro.capture.session", qos: .userInteractive)
    private let videoOutput = AVCaptureVideoDataOutput()
    private let audioOutput = AVCaptureAudioDataOutput()
    private let photoOutput = AVCapturePhotoOutput()

    public var settings = CPCameraSettingsState()
    public var colorConfig = CPColorPipelineConfiguration()
    public var colorLab = CPColorLabParameters()
    public var halation = CPHalationParameters()
    public var filmGrain = CPFilmGrainParameters()
    public var lutStack: [CPLUTAttachment] = []
    public var effectStack: [CPAppliedEffectInstance] = []
    public var scopeOverlays = CPScopeOverlayUniformsGPU()

    private let renderEngine = MetalRenderEngine.shared
    private let preRecBuffer = PreRecCircularBuffer(retentionSeconds: 6.5)

    private var isRecording = false
    private var recordingStartTimestamp: Double = 0
    private var recordingBaseDirectory: URL?
    private var originalWriter: AVAssetWriter?
    private var originalVideoInput: AVAssetWriterInput?
    private var originalAudioInput: AVAssetWriterInput?
    private var processedWriter: AVAssetWriter?
    private var processedVideoInput: AVAssetWriterInput?
    private var processedAdaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var sidecarDraft: CPSidecarDocument?
    private var recordedFrameCount: UInt32 = 0
    private var droppedFrameCount: Int = 0
    private var simulatorTimer: DispatchSourceTimer?
    private var lightTrailsAccumTexture: MTLTexture?
    private var pendingPhotoContinuation: CheckedContinuation<Data, Error>?

    public var onRenderedPreviewFrame: ((MTLTexture, CPScopesTelemetryData?) -> Void)?
    public var onRecordingTick: ((CPTimecodeSnapshot, Int) -> Void)?
    public var onInterruptionMessage: ((String) -> Void)?

    private override init() {
        super.init()
        registerSessionNotifications()
    }

    public func configureAndStart(deviceType: AVCaptureDevice.DeviceType = .builtInWideAngleCamera, position: AVCaptureDevice.Position = .back) {
        sessionQueue.async { [weak self] in
            self?.setupSessionSync(deviceType: deviceType, position: position)
        }
    }

    private func setupSessionSync(deviceType: AVCaptureDevice.DeviceType, position: AVCaptureDevice.Position) {
        #if targetEnvironment(simulator)
        startSimulatorFeed()
        return
        #else
        guard let dev = AVCaptureDevice.default(deviceType, for: .video, position: position)
                ?? AVCaptureDevice.default(for: .video) else {
            startSimulatorFeed()
            return
        }
        captureSession.beginConfiguration()
        captureSession.sessionPreset = settings.openGateEnabled ? .photo : .high

        for inp in captureSession.inputs { captureSession.removeInput(inp) }
        if let videoIn = try? AVCaptureDeviceInput(device: dev), captureSession.canAddInput(videoIn) {
            captureSession.addInput(videoIn)
            currentDevice = dev
        }
        if let mic = AVCaptureDevice.default(for: .audio),
           let micIn = try? AVCaptureDeviceInput(device: mic),
           captureSession.canAddInput(micIn) {
            captureSession.addInput(micIn)
        }

        videoOutput.alwaysDiscardsLateVideoFrames = false
        let want10Bit = dev.activeFormat.supportedColorSpaces.contains(.HLG_BT2020)
        let pixFmt = want10Bit ? kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange : kCVPixelFormatType_32BGRA
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: pixFmt]
        videoOutput.setSampleBufferDelegate(self, queue: sessionQueue)
        if captureSession.canAddOutput(videoOutput) { captureSession.addOutput(videoOutput) }

        audioOutput.setSampleBufferDelegate(self, queue: sessionQueue)
        if captureSession.canAddOutput(audioOutput) { captureSession.addOutput(audioOutput) }

        if captureSession.canAddOutput(photoOutput) {
            captureSession.addOutput(photoOutput)
            photoOutput.isHighResolutionCaptureEnabled = true
        }
        captureSession.commitConfiguration()

        applyHardwareFormatAndExposure(on: dev)
        WhiteBalanceController.shared.preserveWhiteBalanceOnLensSwitch(newDevice: dev)

        if !captureSession.isRunning {
            captureSession.startRunning()
        }
        #endif
    }

    public func stopSession() {
        simulatorTimer?.cancel()
        simulatorTimer = nil
        sessionQueue.async { [weak self] in
            if self?.captureSession.isRunning == true {
                self?.captureSession.stopRunning()
            }
        }
    }

    // MARK: - Controles Manuais (Seção 4) — Ajustáveis durante gravação!

    public func updateISOAndShutter(iso: Float?, shutterSeconds: Double?, autoMotion: Bool? = nil) {
        if let iso { settings.iso = iso; settings.autoISO = false }
        if let autoMotion { settings.autoMotionShutterEnabled = autoMotion }
        if settings.autoMotionShutterEnabled {
            settings.shutterSpeedSeconds = (settings.shutterAngleDegrees / 360.0) / max(settings.fps, 1.0)
        } else if let shutterSeconds {
            settings.shutterSpeedSeconds = shutterSeconds
            settings.autoShutter = false
        }
        recordLiveParameterEvent(path: "camera.iso", value: Double(settings.iso))
        recordLiveParameterEvent(path: "camera.shutter", value: settings.shutterSpeedSeconds)
        sessionQueue.async { [weak self] in
            guard let self, let dev = self.currentDevice else { return }
            self.applyHardwareFormatAndExposure(on: dev)
        }
    }

    public func setShutterAngle(_ degrees: Double) {
        settings.shutterAngleDegrees = min(max(degrees, 11.25), 360.0)
        if settings.autoMotionShutterEnabled {
            settings.shutterSpeedSeconds = (settings.shutterAngleDegrees / 360.0) / max(settings.fps, 1.0)
        }
        recordLiveParameterEvent(path: "camera.shutterAngle", value: settings.shutterAngleDegrees)
        updateISOAndShutter(iso: settings.autoISO ? nil : settings.iso, shutterSeconds: settings.shutterSpeedSeconds)
    }

    public func setFocus(lensPosition: Float, continuousAuto: Bool = false) {
        settings.focusPosition = min(max(lensPosition, 0.0), 1.0)
        settings.autoFocusContinuous = continuousAuto
        recordLiveParameterEvent(path: "camera.focus", value: Double(settings.focusPosition))
        sessionQueue.async { [weak self] in
            guard let dev = self?.currentDevice else { return }
            do {
                try dev.lockForConfiguration()
                if continuousAuto && dev.isFocusModeSupported(.continuousAutoFocus) {
                    dev.focusMode = .continuousAutoFocus
                } else if dev.isFocusModeSupported(.locked) {
                    dev.setFocusModeLocked(lensPosition: lensPosition, completionHandler: nil)
                }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    /// Rack Focus programável suave entre múltiplos pontos (Seção 4).
    public func executeProgrammableRackFocus(keyframes: [CPRackFocusKeyframe]) {
        guard !keyframes.isEmpty else { return }
        Task {
            for kf in keyframes {
                let start = settings.focusPosition
                let end = min(max(kf.lensPosition, 0.0), 1.0)
                let steps = max(Int(kf.durationSeconds * 30.0), 1)
                let sleepNs = UInt64((kf.durationSeconds / Double(steps)) * 1_000_000_000)
                for s in 1...steps {
                    let t = Float(s) / Float(steps)
                    let eased = t * t * (3.0 - 2.0 * t)
                    setFocus(lensPosition: start + (end - start) * eased, continuousAuto: false)
                    try? await Task.sleep(nanoseconds: sleepNs)
                }
            }
        }
    }

    /// Zoom suave programável (servo zoom) mantendo controle contínuo.
    public func animateProgrammableZoom(to targetFactor: CGFloat, durationSeconds: Double) {
        let start = settings.zoomFactor
        let steps = max(Int(durationSeconds * 30.0), 1)
        Task {
            let sleepNs = UInt64((durationSeconds / Double(steps)) * 1_000_000_000)
            for s in 1...steps {
                let t = CGFloat(s) / CGFloat(steps)
                let eased = t * t * (3.0 - 2.0 * t)
                setZoomFactor(start + (targetFactor - start) * eased)
                try? await Task.sleep(nanoseconds: sleepNs)
            }
        }
    }

    public func setZoomFactor(_ factor: CGFloat) {
        settings.zoomFactor = max(factor, 0.5)
        recordLiveParameterEvent(path: "camera.zoom", value: Double(settings.zoomFactor))
        sessionQueue.async { [weak self] in
            guard let dev = self?.currentDevice else { return }
            let clamped = min(max(factor, dev.minAvailableVideoZoomFactor), min(dev.maxAvailableVideoZoomFactor, 15.0))
            do {
                try dev.lockForConfiguration()
                dev.videoZoomFactor = clamped
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    public func executeGradualExposureTransition(targetEV: Float, durationSeconds: Double) {
        let startEV = settings.exposureBiasEV
        let steps = max(Int(durationSeconds * 24.0), 1)
        Task {
            let sleepNs = UInt64((durationSeconds / Double(steps)) * 1_000_000_000)
            for s in 1...steps {
                let t = Float(s) / Float(steps)
                let ev = startEV + (targetEV - startEV) * t
                settings.exposureBiasEV = ev
                recordLiveParameterEvent(path: "camera.exposureBias", value: Double(ev))
                sessionQueue.async { [weak self] in
                    guard let dev = self?.currentDevice else { return }
                    try? dev.lockForConfiguration()
                    dev.setExposureTargetBias(ev, completionHandler: nil)
                    dev.unlockForConfiguration()
                }
                try? await Task.sleep(nanoseconds: sleepNs)
            }
        }
    }

    public func setTorch(level: Float) {
        settings.torchLevel = min(max(level, 0), 1)
        sessionQueue.async { [weak self] in
            guard let dev = self?.currentDevice, dev.hasTorch else { return }
            do {
                try dev.lockForConfiguration()
                if level <= 0.01 {
                    dev.torchMode = .off
                } else {
                    try dev.setTorchModeOn(level: level)
                }
                dev.unlockForConfiguration()
            } catch {}
        }
    }

    public func switchLens(to deviceType: AVCaptureDevice.DeviceType, position: AVCaptureDevice.Position = .back) {
        configureAndStart(deviceType: deviceType, position: position)
    }

    private func applyHardwareFormatAndExposure(on dev: AVCaptureDevice) {
        do {
            try dev.lockForConfiguration()
            let fps = CMTimeMake(value: 1, timescale: Int32(max(settings.fps.rounded(), 1)))
            for range in dev.activeFormat.videoSupportedFrameRateRanges {
                if settings.fps >= range.minFrameRate && settings.fps <= range.maxFrameRate {
                    dev.activeVideoMinFrameDuration = fps
                    dev.activeVideoMaxFrameDuration = fps
                    break
                }
            }
            if settings.autoISO && settings.autoShutter {
                if dev.isExposureModeSupported(.continuousAutoExposure) {
                    dev.exposureMode = .continuousAutoExposure
                }
                dev.setExposureTargetBias(settings.exposureBiasEV, completionHandler: nil)
            } else if dev.isExposureModeSupported(.custom) {
                let minISO = dev.activeFormat.minISO
                let maxISO = dev.activeFormat.maxISO
                let clampedISO = min(max(settings.iso, minISO), maxISO)
                let minDur = dev.activeFormat.minExposureDuration
                let maxDur = dev.activeFormat.maxExposureDuration
                let reqDur = CMTimeMakeWithSeconds(settings.shutterSpeedSeconds, preferredTimescale: 1_000_000)
                let clampedDur = CMTimeClampToRange(reqDur, range: CMTimeRange(start: minDur, end: maxDur))
                dev.setExposureModeCustom(duration: clampedDur, iso: clampedISO, completionHandler: nil)
            }
            dev.unlockForConfiguration()
        } catch {}
    }

    // MARK: - Gravação Não Destrutiva + Pré-REC + Armazenamento Externo (Seções 4, 22, 25)

    public func resolveOutputDirectory() -> URL {
        if let customPath = settings.externalStorageBookmarkPath,
           FileManager.default.isWritableFile(atPath: customPath) {
            return URL(fileURLWithPath: customPath, isDirectory: true)
        }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        let dir = docs.appendingPathComponent("CameraProMedia", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public func startRecording() throws {
        guard !isRecording else { return }
        let outDir = resolveOutputDirectory()
        if let vals = try? outDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let free = vals.volumeAvailableCapacityForImportantUsage, free < 200_000_000 {
            throw NSError(domain: "com.camerapro.storage", code: 507, userInfo: [NSLocalizedDescriptionKey: "Espaço insuficiente (< 200 MB livres) para iniciar gravação segura."])
        }

        recordingBaseDirectory = outDir
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let baseName = "CP_\(stamp)"

        var sidecar = CPSidecarDocument(mediaFilename: "\(baseName)_orig.mov")
        sidecar.recordingMode = settings.recordingOutputMode
        sidecar.captureProfile = settings.logProfile.rawValue
        sidecar.workingColorSpace = colorConfig.workingProfile.rawValue
        sidecar.exportProfile = colorConfig.exportProfile.rawValue
        sidecar.captureBitDepth = settings.codec == .hevc10Bit || settings.codec == .proRes422HQ || settings.codec == .proRes422 ? 10 : 8
        sidecar.internalPrecision = settings.internalBitDepth
        sidecar.technicalInputLUTID = colorConfig.technicalLUTID
        sidecar.monitoringLUTID = colorConfig.monitoringLUTID
        sidecar.creativeLUTStack = lutStack
        sidecar.colorLab = colorLab
        sidecar.halation = halation
        sidecar.filmGrain = filmGrain
        sidecar.effectStack = effectStack
        sidecar.cameraMetadata = [
            "iso": "\(settings.iso)",
            "shutter": String(format: "1/%.0fs", 1.0 / max(settings.shutterSpeedSeconds, 0.0001)),
            "shutterAngle": "\(settings.shutterAngleDegrees)°",
            "fps": "\(settings.fps)",
            "offSpeedFPS": "\(settings.offSpeedConformFPS)",
            "wbKelvin": "\(WhiteBalanceController.shared.currentKelvin)",
            "wbTint": "\(WhiteBalanceController.shared.currentTint)"
        ]

        let bitRate = Int(settings.bitrateMbps * 1_000_000)
        var videoSettings: [String: Any] = [
            AVVideoCodecKey: settings.codec.avCodecType,
            AVVideoWidthKey: settings.videoWidth,
            AVVideoHeightKey: settings.videoHeight,
        ]
        if settings.codec == .hevc10Bit || settings.codec == .hevc8Bit || settings.codec == .h264 {
            videoSettings[AVVideoCompressionPropertiesKey] = [AVVideoAverageBitRateKey: bitRate]
        }

        if settings.recordingOutputMode == .cleanOriginalOnly || settings.recordingOutputMode == .simultaneousOriginalAndProcessed {
            let origURL = outDir.appendingPathComponent("\(baseName)_orig.mov")
            let w = try AVAssetWriter(outputURL: origURL, fileType: .mov)
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vIn.expectsMediaDataInRealTime = true
            if w.canAdd(vIn) { w.add(vIn) }
            originalWriter = w
            originalVideoInput = vIn
        }

        if settings.recordingOutputMode == .bakedEffectsOnly || settings.recordingOutputMode == .simultaneousOriginalAndProcessed {
            let procName = "\(baseName)_graded.mov"
            sidecar.processedSiblingFilename = procName
            let procURL = outDir.appendingPathComponent(procName)
            let w = try AVAssetWriter(outputURL: procURL, fileType: .mov)
            let vIn = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
            vIn.expectsMediaDataInRealTime = true
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(
                assetWriterInput: vIn,
                sourcePixelBufferAttributes: [
                    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                    kCVPixelBufferWidthKey as String: settings.videoWidth,
                    kCVPixelBufferHeightKey as String: settings.videoHeight,
                ]
            )
            if w.canAdd(vIn) { w.add(vIn) }
            processedWriter = w
            processedVideoInput = vIn
            processedAdaptor = adaptor
        }

        AutoStabilizeEngine.shared.startRecordingGyroSamples(rateHz: 120.0)
        self.sidecarDraft = sidecar
        self.recordedFrameCount = 0
        self.droppedFrameCount = 0
        self.recordingStartTimestamp = CACurrentMediaTime()
        self.isRecording = true

        // Se Pré-REC estiver ativo, drena imediatamente o buffer circular de 6s+ para o gravador!
        if settings.preRecEnabled {
            let preSamples = preRecBuffer.drainAll()
            for sb in preSamples {
                appendSampleBufferToOriginalWriter(sb)
            }
        }
    }

    public func stopRecording() async -> CPRecordingResult? {
        guard isRecording else { return nil }
        isRecording = false
        let duration = CACurrentMediaTime() - recordingStartTimestamp
        let gyroSamples = AutoStabilizeEngine.shared.stopRecordingGyroSamples()

        let origURL = originalWriter?.outputURL
        let procURL = processedWriter?.outputURL

        if let origWriter = originalWriter {
            originalVideoInput?.markAsFinished()
            await origWriter.finishWriting()
        }
        if let procWriter = processedWriter {
            processedVideoInput?.markAsFinished()
            await procWriter.finishWriting()
        }

        var sidecar = sidecarDraft ?? CPSidecarDocument(mediaFilename: origURL?.lastPathComponent ?? "clip.mov")
        sidecar.gyroSamples = gyroSamples
        let baseDir = recordingBaseDirectory ?? resolveOutputDirectory()
        let sidecarURL = baseDir.appendingPathComponent((origURL ?? procURL ?? baseDir.appendingPathComponent("clip.mov")).deletingPathExtension().lastPathComponent + ".cpsidecar.json")
        try? sidecar.save(to: sidecarURL)

        originalWriter = nil
        originalVideoInput = nil
        processedWriter = nil
        processedVideoInput = nil
        processedAdaptor = nil
        sidecarDraft = nil

        return CPRecordingResult(
            originalURL: origURL,
            processedURL: procURL,
            sidecarURL: sidecarURL,
            durationSeconds: duration,
            droppedFrames: droppedFrameCount
        )
    }

    /// Captura foto instantânea mesmo durante gravação de vídeo ativa (Seção 4).
    public func captureStillPhoto() async throws -> Data {
        #if targetEnvironment(simulator)
        let tex = try renderEngine.generateSyntheticTestChart(width: 1280, height: 720, phase: Float(recordedFrameCount), bitDepth: settings.internalBitDepth)
        let graded = try renderEngine.renderFrame(
            sourceTexture: tex,
            colorConfig: colorConfig,
            lutStack: lutStack,
            colorLab: colorLab,
            halation: halation,
            grain: filmGrain,
            effectStack: effectStack,
            bitDepth: settings.internalBitDepth
        )
        if let cg = renderEngine.makeCGImage(from: graded),
           let data = UIImage(cgImage: cg).jpegData(compressionQuality: 0.95) {
            return data
        }
        throw NSError(domain: "com.camerapro.photo", code: -1, userInfo: nil)
        #else
        return try await withCheckedThrowingContinuation { cont in
            sessionQueue.async { [weak self] in
                guard let self else { return }
                self.pendingPhotoContinuation = cont
                let photoSettings: AVCapturePhotoSettings
                if (self.settings.photoFormat == .bayerRAW || self.settings.photoFormat == .appleProRAW),
                   let rawType = self.photoOutput.availableRawPhotoPixelFormatTypes.first {
                    photoSettings = AVCapturePhotoSettings(rawPixelFormatType: rawType)
                } else {
                    photoSettings = AVCapturePhotoSettings()
                }
                if let mode = AVCaptureDevice.FlashMode(rawValue: self.settings.flashModeRaw),
                   self.photoOutput.supportedFlashModes.contains(mode) {
                    photoSettings.flashMode = mode
                }
                self.photoOutput.capturePhoto(with: photoSettings, delegate: self)
            }
        }
        #endif
    }

    private func recordLiveParameterEvent(path: String, value: Double) {
        guard isRecording else { return }
        let ts = CACurrentMediaTime() - recordingStartTimestamp
        sidecarDraft?.timelineParameterEvents.append(
            CPTimestampedParameterEvent(timestampSeconds: ts, parameterPath: path, previousValue: value, newValue: value)
        )
    }

    private func appendSampleBufferToOriginalWriter(_ sb: CMSampleBuffer) {
        guard let writer = originalWriter, let input = originalVideoInput else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sb)
        if writer.status == .unknown {
            writer.startWriting()
            writer.startSession(atSourceTime: pts)
        }
        if writer.status == .writing && input.isReadyForMoreMediaData {
            if !input.append(sb) {
                droppedFrameCount += 1
            }
        }
    }

    private func startSimulatorFeed() {
        simulatorTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: sessionQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(33))
        timer.setEventHandler { [weak self] in
            self?.processSimulatorTick()
        }
        simulatorTimer = timer
        timer.resume()
    }

    private func processSimulatorTick() {
        recordedFrameCount &+= 1
        let scale = renderEngine.recommendedPreviewScale()
        let w = max(Int(640.0 * scale), 320)
        let h = max(Int(360.0 * scale), 180)
        guard let src = try? renderEngine.generateSyntheticTestChart(width: w, height: h, phase: Float(recordedFrameCount) * 0.05, bitDepth: settings.internalBitDepth),
              let rendered = try? renderEngine.renderFrame(
                sourceTexture: src,
                colorConfig: colorConfig,
                lutStack: lutStack,
                colorLab: colorLab,
                halation: halation,
                grain: filmGrain,
                effectStack: effectStack,
                overlays: scopeOverlays,
                timeSeconds: Float(recordedFrameCount) / 30.0,
                frameIndex: recordedFrameCount,
                bitDepth: settings.internalBitDepth
              ) else { return }

        let scopes = (recordedFrameCount % 3 == 0) ? (try? renderEngine.computeScopes(for: rendered)) : nil
        onRenderedPreviewFrame?(rendered, scopes)
        renderEngine.texturePool?.checkin(src)

        if isRecording {
            let elapsed = CACurrentMediaTime() - recordingStartTimestamp
            let tc = CPTimecodeSnapshot.from(seconds: elapsed, fps: settings.fps, dropFrame: settings.timecodeDropFrame)
            onRecordingTick?(tc, droppedFrameCount)
        }
    }

    private func registerSessionNotifications() {
        NotificationCenter.default.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: captureSession, queue: .main) { [weak self] _ in
            self?.onInterruptionMessage?("Sessão da câmera interrompida pelo sistema; preparando retomada automática.")
        }
        NotificationCenter.default.addObserver(forName: AVCaptureSession.interruptionEndedNotification, object: captureSession, queue: .main) { [weak self] _ in
            self?.onInterruptionMessage?("Câmera retomada.")
        }
    }
}

extension CameraSessionController: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    public func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === videoOutput {
            if settings.preRecEnabled && !isRecording {
                preRecBuffer.retentionSeconds = max(settings.preRecBufferSeconds, 6.0)
                preRecBuffer.append(sampleBuffer)
            }
            if isRecording {
                appendSampleBufferToOriginalWriter(sampleBuffer)
            }
            guard let pb = CMSampleBufferGetImageBuffer(sampleBuffer),
                  let srcTex = try? renderEngine.makeTexture(from: pb, bitDepth: settings.internalBitDepth) else {
                droppedFrameCount += 1
                return
            }
            recordedFrameCount &+= 1
            guard let graded = try? renderEngine.renderFrame(
                sourceTexture: srcTex,
                colorConfig: colorConfig,
                lutStack: lutStack,
                colorLab: colorLab,
                halation: halation,
                grain: filmGrain,
                effectStack: effectStack,
                overlays: scopeOverlays,
                timeSeconds: Float(recordedFrameCount) / Float(max(settings.fps, 1)),
                frameIndex: recordedFrameCount,
                bitDepth: settings.internalBitDepth
            ) else {
                renderEngine.texturePool?.checkin(srcTex)
                return
            }
            let scopes = (recordedFrameCount % 3 == 0) ? (try? renderEngine.computeScopes(for: graded)) : nil
            onRenderedPreviewFrame?(graded, scopes)
            renderEngine.texturePool?.checkin(srcTex)

            if isRecording {
                let elapsed = CACurrentMediaTime() - recordingStartTimestamp
                onRecordingTick?(CPTimecodeSnapshot.from(seconds: elapsed, fps: settings.fps, dropFrame: settings.timecodeDropFrame), droppedFrameCount)
            }
        }
    }
}

extension CameraSessionController: AVCapturePhotoCaptureDelegate {
    public func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error {
            pendingPhotoContinuation?.resume(throwing: error)
            pendingPhotoContinuation = nil
            return
        }
        if let data = photo.fileDataRepresentation() {
            pendingPhotoContinuation?.resume(returning: data)
        } else {
            pendingPhotoContinuation?.resume(throwing: NSError(domain: "com.camerapro.photo", code: -2, userInfo: nil))
        }
        pendingPhotoContinuation = nil
    }
}
