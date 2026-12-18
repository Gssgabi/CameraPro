import Foundation
import simd

/// Todos os 20 perfis de cor, curvas Log e transferências HDR suportadas (Seções 6, 7 e 8).
public enum CPColorProfile: String, Codable, CaseIterable, Identifiable, Sendable {
    case appleLog = "Apple Log"
    case appleLog2 = "Apple Log 2"
    case cpLog10 = "CPLog10 (Log Universal 10-bit)"
    case cpLog8 = "CPLog8 (Log Personalizado 8-bit)"
    case cpFlat = "CPFlat (Perfil Flat Personalizado)"
    case panasonicVLog = "Panasonic V-Log"
    case panasonicVGamut = "Panasonic V-Gamut"
    case sonySLog = "Sony S-Log"
    case sonySLog2 = "Sony S-Log2"
    case sonySLog3 = "Sony S-Log3"
    case canonCLog = "Canon C-Log"
    case canonCLog2 = "Canon C-Log2"
    case canonCLog3 = "Canon C-Log3"
    case blackmagicFilm = "Blackmagic Film"
    case djiDLog = "DJI D-Log"
    case djiDLogM = "DJI D-Log M"
    case arriLogC3 = "ARRI LogC3"
    case arriLogC4 = "ARRI LogC4"
    case rec709 = "Rec.709"
    case rec2020 = "Rec.2020"
    case displayP3 = "Display P3"
    case hlg = "HLG (BT.2100)"
    case pq = "PQ (SMPTE ST.2084)"
    case aces = "ACES (ACEScct / AP1)"
    case linearACEScg = "ACEScg (Linear Light AP1)"

    public var id: String { rawValue }

    public var isLogarithmic: Bool {
        switch self {
        case .rec709, .rec2020, .displayP3, .hlg, .pq, .linearACEScg:
            return false
        default:
            return true
        }
    }

    public var documentationSummary: String {
        switch self {
        case .appleLog:
            return "Apple Log nativo (BT.2020 linear-to-log2 piecewise, R_0 = -0.05641088, disponível no iPhone 15 Pro+)."
        case .appleLog2:
            return "Apple Log 2 nativo com extensão de latitude e proteção de altas luzes em dispositivos compatíveis."
        case .cpLog10:
            return "Curva logarítmica proprietária aberta (a*log10(L+b)+c) alimentada por captura HDR HLG 10-bit BT.2020 (ideal para iPhone 12 Pro, 13 Pro e 14 Pro)."
        case .cpLog8:
            return "Curva logarítmica suavizada para sensores de 8 bits que preserva gradações tonais sem prometer recuperação além da captura original."
        case .cpFlat:
            return "Perfil Flat de baixo contraste e saturação neutra para flexibilidade em SDR."
        case .panasonicVLog, .panasonicVGamut:
            return "Curva Panasonic V-Log (cut = 0.01) e primárias V-Gamut."
        case .sonySLog, .sonySLog2, .sonySLog3:
            return "Curvas logarítmicas Sony S-Log / S-Log2 / S-Log3 (S-Gamut3.Cine)."
        case .canonCLog, .canonCLog2, .canonCLog3:
            return "Curvas logarítmicas Canon C-Log / C-Log2 / C-Log3."
        case .blackmagicFilm:
            return "Blackmagic Film Gen 5 com gamut expandido."
        case .djiDLog, .djiDLogM:
            return "Perfis DJI D-Log e D-Log M para drones e câmeras de ação."
        case .arriLogC3, .arriLogC4:
            return "Curvas ARRI LogC3 (EI 800 / AWG3) e LogC4 (AWG4)."
        case .rec709:
            return "BT.709 SDR padrão (OETF gama ~2.4)."
        case .rec2020:
            return "Ultra Wide Gamut ITU-R BT.2020."
        case .displayP3:
            return "Apple Display P3 D65 de ampla gama."
        case .hlg:
            return "Hybrid Log-Gamma (ITU-R BT.2100 ARIB STD-B67)."
        case .pq:
            return "Perceptual Quantizer (SMPTE ST.2084 HDR)."
        case .aces, .linearACEScg:
            return "Academy Color Encoding System (ACEScct / espaço linear de trabalho ACEScg AP1)."
        }
    }

    public var associatedTechnicalLUTID: String? {
        switch self {
        case .appleLog: return "tech_apple_log_to_rec709"
        case .appleLog2: return "tech_apple_log2_to_rec709"
        case .cpLog10: return "tech_cplog10_to_rec709"
        case .cpLog8: return "tech_cplog8_to_rec709"
        case .cpFlat: return "tech_cpflat_to_rec709"
        case .panasonicVLog, .panasonicVGamut: return "tech_panasonic_vlog_to_rec709"
        case .sonySLog: return "tech_sony_slog_to_rec709"
        case .sonySLog2: return "tech_sony_slog2_to_rec709"
        case .sonySLog3: return "tech_sony_slog3_cine_to_rec709"
        case .canonCLog: return "tech_canon_clog_to_rec709"
        case .canonCLog2: return "tech_canon_clog2_to_rec709"
        case .canonCLog3: return "tech_canon_clog3_to_rec709"
        case .blackmagicFilm: return "tech_bmd_film_gen5_to_rec709"
        case .djiDLog: return "tech_dji_dlog_to_rec709"
        case .djiDLogM: return "tech_dji_dlog_m_to_rec709"
        case .arriLogC3: return "tech_arri_logc3_to_rec709"
        case .arriLogC4: return "tech_arri_logc4_to_rec709"
        case .aces: return "tech_acescct_to_rec709"
        case .hlg: return "tech_rec2020_hlg_to_rec709"
        case .pq: return "tech_pq_st2084_to_rec709"
        case .rec2020: return "tech_rec2020_to_rec709"
        case .rec709, .displayP3, .linearACEScg: return nil
        }
    }
}

public enum CPTransferMath {
    // MARK: - Apple Log (Official Whitepaper)
    private static let appleR0: Double = -0.05641088
    private static let appleRt: Double = 0.01
    private static let appleC: Double = 47.28711236
    private static let appleBeta: Double = 0.00964052
    private static let appleGamma: Double = 0.08550479
    private static let appleDelta: Double = 0.69336945

    public static func encodeAppleLog(_ r: Double) -> Double {
        let clamped = max(r, appleR0)
        if clamped >= appleRt {
            return appleGamma * log2(clamped + appleBeta) + appleDelta
        }
        let d = clamped - appleR0
        return appleC * d * d
    }

    public static func decodeAppleLog(_ p: Double) -> Double {
        let pt = appleC * pow(appleRt - appleR0, 2)
        if p >= pt {
            return pow(2.0, (p - appleDelta) / appleGamma) - appleBeta
        }
        return sqrt(max(p, 0.0) / appleC) + appleR0
    }

    // MARK: - CPLog10 (Calibrated 10-bit Custom Log for HLG HDR sensors e.g. iPhone 12 Pro)
    private static let cpCut: Double = 0.008
    private static let cpA: Double = 0.244
    private static let cpB: Double = 0.012
    private static let cpC: Double = 0.598
    private static let cpD: Double = 7.85

    public static func encodeCPLog10(_ linear: Double) -> Double {
        let l = max(linear, 0.0)
        if l >= cpCut {
            return cpA * log10(l + cpB) + cpC
        }
        let vCut = cpA * log10(cpCut + cpB) + cpC
        return l * cpD + (vCut - cpCut * cpD)
    }

    public static func decodeCPLog10(_ code: Double) -> Double {
        let vCut = cpA * log10(cpCut + cpB) + cpC
        if code >= vCut {
            return pow(10.0, (code - cpC) / cpA) - cpB
        }
        return (code - (vCut - cpCut * cpD)) / cpD
    }

    // MARK: - CPLog8 & CPFlat (8-bit SDR Smooth Log & Flat Profiles)
    public static func encodeCPLog8(_ linear: Double) -> Double {
        let l = max(linear, 0.0)
        return min(max(0.08 + 0.84 * pow(l / (1.0 + 0.18 * l), 1.0 / 2.8), 0.0), 1.0)
    }

    public static func decodeCPLog8(_ code: Double) -> Double {
        let norm = max((code - 0.08) / 0.84, 0.0)
        let r = pow(norm, 2.8)
        return r / max(1.0 - 0.18 * r, 0.05)
    }

    public static func encodeCPFlat(_ linear: Double) -> Double {
        let l = max(linear, 0.0)
        return min(max(0.045 + 0.91 * encodeRec709(l), 0.0), 1.0)
    }

    public static func decodeCPFlat(_ code: Double) -> Double {
        return decodeRec709(max((code - 0.045) / 0.91, 0.0))
    }

    // MARK: - Rec.709 / sRGB
    public static func encodeRec709(_ linear: Double) -> Double {
        let l = max(linear, 0.0)
        return l < 0.018 ? 4.5 * l : 1.099 * pow(l, 0.45) - 0.099
    }

    public static func decodeRec709(_ v: Double) -> Double {
        return v < 0.081 ? v / 4.5 : pow(max((v + 0.099) / 1.099, 0.0), 1.0 / 0.45)
    }

    // MARK: - HLG (ARIB STD-B67 / BT.2100)
    private static let hlgA = 0.17883277
    private static let hlgB = 1.0 - 4.0 * 0.17883277
    private static let hlgC = 0.5 - 0.17883277 * log(4.0 * 0.17883277)

    public static func encodeHLG(_ sceneLinear: Double) -> Double {
        let e = max(sceneLinear, 0.0)
        return e <= (1.0 / 12.0) ? sqrt(3.0 * e) : hlgA * log(12.0 * e - hlgB) + hlgC
    }

    public static func decodeHLG(_ signal: Double) -> Double {
        let s = max(signal, 0.0)
        return s <= 0.5 ? (s * s) / 3.0 : (exp((s - hlgC) / hlgA) + hlgB) / 12.0
    }

    // MARK: - PQ (SMPTE ST.2084) normalized so 1.0 linear = 100 nits
    private static let pqM1 = 2610.0 / 16384.0
    private static let pqM2 = (2523.0 / 4096.0) * 128.0
    private static let pqC1 = 3424.0 / 4096.0
    private static let pqC2 = (2413.0 / 4096.0) * 32.0
    private static let pqC3 = (2392.0 / 4096.0) * 32.0

    public static func encodePQ(_ sceneLinear: Double) -> Double {
        let y = max(sceneLinear / 100.0, 0.0)
        let ym1 = pow(y, pqM1)
        return pow((pqC1 + pqC2 * ym1) / (1.0 + pqC3 * ym1), pqM2)
    }

    public static func decodePQ(_ n: Double) -> Double {
        let np = pow(max(n, 0.0), 1.0 / pqM2)
        let num = max(np - pqC1, 0.0)
        let den = max(pqC2 - pqC3 * np, 1e-6)
        return pow(num / den, 1.0 / pqM1) * 100.0
    }

    // MARK: - Panasonic V-Log
    public static func encodeVLog(_ l: Double) -> Double {
        l < 0.01 ? 5.6 * l + 0.125 : 0.241514 * log10(l + 0.00873) + 0.598206
    }

    public static func decodeVLog(_ v: Double) -> Double {
        v < 0.181 ? (v - 0.125) / 5.6 : pow(10.0, (v - 0.598206) / 0.241514) - 0.00873
    }

    // MARK: - Sony S-Log / S-Log2 / S-Log3
    public static func encodeSLog(_ l: Double) -> Double {
        let t = max(l, -0.02)
        return 0.432699 * log10(max(t + 0.037584, 1e-6)) + 0.616596 + 0.03
    }

    public static func decodeSLog(_ s: Double) -> Double {
        pow(10.0, (s - 0.646596) / 0.432699) - 0.037584
    }

    public static func encodeSLog2(_ l: Double) -> Double {
        l >= 0.0 ? (0.432699 * log10(l * 155.0 / 219.0 + 0.037584) + 0.646596) : l * 3.53881278538813 + 0.030001222851889303
    }

    public static func decodeSLog2(_ s: Double) -> Double {
        s >= 0.030001222851889303 ? 219.0 * (pow(10.0, (s - 0.646596) / 0.432699) - 0.037584) / 155.0 : (s - 0.030001222851889303) / 3.53881278538813
    }

    public static func encodeSLog3(_ l: Double) -> Double {
        l >= 0.01125 ? (420.0 + log10((l + 0.01) / 0.19) * 261.5) / 1023.0 : (l * (171.2102946929 - 95.0) / 0.01125 + 95.0) / 1023.0
    }

    public static func decodeSLog3(_ s: Double) -> Double {
        let cut = 171.2102946929 / 1023.0
        return s >= cut ? pow(10.0, (s * 1023.0 - 420.0) / 261.5) * 0.19 - 0.01 : (s * 1023.0 - 95.0) * 0.01125 / (171.2102946929 - 95.0)
    }

    // MARK: - Canon C-Log / C-Log2 / C-Log3
    public static func encodeCLog(_ l: Double) -> Double {
        l >= 0.0 ? 0.529136 * log10(10.1596 * l + 1.0) + 0.0730597 : -0.529136 * log10(-10.1596 * l + 1.0) + 0.0730597
    }

    public static func decodeCLog(_ c: Double) -> Double {
        c >= 0.0730597 ? (pow(10.0, (c - 0.0730597) / 0.529136) - 1.0) / 10.1596 : -(pow(10.0, (0.0730597 - c) / 0.529136) - 1.0) / 10.1596
    }

    public static func encodeCLog2(_ l: Double) -> Double {
        l >= 0.0 ? 0.24136077 * log10(87.099375 * l + 1.0) + 0.092864125 : -0.24136077 * log10(-87.099375 * l + 1.0) + 0.092864125
    }

    public static func decodeCLog2(_ c: Double) -> Double {
        c >= 0.092864125 ? (pow(10.0, (c - 0.092864125) / 0.24136077) - 1.0) / 87.099375 : -(pow(10.0, (0.092864125 - c) / 0.24136077) - 1.0) / 87.099375
    }

    public static func encodeCLog3(_ l: Double) -> Double {
        if l < -0.014 { return -0.36726845 * log10(1.0 - 14.98325 * l) + 0.12783901 }
        if l <= 0.014 { return 1.9754798 * l + 0.12512219 }
        return 0.36726845 * log10(14.98325 * l + 1.0) + 0.12240537
    }

    public static func decodeCLog3(_ c: Double) -> Double {
        if c < 0.097465473 { return -(pow(10.0, (0.12783901 - c) / 0.36726845) - 1.0) / 14.98325 }
        if c <= 0.15277891 { return (c - 0.12512219) / 1.9754798 }
        return (pow(10.0, (c - 0.12240537) / 0.36726845) - 1.0) / 14.98325
    }

    // MARK: - Blackmagic Film Gen 5
    public static func encodeBlackmagicFilm(_ l: Double) -> Double {
        let A = 0.08692876065491224, B = 0.005494072432257808, C = 0.5300133392291939, D = 8.283605932402494, E = 0.09246575342465753
        return l < 0.005 ? D * l + E : A * log(max(l + B, 1e-6)) + C
    }

    public static func decodeBlackmagicFilm(_ v: Double) -> Double {
        let A = 0.08692876065491224, B = 0.005494072432257808, C = 0.5300133392291939, D = 8.283605932402494, E = 0.09246575342465753
        return v < (D * 0.005 + E) ? (v - E) / D : exp((v - C) / A) - B
    }

    // MARK: - DJI D-Log & D-Log M
    public static func encodeDJIDLog(_ l: Double) -> Double {
        l <= 0.0078 ? 6.025 * l + 0.0929 : (log10(max(l * 0.9892 + 0.0108, 1e-6)) + 2.27702) / 3.89616
    }

    public static func decodeDJIDLog(_ v: Double) -> Double {
        v <= 0.14 ? (v - 0.0929) / 6.025 : (pow(10.0, v * 3.89616 - 2.27702) - 0.0108) / 0.9892
    }

    public static func encodeDJIDLogM(_ l: Double) -> Double {
        l <= 0.00865 ? 5.2 * l + 0.075 : 0.255 * log10(max(l + 0.01, 1e-6)) + 0.58
    }

    public static func decodeDJIDLogM(_ v: Double) -> Double {
        v <= 0.12 ? (v - 0.075) / 5.2 : pow(10.0, (v - 0.58) / 0.255) - 0.01
    }

    // MARK: - ARRI LogC3 & LogC4
    public static func encodeARRILogC3(_ l: Double) -> Double {
        let a = 5.555556, b = 0.052272, c = 0.247190, d = 0.385537, e = 5.367655, f = 0.092809
        return l > 0.010591 ? c * log10(a * l + b) + d : e * l + f
    }

    public static func decodeARRILogC3(_ x: Double) -> Double {
        let a = 5.555556, b = 0.052272, c = 0.247190, d = 0.385537, e = 5.367655, f = 0.092809
        return x > (e * 0.010591 + f) ? (pow(10.0, (x - d) / c) - b) / a : (x - f) / e
    }

    public static func encodeARRILogC4(_ l: Double) -> Double {
        let a = (pow(2.0, 18.0) - 16.0) / 117.45
        let b = (1023.0 - 95.0) / 1023.0
        let c = 95.0 / 1023.0
        let s = (7.0 * log(2.0) * pow(2.0, 7.0 - 14.0 * c / b)) / (a * b)
        let t = (pow(2.0, 14.0 * (-c / b) + 6.0) - 64.0) / a
        return l >= t ? (log2(a * l + 64.0) - 6.0) / 14.0 * b + c : (l - t) / s
    }

    public static func decodeARRILogC4(_ x: Double) -> Double {
        let a = (pow(2.0, 18.0) - 16.0) / 117.45
        let b = (1023.0 - 95.0) / 1023.0
        let c = 95.0 / 1023.0
        let s = (7.0 * log(2.0) * pow(2.0, 7.0 - 14.0 * c / b)) / (a * b)
        let t = (pow(2.0, 14.0 * (-c / b) + 6.0) - 64.0) / a
        return x >= 0.0 ? (pow(2.0, 14.0 * ((x - c) / b) + 6.0) - 64.0) / a : x * s + t
    }

    // MARK: - ACEScct
    public static func encodeACEScct(_ l: Double) -> Double {
        l <= 0.0078125 ? 10.5402377416545 * l + 0.0729055341958355 : (log2(l) + 9.72) / 17.52
    }

    public static func decodeACEScct(_ v: Double) -> Double {
        v <= 0.155251141552511 ? (v - 0.0729055341958355) / 10.5402377416545 : pow(2.0, v * 17.52 - 9.72)
    }

    // MARK: - Unified Dispatch
    public static func toLinear(_ v: Double, profile: CPColorProfile) -> Double {
        switch profile {
        case .appleLog: return decodeAppleLog(v)
        case .appleLog2: return decodeAppleLog((v - 0.008) / 0.985)
        case .cpLog10: return decodeCPLog10(v)
        case .cpLog8: return decodeCPLog8(v)
        case .cpFlat: return decodeCPFlat(v)
        case .panasonicVLog, .panasonicVGamut: return decodeVLog(v)
        case .sonySLog: return decodeSLog(v)
        case .sonySLog2: return decodeSLog2(v)
        case .sonySLog3: return decodeSLog3(v)
        case .canonCLog: return decodeCLog(v)
        case .canonCLog2: return decodeCLog2(v)
        case .canonCLog3: return decodeCLog3(v)
        case .blackmagicFilm: return decodeBlackmagicFilm(v)
        case .djiDLog: return decodeDJIDLog(v)
        case .djiDLogM: return decodeDJIDLogM(v)
        case .arriLogC3: return decodeARRILogC3(v)
        case .arriLogC4: return decodeARRILogC4(v)
        case .rec709, .rec2020, .displayP3: return decodeRec709(v)
        case .hlg: return decodeHLG(v)
        case .pq: return decodePQ(v)
        case .aces: return decodeACEScct(v)
        case .linearACEScg: return v
        }
    }

    public static func fromLinear(_ l: Double, profile: CPColorProfile) -> Double {
        switch profile {
        case .appleLog: return encodeAppleLog(l)
        case .appleLog2: return encodeAppleLog(l) * 0.985 + 0.008
        case .cpLog10: return encodeCPLog10(l)
        case .cpLog8: return encodeCPLog8(l)
        case .cpFlat: return encodeCPFlat(l)
        case .panasonicVLog, .panasonicVGamut: return encodeVLog(l)
        case .sonySLog: return encodeSLog(l)
        case .sonySLog2: return encodeSLog2(l)
        case .sonySLog3: return encodeSLog3(l)
        case .canonCLog: return encodeCLog(l)
        case .canonCLog2: return encodeCLog2(l)
        case .canonCLog3: return encodeCLog3(l)
        case .blackmagicFilm: return encodeBlackmagicFilm(l)
        case .djiDLog: return encodeDJIDLog(l)
        case .djiDLogM: return encodeDJIDLogM(l)
        case .arriLogC3: return encodeARRILogC3(l)
        case .arriLogC4: return encodeARRILogC4(l)
        case .rec709, .rec2020, .displayP3: return encodeRec709(l)
        case .hlg: return encodeHLG(l)
        case .pq: return encodePQ(l)
        case .aces: return encodeACEScct(l)
        case .linearACEScg: return l
        }
    }
}
