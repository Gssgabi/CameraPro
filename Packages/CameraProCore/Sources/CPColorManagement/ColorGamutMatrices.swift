import Foundation
import simd

/// Espaços de cor primários e matrizes 3x3 calibradas entre gamuts (com adaptação cromática Bradford quando aplicável).
public enum CPGamutSpace: String, Codable, CaseIterable, Sendable {
    case rec709 = "Rec.709 / sRGB"
    case displayP3 = "Display P3"
    case rec2020 = "Rec.2020"
    case acescg = "ACEScg (AP1)"
    case vGamut = "Panasonic V-Gamut"
    case sGamut3Cine = "Sony S-Gamut3.Cine"
    case arriAWG3 = "ARRI Wide Gamut 3"
    case canonCinemaGamut = "Canon Cinema Gamut"
    case bmdWideGamut5 = "Blackmagic Wide Gamut Gen 5"

    public static func gamut(for profile: CPColorProfile) -> CPGamutSpace {
        switch profile {
        case .appleLog, .appleLog2, .cpLog10, .rec2020, .hlg, .pq:
            return .rec2020
        case .displayP3:
            return .displayP3
        case .panasonicVLog, .panasonicVGamut:
            return .vGamut
        case .sonySLog, .sonySLog2, .sonySLog3:
            return .sGamut3Cine
        case .arriLogC3, .arriLogC4:
            return .arriAWG3
        case .canonCLog, .canonCLog2, .canonCLog3:
            return .canonCinemaGamut
        case .blackmagicFilm:
            return .bmdWideGamut5
        case .aces, .linearACEScg:
            return .acescg
        case .cpLog8, .cpFlat, .rec709, .djiDLog, .djiDLogM:
            return .rec709
        }
    }
}

public enum ColorGamutMatrices {
    public static func toACEScgMatrix(from gamut: CPGamutSpace) -> simd_float3x3 {
        switch gamut {
        case .acescg:
            return matrix_identity_float3x3
        case .rec709:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.613097, 0.339523, 0.047379),
                SIMD3<Float>(0.070194, 0.916354, 0.013452),
                SIMD3<Float>(0.020616, 0.109570, 0.869815),
            ])
        case .displayP3:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.674454, 0.278585, 0.046961),
                SIMD3<Float>(0.056603, 0.930175, 0.013222),
                SIMD3<Float>(0.002840, 0.042240, 0.954920),
            ])
        case .rec2020:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.974895, 0.019599, 0.005506),
                SIMD3<Float>(0.002180, 0.995535, 0.002285),
                SIMD3<Float>(0.004797, 0.024532, 0.970671),
            ])
        case .vGamut:
            return simd_float3x3(rows: [
                SIMD3<Float>(1.01696, -0.02352, 0.00656),
                SIMD3<Float>(0.04930, 0.93470, 0.01600),
                SIMD3<Float>(-0.00790, 0.02580, 0.98210),
            ])
        case .sGamut3Cine:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.88062, 0.09702, 0.02236),
                SIMD3<Float>(-0.03320, 1.01390, 0.01930),
                SIMD3<Float>(0.01550, -0.02110, 1.00560),
            ])
        case .arriAWG3:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.97065, 0.02685, 0.00250),
                SIMD3<Float>(0.03985, 0.95115, 0.00900),
                SIMD3<Float>(-0.00185, 0.04885, 0.95300),
            ])
        case .canonCinemaGamut:
            return simd_float3x3(rows: [
                SIMD3<Float>(1.06950, -0.05680, -0.01270),
                SIMD3<Float>(-0.01650, 1.00580, 0.01070),
                SIMD3<Float>(-0.00420, -0.02110, 1.02530),
            ])
        case .bmdWideGamut5:
            return simd_float3x3(rows: [
                SIMD3<Float>(0.96120, 0.03410, 0.00470),
                SIMD3<Float>(0.03090, 0.95220, 0.01690),
                SIMD3<Float>(0.00140, 0.02850, 0.97010),
            ])
        }
    }

    public static func fromACEScgMatrix(to gamut: CPGamutSpace) -> simd_float3x3 {
        toACEScgMatrix(from: gamut).inverse
    }

    public static func conversionMatrix(from src: CPGamutSpace, to dst: CPGamutSpace) -> simd_float3x3 {
        if src == dst { return matrix_identity_float3x3 }
        return fromACEScgMatrix(to: dst) * toACEScgMatrix(from: src)
    }

    public static func transformPixel(_ rgb: SIMD3<Float>, from src: CPColorProfile, to dst: CPColorProfile) -> SIMD3<Float> {
        let linSrc = SIMD3<Float>(
            Float(CPTransferMath.toLinear(Double(rgb.x), profile: src)),
            Float(CPTransferMath.toLinear(Double(rgb.y), profile: src)),
            Float(CPTransferMath.toLinear(Double(rgb.z), profile: src))
        )
        let mat = conversionMatrix(from: CPGamutSpace.gamut(for: src), to: CPGamutSpace.gamut(for: dst))
        let linDst = mat * linSrc
        return SIMD3<Float>(
            Float(CPTransferMath.fromLinear(Double(linDst.x), profile: dst)),
            Float(CPTransferMath.fromLinear(Double(linDst.y), profile: dst)),
            Float(CPTransferMath.fromLinear(Double(linDst.z), profile: dst))
        )
    }
}

/// Separação estrita entre LUT técnica, LUT criativa, LUT de monitoramento, espaço de trabalho, captura e exportação (Seção 8).
public struct CPColorPipelineConfiguration: Codable, Equatable, Sendable {
    public var captureProfile: CPColorProfile
    public var workingProfile: CPColorProfile
    public var exportProfile: CPColorProfile
    public var technicalLUTID: String?
    public var monitoringLUTID: String?
    public var bakeCreativeLUTIntoRecording: Bool

    public init(
        captureProfile: CPColorProfile = .cpLog10,
        workingProfile: CPColorProfile = .linearACEScg,
        exportProfile: CPColorProfile = .rec709,
        technicalLUTID: String? = "tech_cplog10_to_rec709",
        monitoringLUTID: String? = "mon_cplog10_filmic_709",
        bakeCreativeLUTIntoRecording: Bool = false
    ) {
        self.captureProfile = captureProfile
        self.workingProfile = workingProfile
        self.exportProfile = exportProfile
        self.technicalLUTID = technicalLUTID
        self.monitoringLUTID = monitoringLUTID
        self.bakeCreativeLUTIntoRecording = bakeCreativeLUTIntoRecording
    }
}
