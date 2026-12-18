import AVFoundation
import Accelerate
import CPRNNoiseC
import Foundation
import CPCoreModels

public enum CPAudioSampleRate: Double, Codable, CaseIterable, Sendable {
    case hz44100 = 44100
    case hz48000 = 48000
    case hz96000 = 96000

    public var label: String {
        switch self {
        case .hz44100: return "44.1 kHz"
        case .hz48000: return "48 kHz (Padrão Vídeo)"
        case .hz96000: return "96 kHz (Hi-Res)"
        }
    }
}

public enum CPWAVBitDepth: Int, Codable, CaseIterable, Sendable {
    case int16 = 16
    case int24 = 24
}

public struct CPAudioMeterReading: Sendable {
    public let peakLeftDB: Float
    public let peakRightDB: Float
    public let rmsLeftDB: Float
    public let rmsRightDB: Float
    public let safetyTrackPeakDB: Float
    public let isClipping: Bool

    public init(peakLeftDB: Float, peakRightDB: Float, rmsLeftDB: Float, rmsRightDB: Float, safetyTrackPeakDB: Float, isClipping: Bool) {
        self.peakLeftDB = peakLeftDB
        self.peakRightDB = peakRightDB
        self.rmsLeftDB = rmsLeftDB
        self.rmsRightDB = rmsRightDB
        self.safetyTrackPeakDB = safetyTrackPeakDB
        self.isClipping = isClipping
    }
}

public struct CPAudioDSPSettings: Codable, Equatable, Sendable {
    public var channelGainLeft: Float = 1.0
    public var channelGainRight: Float = 1.0
    public var highPassHz: Float = 80.0
    public var eqLowGainDB: Float = 0.0
    public var eqMidGainDB: Float = 0.0
    public var eqHighGainDB: Float = 0.0
    public var compressorThresholdDB: Float = -18.0
    public var compressorRatio: Float = 3.0
    public var limiterCeilingDB: Float = -0.8
    public var rnnoiseStrength: Float = 0.0 // 0.0 = desligado, 0..1 = redução neural de ruído de voz
    public var enableSafetyTrackMinus12DB: Bool = true
    public var headphoneMonitorEnabled: Bool = false
    public var recordSeparateWAV: Bool = false
    public var wavBitDepth: CPWAVBitDepth = .int24
    public var sampleRate: CPAudioSampleRate = .hz48000
    public var spatialAudioEnabled: Bool = false

    public init() {}
}

/// Invólucro Swift seguro sobre o denoiser neural em C `xiph/rnnoise` (BSD-3-Clause).
public final class CPRNNoiseProcessor: @unchecked Sendable {
    private var model: OpaquePointer?
    private var state: OpaquePointer?
    private let lock = NSLock()
    public static let frameSize = 480 // 10ms @ 48 kHz

    public init() {
        let url = Bundle.module.url(forResource: "rnnoise_weights", withExtension: "bin", subdirectory: "Resources")
            ?? Bundle.module.url(forResource: "rnnoise_weights", withExtension: "bin")
            ?? Bundle.main.url(forResource: "rnnoise_weights", withExtension: "bin")
        if let url, let m = url.path.withCString({ rnnoise_model_from_filename($0) }) {
            self.model = m
            self.state = rnnoise_create(m)
        }
    }

    deinit {
        if let state {
            rnnoise_destroy(state)
        }
        if let model {
            rnnoise_model_free(model)
        }
    }

    /// Processa um bloco arbitrário de amostras float normalizadas [-1, 1] usando blocos de 480 amostras escalados para 16-bit PCM conforme esperado pelo RNNoise.
    public func processNormalizedFloats(_ input: [Float], mix: Float = 1.0) -> [Float] {
        guard !input.isEmpty, mix > 0.001 else { return input }
        lock.lock()
        defer { lock.unlock() }
        guard let st = state else { return input }

        let n = input.count
        var out = input
        var inFrame = [Float](repeating: 0, count: Self.frameSize)
        var outFrame = [Float](repeating: 0, count: Self.frameSize)

        var idx = 0
        while idx < n {
            let chunk = min(Self.frameSize, n - idx)
            for j in 0..<Self.frameSize {
                inFrame[j] = j < chunk ? input[idx + j] * 32767.0 : 0.0
            }
            _ = outFrame.withUnsafeMutableBufferPointer { dstPtr in
                inFrame.withUnsafeBufferPointer { srcPtr in
                    rnnoise_process_frame(st, dstPtr.baseAddress, srcPtr.baseAddress)
                }
            }
            for j in 0..<chunk {
                let denoised = max(min(outFrame[j] / 32767.0, 1.0), -1.0)
                out[idx + j] = input[idx + j] * (1.0 - mix) + denoised * mix
            }
            idx += Self.frameSize
        }
        return out
    }
}

/// Motor de Áudio Profissional (Seção 24):
/// Processamento interno em 32-bit Float, RNNoise neural, EQ paramétrico + HPF, Compressor, Limitador brickwall,
/// pista de segurança -12 dB e gravação separada em WAV 16/24 bits até 96 kHz.
public final class ProAudioEngine: @unchecked Sendable {
    public static let shared = ProAudioEngine()

    private let engine = AVAudioEngine()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 4)
    private let rnnoise = CPRNNoiseProcessor()
    private var settings = CPAudioDSPSettings()
    private var wavFileMain: AVAudioFile?
    private var wavFileSafety: AVAudioFile?
    private let lock = NSLock()
    private var isRunning = false
    private var envelopeGain: Float = 1.0

    public var onMeterUpdate: ((CPAudioMeterReading) -> Void)?

    private init() {}

    public func availableInputDescriptions() -> [String] {
        let session = AVAudioSession.sharedInstance()
        return (session.availableInputs ?? []).map { "\($0.portName) (\($0.portType.rawValue))" }
    }

    public func supportsSampleRate96kHz() -> Bool {
        let session = AVAudioSession.sharedInstance()
        try? session.setPreferredSampleRate(96000)
        return session.sampleRate >= 88200 || session.preferredSampleRate >= 88200
    }

    public func updateSettings(_ newSettings: CPAudioDSPSettings) {
        lock.lock()
        self.settings = newSettings
        lock.unlock()
        applyEQBands(newSettings)
    }

    private func applyEQBands(_ s: CPAudioDSPSettings) {
        guard eqNode.bands.count >= 4 else { return }
        eqNode.bands[0].filterType = .highPass
        eqNode.bands[0].frequency = max(s.highPassHz, 20)
        eqNode.bands[0].bypass = s.highPassHz <= 22

        eqNode.bands[1].filterType = .lowShelf
        eqNode.bands[1].frequency = 180
        eqNode.bands[1].gain = s.eqLowGainDB
        eqNode.bands[1].bypass = abs(s.eqLowGainDB) < 0.05

        eqNode.bands[2].filterType = .parametric
        eqNode.bands[2].frequency = 1200
        eqNode.bands[2].bandwidth = 1.2
        eqNode.bands[2].gain = s.eqMidGainDB
        eqNode.bands[2].bypass = abs(s.eqMidGainDB) < 0.05

        eqNode.bands[3].filterType = .highShelf
        eqNode.bands[3].frequency = 6500
        eqNode.bands[3].gain = s.eqHighGainDB
        eqNode.bands[3].bypass = abs(s.eqHighGainDB) < 0.05
    }

    /// Processa um buffer estéreo/mono em 32-bit Float aplicando ganho por canal, RNNoise, Compressor, Limiter e gerando pista de segurança -12 dB.
    public func processFloat32Buffer(
        left: [Float],
        right: [Float],
        settings s: CPAudioDSPSettings
    ) -> (mainLeft: [Float], mainRight: [Float], safetyLeft: [Float], meters: CPAudioMeterReading) {
        let count = min(left.count, right.count)
        guard count > 0 else {
            return ([], [], [], CPAudioMeterReading(peakLeftDB: -90, peakRightDB: -90, rmsLeftDB: -90, rmsRightDB: -90, safetyTrackPeakDB: -90, isClipping: false))
        }

        var lProc = left.map { $0 * s.channelGainLeft }
        var rProc = right.map { $0 * s.channelGainRight }

        if s.rnnoiseStrength > 0.01 {
            lProc = rnnoise.processNormalizedFloats(lProc, mix: s.rnnoiseStrength)
            rProc = rnnoise.processNormalizedFloats(rProc, mix: s.rnnoiseStrength)
        }

        // Compressor + Limitador True-Peak em 32-bit Float
        let threshLin = powf(10.0, s.compressorThresholdDB / 20.0)
        let ratio = max(s.compressorRatio, 1.0)
        let ceilingLin = powf(10.0, s.limiterCeilingDB / 20.0)
        let safetyScale: Float = s.enableSafetyTrackMinus12DB ? powf(10.0, -12.0 / 20.0) : 1.0

        var safetyL = [Float](repeating: 0, count: count)
        var peakL: Float = 1e-6, peakR: Float = 1e-6, sumSqL: Float = 0, sumSqR: Float = 0, safetyPeak: Float = 1e-6
        var clipping = false

        for i in 0..<count {
            safetyL[i] = max(min(left[i] * safetyScale, 1.0), -1.0)
            safetyPeak = max(safetyPeak, abs(safetyL[i]))

            let level = max(abs(lProc[i]), abs(rProc[i]))
            var targetGain: Float = 1.0
            if level > threshLin && level > 1e-6 {
                let overDB = 20.0 * log10f(level / threshLin)
                let reducedDB = overDB * (1.0 - 1.0 / ratio)
                targetGain = powf(10.0, -reducedDB / 20.0)
            }
            let coeff: Float = targetGain < envelopeGain ? 0.15 : 0.01
            envelopeGain = envelopeGain * (1.0 - coeff) + targetGain * coeff

            var oL = lProc[i] * envelopeGain
            var oR = rProc[i] * envelopeGain

            // Brickwall Limiter suave
            let mx = max(abs(oL), abs(oR))
            if mx > ceilingLin {
                let limG = ceilingLin / mx
                oL *= limG
                oR *= limG
                clipping = true
            }

            lProc[i] = oL
            rProc[i] = oR
            peakL = max(peakL, abs(oL))
            peakR = max(peakR, abs(oR))
            sumSqL += oL * oL
            sumSqR += oR * oR
        }

        let toDB: (Float) -> Float = { v in max(20.0 * log10f(max(v, 1e-5)), -96.0) }
        let meters = CPAudioMeterReading(
            peakLeftDB: toDB(peakL),
            peakRightDB: toDB(peakR),
            rmsLeftDB: toDB(sqrt(sumSqL / Float(count))),
            rmsRightDB: toDB(sqrt(sumSqR / Float(count))),
            safetyTrackPeakDB: toDB(safetyPeak),
            isClipping: clipping
        )
        return (lProc, rProc, safetyL, meters)
    }

    public func startSeparateWAVRecording(outputDirectory: URL, baseFilename: String) throws -> (mainWAV: URL, safetyWAV: URL?) {
        let s: CPAudioDSPSettings = { lock.lock(); defer { lock.unlock() }; return settings }()
        let mainURL = outputDirectory.appendingPathComponent("\(baseFilename)_audio.wav")
        let safetyURL = s.enableSafetyTrackMinus12DB ? outputDirectory.appendingPathComponent("\(baseFilename)_safety_minus12dB.wav") : nil

        let settingsDict: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: s.sampleRate.rawValue,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: s.wavBitDepth.rawValue,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false,
        ]
        let fileMain = try AVAudioFile(forWriting: mainURL, settings: settingsDict)
        let fileSafety = try safetyURL.map { try AVAudioFile(forWriting: $0, settings: settingsDict) }
        lock.lock()
        self.wavFileMain = fileMain
        self.wavFileSafety = fileSafety
        lock.unlock()
        return (mainURL, safetyURL)
    }

    public func stopSeparateWAVRecording() {
        lock.lock()
        wavFileMain = nil
        wavFileSafety = nil
        lock.unlock()
    }

    public func startLiveCaptureSession() throws {
        guard !isRunning else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .videoRecording, options: [.defaultToSpeaker, .allowBluetooth])
        try session.setPreferredSampleRate(settings.sampleRate.rawValue)
        try session.setActive(true)

        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.channelCount > 0 else { return }

        engine.attach(eqNode)
        engine.connect(input, to: eqNode, format: format)

        eqNode.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
            guard let self, let data = buffer.floatChannelData else { return }
            let n = Int(buffer.frameLength)
            let ch0 = Array(UnsafeBufferPointer(start: data[0], count: n))
            let ch1 = format.channelCount > 1 ? Array(UnsafeBufferPointer(start: data[1], count: n)) : ch0
            self.lock.lock()
            let curSettings = self.settings
            let fMain = self.wavFileMain
            let fSafe = self.wavFileSafety
            self.lock.unlock()

            let processed = self.processFloat32Buffer(left: ch0, right: ch1, settings: curSettings)
            self.onMeterUpdate?(processed.meters)

            if let fMain, let outBuf = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(n)) {
                outBuf.frameLength = AVAudioFrameCount(n)
                if let outCh = outBuf.floatChannelData {
                    _ = processed.mainLeft.withUnsafeBufferPointer { memcpy(outCh[0], $0.baseAddress!, n * 4) }
                    if format.channelCount > 1 {
                        _ = processed.mainRight.withUnsafeBufferPointer { memcpy(outCh[1], $0.baseAddress!, n * 4) }
                    }
                }
                try? fMain.write(from: outBuf)
            }
            if let fSafe, let safeBuf = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: AVAudioFrameCount(n)) {
                safeBuf.frameLength = AVAudioFrameCount(n)
                if let safeCh = safeBuf.floatChannelData {
                    _ = processed.safetyLeft.withUnsafeBufferPointer { memcpy(safeCh[0], $0.baseAddress!, n * 4) }
                    if format.channelCount > 1 {
                        _ = processed.safetyLeft.withUnsafeBufferPointer { memcpy(safeCh[1], $0.baseAddress!, n * 4) }
                    }
                }
                try? fSafe.write(from: safeBuf)
            }
        }

        try engine.start()
        isRunning = true
    }

    public func stopLiveCaptureSession() {
        guard isRunning else { return }
        eqNode.removeTap(onBus: 0)
        engine.stop()
        stopSeparateWAVRecording()
        isRunning = false
    }
}
