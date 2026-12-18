import CoreGraphics
import Foundation
import Metal
import simd
import CPCoreModels
import CPColorManagement
import CPMetalPipeline
import CPMaskEngine

public struct CPSceneDiagnostics: Codable, Equatable, Sendable {
    public let meanLuminance: Double
    public let medianLuminance: Double
    public let dynamicRangeStops: Double
    public let highlightClipRatio: Double
    public let shadowClipRatio: Double
    public let averageSaturation: Double
    public let highSaturationRatio: Double
    public let estimatedKelvin: Double
    public let estimatedTintDuv: Double
    public let estimatedNoiseSigma: Double
    public let sharpnessTenengrad: Double
    public let hazeScore: Double
    public let skyClippedFraction: Double
    public let hasFacesOrSkin: Bool
    public let flickerVariance: Double
    public let motionShakeVariance: Double

    public init(
        meanLuminance: Double,
        medianLuminance: Double,
        dynamicRangeStops: Double,
        highlightClipRatio: Double,
        shadowClipRatio: Double,
        averageSaturation: Double,
        highSaturationRatio: Double,
        estimatedKelvin: Double,
        estimatedTintDuv: Double,
        estimatedNoiseSigma: Double,
        sharpnessTenengrad: Double,
        hazeScore: Double,
        skyClippedFraction: Double,
        hasFacesOrSkin: Bool,
        flickerVariance: Double = 0.0,
        motionShakeVariance: Double = 0.0
    ) {
        self.meanLuminance = meanLuminance
        self.medianLuminance = medianLuminance
        self.dynamicRangeStops = dynamicRangeStops
        self.highlightClipRatio = highlightClipRatio
        self.shadowClipRatio = shadowClipRatio
        self.averageSaturation = averageSaturation
        self.highSaturationRatio = highSaturationRatio
        self.estimatedKelvin = estimatedKelvin
        self.estimatedTintDuv = estimatedTintDuv
        self.estimatedNoiseSigma = estimatedNoiseSigma
        self.sharpnessTenengrad = sharpnessTenengrad
        self.hazeScore = hazeScore
        self.skyClippedFraction = skyClippedFraction
        self.hasFacesOrSkin = hasFacesOrSkin
        self.flickerVariance = flickerVariance
        self.motionShakeVariance = motionShakeVariance
    }
}

public struct CPAutoModeEvaluationResult: Codable, Equatable, Sendable {
    public var diagnostics: CPSceneDiagnostics
    public var colorLab: CPColorLabParameters
    public var halation: CPHalationParameters
    public var filmGrain: CPFilmGrainParameters
    public var recommendedMasks: [CPMaskRecord]
    public var restorationStrengths: [String: Double]
    public var recommendedStabilizeStrength: Double
    public var toolDecisions: [String: String]

    public init(
        diagnostics: CPSceneDiagnostics,
        colorLab: CPColorLabParameters,
        halation: CPHalationParameters,
        filmGrain: CPFilmGrainParameters,
        recommendedMasks: [CPMaskRecord],
        restorationStrengths: [String: Double],
        recommendedStabilizeStrength: Double,
        toolDecisions: [String: String]
    ) {
        self.diagnostics = diagnostics
        self.colorLab = colorLab
        self.halation = halation
        self.filmGrain = filmGrain
        self.recommendedMasks = recommendedMasks
        self.restorationStrengths = restorationStrengths
        self.recommendedStabilizeStrength = recommendedStabilizeStrength
        self.toolDecisions = toolDecisions
    }
}

/// Motor Universal de Auto Mode (Seção 14):
/// Analisa o conteúdo da cena sem presets fixos, avalia individualmente todas as ferramentas
/// registradas no `CPEffectRegistry`, preserva naturalidade e evita alterações desnecessárias.
public final class CPAutoModeEngine: @unchecked Sendable {
    public static let shared = CPAutoModeEngine()

    private var previousVideoEval: CPAutoModeEvaluationResult?
    private let lock = NSLock()

    private init() {}

    public func resetTemporalState() {
        lock.lock()
        previousVideoEval = nil
        lock.unlock()
    }

    public func analyzeDiagnostics(
        rgbaFloat32: [Float],
        width: Int,
        height: Int,
        flickerVariance: Double = 0.0,
        motionShakeVariance: Double = 0.0
    ) -> CPSceneDiagnostics {
        let count = max(min(width * height, rgbaFloat32.count / 4), 1)
        var lumas = [Double]()
        lumas.reserveCapacity(count)

        var sumR = 0.0, sumG = 0.0, sumB = 0.0
        var sumSat = 0.0, hiClip = 0, shClip = 0, hiSat = 0, skinPx = 0
        var skyBrightUpper = 0, upperTotal = 0
        var noiseAccum = 0.0, edgeAccum = 0.0, darkChannelMinSum = 0.0

        for y in 0..<height {
            let isUpper = y < (height * 2 / 5)
            for x in 0..<width {
                let idx = (y * width + x) * 4
                let r = Double(min(max(rgbaFloat32[idx + 0], 0), 4))
                let g = Double(min(max(rgbaFloat32[idx + 1], 0), 4))
                let b = Double(min(max(rgbaFloat32[idx + 2], 0), 4))
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                lumas.append(lum)

                sumR += r; sumG += g; sumB += b
                if r > 0.985 || g > 0.985 || b > 0.985 { hiClip += 1 }
                if lum < 0.025 { shClip += 1 }

                let mx = max(r, max(g, b)), mn = min(r, min(g, b))
                let sat = mx > 1e-4 ? (mx - mn) / mx : 0.0
                sumSat += sat
                if sat > 0.72 { hiSat += 1 }
                darkChannelMinSum += mn

                if isUpper {
                    upperTotal += 1
                    if lum > 0.86 || (b > r * 1.15 && lum > 0.55) {
                        skyBrightUpper += 1
                    }
                }

                // Detecção leve de tons de pele
                let cb = 0.5 - 0.168736 * r - 0.331264 * g + 0.5 * b
                let cr = 0.5 + 0.5 * r - 0.418688 * g - 0.081312 * b
                if cb >= 0.31 && cb <= 0.50 && cr >= 0.53 && cr <= 0.68 && r > g {
                    skinPx += 1
                }

                if x > 0 && y > 0 && x < width - 1 && y < height - 1 {
                    let iR = (y * width + x + 1) * 4
                    let iL = (y * width + x - 1) * 4
                    let iU = ((y - 1) * width + x) * 4
                    let iD = ((y + 1) * width + x) * 4
                    let lR = 0.2126 * Double(rgbaFloat32[iR]) + 0.7152 * Double(rgbaFloat32[iR + 1]) + 0.0722 * Double(rgbaFloat32[iR + 2])
                    let lL = 0.2126 * Double(rgbaFloat32[iL]) + 0.7152 * Double(rgbaFloat32[iL + 1]) + 0.0722 * Double(rgbaFloat32[iL + 2])
                    let lU = 0.2126 * Double(rgbaFloat32[iU]) + 0.7152 * Double(rgbaFloat32[iU + 1]) + 0.0722 * Double(rgbaFloat32[iU + 2])
                    let lD = 0.2126 * Double(rgbaFloat32[iD]) + 0.7152 * Double(rgbaFloat32[iD + 1]) + 0.0722 * Double(rgbaFloat32[iD + 2])
                    let grad = hypot(lR - lL, lD - lU)
                    let lap = abs(4.0 * lum - lR - lL - lU - lD)
                    edgeAccum += grad
                    if grad < 0.08 {
                        noiseAccum += lap
                    }
                }
            }
        }

        let sortedL = lumas.sorted()
        let p05 = max(sortedL[Int(Double(count - 1) * 0.05)], 0.001)
        let p50 = sortedL[count / 2]
        let p95 = max(sortedL[Int(Double(count - 1) * 0.95)], p05 + 0.001)
        let drStops = log2(p95 / p05)

        let avgR = sumR / Double(count), avgG = sumG / Double(count), avgB = sumB / Double(count)
        // Estimativa do iluminante pelo balanço R/B -> Kelvin e G/RB -> Tint
        let rbRatio = log2(max(avgR, 1e-4) / max(avgB, 1e-4))
        let estKelvin = min(max(5600.0 + rbRatio * 1800.0, 2600.0), 9200.0)
        let gExcess = avgG - 0.5 * (avgR + avgB)
        let estTint = min(max(-gExcess * 180.0, -100.0), 100.0)

        return CPSceneDiagnostics(
            meanLuminance: lumas.reduce(0, +) / Double(count),
            medianLuminance: p50,
            dynamicRangeStops: drStops,
            highlightClipRatio: Double(hiClip) / Double(count),
            shadowClipRatio: Double(shClip) / Double(count),
            averageSaturation: sumSat / Double(count),
            highSaturationRatio: Double(hiSat) / Double(count),
            estimatedKelvin: estKelvin,
            estimatedTintDuv: estTint,
            estimatedNoiseSigma: noiseAccum / Double(count),
            sharpnessTenengrad: edgeAccum / Double(count),
            hazeScore: (darkChannelMinSum / Double(count)) * (1.0 - min(sumSat / Double(count) * 1.5, 1.0)),
            skyClippedFraction: Double(skyBrightUpper) / Double(max(upperTotal, 1)),
            hasFacesOrSkin: Double(skinPx) / Double(count) > 0.025,
            flickerVariance: flickerVariance,
            motionShakeVariance: motionShakeVariance
        )
    }

    public func evaluate(
        diagnostics d: CPSceneDiagnostics,
        isVideo: Bool = false,
        registry: CPEffectRegistry = .shared
    ) -> CPAutoModeEvaluationResult {
        var lab = CPColorLabParameters()
        var halation = CPHalationParameters() // Sempre inicia DESATIVADO
        var grain = CPFilmGrainParameters()     // Sempre inicia DESATIVADO
        var masks: [CPMaskRecord] = []
        var restoration: [String: Double] = [:]
        var decisions: [String: String] = [:]

        // 1. Exposição (somente se realmente subexposta ou superexposta!)
        if d.medianLuminance < 0.28 {
            let boost = min((0.36 - d.medianLuminance) * 2.2, 1.15)
            lab.exposureEV = Float(boost)
            decisions["color_exposure"] = String(format: "Ativado (+%.2f EV) por subexposição da cena.", boost)
        } else if d.highlightClipRatio > 0.08 && d.medianLuminance > 0.62 {
            let pull = -min((d.medianLuminance - 0.50) * 1.4, 0.85)
            lab.exposureEV = Float(pull)
            decisions["color_exposure"] = String(format: "Reduzido (%.2f EV) para conter realces estourados.", pull)
        } else {
            decisions["color_exposure"] = "Inalterado (exposição já equilibrada)."
        }

        // 2. Balanço de Branco (Kelvin & Tint sem destruir iluminação quente/fria natural)
        let kelvinDiff = 5600.0 - d.estimatedKelvin
        if abs(kelvinDiff) > 380.0 && !d.hasFacesOrSkin {
            let corrected = 5600.0 + kelvinDiff * 0.45
            lab.temperatureKelvin = Float(corrected)
            decisions["color_temperature"] = String(format: "Ajuste sutil para %.0fK corrigindo dominante extrema.", corrected)
        } else if abs(kelvinDiff) > 500.0 && d.hasFacesOrSkin {
            let corrected = 5600.0 + kelvinDiff * 0.30
            lab.temperatureKelvin = Float(corrected)
            decisions["color_temperature"] = String(format: "Ajuste conservador para %.0fK preservando tom de pele.", corrected)
        } else {
            decisions["color_temperature"] = "Inalterado (temperatura natural preservada)."
        }

        if abs(d.estimatedTintDuv) > 10.0 {
            lab.tint = Float(d.estimatedTintDuv * 0.45)
            decisions["color_tint"] = String(format: "Correção leve de dominante verde/magenta (%.1f).", lab.tint)
        } else {
            decisions["color_tint"] = "Inalterado."
        }

        // 3. Sombras e Realces
        if d.shadowClipRatio > 0.14 {
            lab.shadows = Float(min(d.shadowClipRatio * 1.35, 0.45))
            decisions["color_shadows"] = String(format: "Recuperação moderada de sombras (+%.2f).", lab.shadows)
        } else {
            decisions["color_shadows"] = "Inalterado."
        }

        if d.highlightClipRatio > 0.04 {
            lab.highlights = -Float(min(0.20 + d.highlightClipRatio * 1.8, 0.65))
            decisions["color_highlights"] = String(format: "Proteção de altas luzes (%.2f).", lab.highlights)
        } else {
            decisions["color_highlights"] = "Inalterado."
        }

        // 4. Contraste & Saturação/Vibrance (com proteção rigorosa contra aparência artificial!)
        if d.dynamicRangeStops < 3.6 && d.hazeScore > 0.12 {
            lab.contrast = 0.16
            lab.dehaze = Float(min(d.hazeScore * 0.65, 0.30))
            decisions["color_contrast"] = "Contraste sutil (+0.16) por cena plana."
            decisions["color_dehaze"] = String(format: "Dehaze leve (+%.2f) por névoa atmosférica.", lab.dehaze)
        } else {
            decisions["color_contrast"] = "Inalterado."
            decisions["color_dehaze"] = "Desativado (cena sem neblina)."
        }

        if d.averageSaturation < 0.18 && d.highSaturationRatio < 0.04 {
            lab.vibrance = Float(min((0.24 - d.averageSaturation) * 1.1, 0.25))
            decisions["color_vibrance"] = String(format: "Vibrance leve (+%.2f) protegendo tons de pele.", lab.vibrance)
        } else {
            decisions["color_vibrance"] = "Inalterado (cores já vivas)."
        }

        // 5. Máscaras Seletivas Automáticas (Céu estourado / Sujeito em contraluz)
        if d.skyClippedFraction > 0.22 {
            var skyColor = CPColorLabParameters()
            skyColor.highlights = -0.35
            skyColor.dehaze = 0.18
            skyColor.exposureEV = -0.25
            masks.append(CPMaskRecord(
                name: "Auto Céu (Proteção de Realces)",
                kind: CPMaskKind.sky.rawValue,
                feather: 0.25,
                intensity: 0.85,
                localColorLab: skyColor
            ))
            decisions["mask_sky"] = "Máscara automática de Céu criada para recuperar detalhes no topo."
        }

        if d.hasFacesOrSkin && d.shadowClipRatio > 0.12 && d.skyClippedFraction > 0.15 {
            var subjectColor = CPColorLabParameters()
            subjectColor.exposureEV = 0.35
            subjectColor.shadows = 0.25
            subjectColor.skinToneWarmth = 0.08
            masks.append(CPMaskRecord(
                name: "Auto Sujeito (Preenchimento Natural)",
                kind: CPMaskKind.person.rawValue,
                feather: 0.20,
                intensity: 0.80,
                localColorLab: subjectColor
            ))
            decisions["mask_subject"] = "Máscara automática de Sujeito criada por contraluz detectada."
        }

        // 6. Efeitos Criativos (Halation, Bloom, Black Mist, Shaders Offcut):
        // Regra estrita da Seção 14: se a imagem não precisa, NÃO aplique halação nem distorções!
        halation.enabled = false
        halation.intensity = 0.0
        decisions["cine_halation"] = "Desativado (Auto Mode preserva fidelidade óptica natural)."
        decisions["cine_bloom"] = "Desativado."
        decisions["cine_black_mist"] = "Desativado."

        // Grão mínimo apenas se houver banda tonal extrema em cena escura, caso contrário desligado
        if d.medianLuminance < 0.16 && d.estimatedNoiseSigma < 0.015 {
            grain.enabled = true
            grain.intensity = 0.08
            grain.size = 0.75
            decisions["cine_film_grain"] = "Grão finíssimo (8%) aplicado apenas para suavizar banding em cena noturna."
        } else {
            grain.enabled = false
            decisions["cine_film_grain"] = "Desativado."
        }

        // 7. Restauração & Estabilização avaliadas individualmente
        if d.estimatedNoiseSigma > 0.032 {
            let dn = min((d.estimatedNoiseSigma - 0.025) * 8.0, 0.70)
            restoration["rest_spatial_denoise"] = dn
            if isVideo { restoration["rest_temporal_denoise"] = dn * 0.85 }
            decisions["rest_spatial_denoise"] = String(format: "Redução de ruído moderada (%.2f) detectada na cena.", dn)
        } else {
            decisions["rest_spatial_denoise"] = "Desativado (ruído baixo, preservando detalhes finos)."
        }

        if d.sharpnessTenengrad < 0.045 {
            lab.sharpness = 0.22
            restoration["rest_auto_deblur"] = 0.25
            decisions["color_sharpness"] = "Nitidez sutil (+0.22) por suavidade detectada."
        } else {
            decisions["color_sharpness"] = "Inalterado."
        }

        if isVideo && d.flickerVariance > 0.018 {
            restoration["rest_auto_deflicker"] = min(d.flickerVariance * 12.0, 0.90)
            decisions["rest_auto_deflicker"] = "Auto Deflicker ativado por oscilação de iluminação entre quadros."
        } else {
            decisions["rest_auto_deflicker"] = "Desativado."
        }

        let stabStrength = (isVideo && d.motionShakeVariance > 0.008) ? min(d.motionShakeVariance * 25.0, 0.85) : 0.0
        decisions["stab_auto_gyro_flow"] = stabStrength > 0 ? String(format: "Estabilização automática (%.2f).", stabStrength) : "Desativada."

        // Avalia e registra explicitamente demais ferramentas do catálogo (ex.: Object Removal jamais é automático!)
        for desc in registry.allEffects {
            if decisions[desc.id] == nil {
                if desc.autoRule.requiresContentConfirmation {
                    decisions[desc.id] = "Requer ação explícita do usuário (ferramenta de alteração de conteúdo)."
                } else if !desc.autoRule.canAutoEnable {
                    decisions[desc.id] = "Desativado (efeito criativo/estético preservado para escolha manual)."
                }
            }
        }

        var result = CPAutoModeEvaluationResult(
            diagnostics: d,
            colorLab: lab,
            halation: halation,
            filmGrain: grain,
            recommendedMasks: masks,
            restorationStrengths: restoration,
            recommendedStabilizeStrength: stabStrength,
            toolDecisions: decisions
        )

        // 8. Consistência temporal EMA para vídeo evitando saltos bruscos de exposição/WB
        if isVideo {
            lock.lock()
            if let prev = previousVideoEval {
                let alpha: Float = 0.22
                result.colorLab.exposureEV = prev.colorLab.exposureEV * (1 - alpha) + result.colorLab.exposureEV * alpha
                result.colorLab.temperatureKelvin = prev.colorLab.temperatureKelvin * (1 - alpha) + result.colorLab.temperatureKelvin * alpha
                result.colorLab.tint = prev.colorLab.tint * (1 - alpha) + result.colorLab.tint * alpha
                result.colorLab.shadows = prev.colorLab.shadows * (1 - alpha) + result.colorLab.shadows * alpha
                result.colorLab.highlights = prev.colorLab.highlights * (1 - alpha) + result.colorLab.highlights * alpha
                result.colorLab.vibrance = prev.colorLab.vibrance * (1 - alpha) + result.colorLab.vibrance * alpha
            }
            previousVideoEval = result
            lock.unlock()
        }

        return result
    }
}
