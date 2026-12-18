import Foundation

public enum CPRecordingOutputMode: String, Codable, CaseIterable, Sendable {
    case cleanOriginalOnly = "Apenas Original Limpo"
    case bakedEffectsOnly = "Com Efeitos Incorporados"
    case simultaneousOriginalAndProcessed = "Simultâneo: Original + Processado"
}

public enum CPInternalBitDepthMode: String, Codable, CaseIterable, Sendable {
    case float16 = "16-bit Float Linear (Padrão)"
    case float32 = "32-bit Float Mastering"
}

public struct CPColorLabParameters: Codable, Equatable, Sendable {
    public var exposureEV: Float = 0.0
    public var contrast: Float = 0.0
    public var saturation: Float = 0.0
    public var vibrance: Float = 0.0
    public var temperatureKelvin: Float = 5600.0
    public var tint: Float = 0.0
    public var shadows: Float = 0.0
    public var highlights: Float = 0.0
    public var whites: Float = 0.0
    public var blacks: Float = 0.0
    public var liftRGB: [Float] = [0, 0, 0]
    public var gammaRGB: [Float] = [0, 0, 0]
    public var gainRGB: [Float] = [0, 0, 0]
    public var offsetRGB: [Float] = [0, 0, 0]
    public var splitToneShadowHue: Float = 0.0
    public var splitToneShadowSat: Float = 0.0
    public var splitToneHighlightHue: Float = 0.0
    public var splitToneHighlightSat: Float = 0.0
    public var splitToneBalance: Float = 0.0
    public var skinToneWarmth: Float = 0.0
    public var skinToneSmoothing: Float = 0.0
    public var sharpness: Float = 0.0
    public var clarity: Float = 0.0
    public var texture: Float = 0.0
    public var dehaze: Float = 0.0
    public var vignetteAmount: Float = 0.0
    public var vignetteMidpoint: Float = 0.5
    public var blackPedestalRGB: [Float] = [0, 0, 0]
    public var hslHue8: [Float] = Array(repeating: 0, count: 8)
    public var hslSat8: [Float] = Array(repeating: 0, count: 8)
    public var hslLum8: [Float] = Array(repeating: 0, count: 8)
    public var curveMasterPoints: [[Float]] = [[0, 0], [0.25, 0.25], [0.5, 0.5], [0.75, 0.75], [1, 1]]
    public var curveRedPoints: [[Float]] = [[0, 0], [0.5, 0.5], [1, 1]]
    public var curveGreenPoints: [[Float]] = [[0, 0], [0.5, 0.5], [1, 1]]
    public var curveBluePoints: [[Float]] = [[0, 0], [0.5, 0.5], [1, 1]]
    public var channelMixerMatrix: [Float] = [1, 0, 0, 0, 1, 0, 0, 0, 1]
    public var useACESTransform: Bool = false

    public init() {}
}

public struct CPHalationParameters: Codable, Equatable, Sendable {
    public var enabled: Bool = false
    public var intensity: Float = 0.0
    public var colorHue: Float = 0.025
    public var radius: Float = 8.0
    public var dispersion: Float = 0.45
    public var threshold: Float = 0.72
    public var softness: Float = 0.60
    public var mix: Float = 1.0

    public init() {}
}

public struct CPFilmGrainParameters: Codable, Equatable, Sendable {
    public var enabled: Bool = false
    public var intensity: Float = 0.0
    public var size: Float = 1.0
    public var luminanceResponse: Float = 0.65
    public var chromaVariation: Float = 0.35
    public var temporalSeedRate: Float = 1.0

    public init() {}
}

public struct CPLUTAttachment: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var lutID: String
    public var lutName: String
    public var intensity: Float // 0.0 ... 2.0 (0% a 200%)
    public var isMonitoringOnly: Bool

    public init(id: UUID = UUID(), lutID: String, lutName: String, intensity: Float = 1.0, isMonitoringOnly: Bool = false) {
        self.id = id
        self.lutID = lutID
        self.lutName = lutName
        self.intensity = intensity
        self.isMonitoringOnly = isMonitoringOnly
    }
}

public struct CPTimestampedParameterEvent: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let timestampSeconds: Double
    public let parameterPath: String
    public let previousValue: Double
    public let newValue: Double

    public init(
        id: UUID = UUID(),
        timestampSeconds: Double,
        parameterPath: String,
        previousValue: Double,
        newValue: Double
    ) {
        self.id = id
        self.timestampSeconds = timestampSeconds
        self.parameterPath = parameterPath
        self.previousValue = previousValue
        self.newValue = newValue
    }
}

public struct CPGyroSample: Codable, Equatable, Sendable {
    public let timestamp: Double
    public let qx: Double
    public let qy: Double
    public let qz: Double
    public let qw: Double

    public init(timestamp: Double, qx: Double, qy: Double, qz: Double, qw: Double) {
        self.timestamp = timestamp
        self.qx = qx
        self.qy = qy
        self.qz = qz
        self.qw = qw
    }
}

public struct CPMaskKeyframeRecord: Codable, Equatable, Sendable {
    public let timeSeconds: Double
    public var centerX: Float
    public var centerY: Float
    public var radiusX: Float
    public var radiusY: Float
    public var angleRadians: Float
    public var opacity: Float

    public init(timeSeconds: Double, centerX: Float = 0.5, centerY: Float = 0.5, radiusX: Float = 0.35, radiusY: Float = 0.35, angleRadians: Float = 0, opacity: Float = 1.0) {
        self.timeSeconds = timeSeconds
        self.centerX = centerX
        self.centerY = centerY
        self.radiusX = radiusX
        self.radiusY = radiusY
        self.angleRadians = angleRadians
        self.opacity = opacity
    }
}

public struct CPMaskRecord: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var kind: String
    public var booleanOperation: String // add, subtract, intersect, replace
    public var isInverted: Bool
    public var feather: Float
    public var intensity: Float
    public var temporalSmoothing: Float
    public var keyframes: [CPMaskKeyframeRecord]
    public var localColorLab: CPColorLabParameters
    public var localEffects: [CPAppliedEffectInstance]

    public init(
        id: UUID = UUID(),
        name: String,
        kind: String,
        booleanOperation: String = "add",
        isInverted: Bool = false,
        feather: Float = 0.15,
        intensity: Float = 1.0,
        temporalSmoothing: Float = 0.75,
        keyframes: [CPMaskKeyframeRecord] = [],
        localColorLab: CPColorLabParameters = CPColorLabParameters(),
        localEffects: [CPAppliedEffectInstance] = []
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.booleanOperation = booleanOperation
        self.isInverted = isInverted
        self.feather = feather
        self.intensity = intensity
        self.temporalSmoothing = temporalSmoothing
        self.keyframes = keyframes
        self.localColorLab = localColorLab
        self.localEffects = localEffects
    }
}

public struct CPSidecarDocument: Codable, Equatable, Sendable {
    public var schemaVersion: Int = 1
    public var mediaFilename: String
    public var processedSiblingFilename: String?
    public var createdAt: Date = Date()
    public var recordingMode: CPRecordingOutputMode = .cleanOriginalOnly
    public var captureProfile: String = "Rec.709"
    public var workingColorSpace: String = "ACEScg Linear"
    public var exportProfile: String = "Rec.709"
    public var captureBitDepth: Int = 10
    public var internalPrecision: CPInternalBitDepthMode = .float16
    public var technicalInputLUTID: String?
    public var monitoringLUTID: String?
    public var creativeLUTStack: [CPLUTAttachment] = []
    public var colorLab: CPColorLabParameters = CPColorLabParameters()
    public var halation: CPHalationParameters = CPHalationParameters()
    public var filmGrain: CPFilmGrainParameters = CPFilmGrainParameters()
    public var effectStack: [CPAppliedEffectInstance] = []
    public var masks: [CPMaskRecord] = []
    public var autoModeEnabled: Bool = false
    public var autoModeReasons: [String] = []
    public var autoStabilizeEnabled: Bool = false
    public var stabilizationCropFactor: Double = 1.0
    public var gyroSamples: [CPGyroSample] = []
    public var cameraMetadata: [String: String] = [:]
    public var timelineParameterEvents: [CPTimestampedParameterEvent] = []

    public init(mediaFilename: String) {
        self.mediaFilename = mediaFilename
    }

    public func save(to sidecarURL: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(self)
        try data.write(to: sidecarURL, options: .atomic)
    }

    public static func load(from sidecarURL: URL) throws -> CPSidecarDocument {
        let data = try Data(contentsOf: sidecarURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(CPSidecarDocument.self, from: data)
    }
}
