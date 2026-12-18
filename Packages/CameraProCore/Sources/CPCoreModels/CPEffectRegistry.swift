import Foundation

public enum CPEffectCategory: String, Codable, CaseIterable, Sendable {
    case colorLab = "Color Lab"
    case lut = "LUTs & Presets"
    case cinematographic = "Cinematográfico"
    case opticalOffcut = "Óptico & Offcut"
    case paperShaders = "Paper Shaders"
    case shadersKit = "ShadersKit"
    case harbeth = "Filtros Harbeth Metal"
    case bbMetal = "Filtros BBMetalImage"
    case postprocessing = "Postprocessing & Three.js"
    case mask = "Máscaras Inteligentes"
    case stabilization = "Estabilização"
    case restoration = "Restauração"
    case audioDSP = "Áudio 32-bit Float"
}

public enum CPGPUCostTier: String, Codable, Sendable {
    case low = "Leve (60+ fps ao vivo)"
    case medium = "Médio (30–60 fps)"
    case high = "Pesado (Adaptativo / Pós)"
    case offlineRender = "Pós-processamento / Renderização"
}

public struct CPParameterSpec: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let min: Double
    public let max: Double
    public let defaultValue: Double

    enum CodingKeys: String, CodingKey {
        case id, name, min, max
        case defaultValue = "default"
    }

    public init(id: String, name: String, min: Double, max: Double, defaultValue: Double) {
        self.id = id
        self.name = name
        self.min = min
        self.max = max
        self.defaultValue = defaultValue
    }
}

public struct CPAutoModeRuleMetadata: Codable, Hashable, Sendable {
    public let canAutoEnable: Bool
    public let requiresContentConfirmation: Bool
    public let preservesNaturalness: Bool
    public let diagnosticMetricKey: String
    public let defaultAutoCap: Double

    public init(
        canAutoEnable: Bool,
        requiresContentConfirmation: Bool = false,
        preservesNaturalness: Bool = true,
        diagnosticMetricKey: String = "none",
        defaultAutoCap: Double = 0.5
    ) {
        self.canAutoEnable = canAutoEnable
        self.requiresContentConfirmation = requiresContentConfirmation
        self.preservesNaturalness = preservesNaturalness
        self.diagnosticMetricKey = diagnosticMetricKey
        self.defaultAutoCap = defaultAutoCap
    }
}

public struct CPEffectDescriptor: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let category: CPEffectCategory
    public let kernelVariant: Int
    public let originRepo: String
    public let license: String
    public let supportsPhoto: Bool
    public let supportsVideo: Bool
    public let supportsRealtime: Bool
    public let gpuCostTier: CPGPUCostTier
    public let parameters: [CPParameterSpec]
    public let autoRule: CPAutoModeRuleMetadata

    public init(
        id: String,
        name: String,
        category: CPEffectCategory,
        kernelVariant: Int,
        originRepo: String,
        license: String,
        supportsPhoto: Bool = true,
        supportsVideo: Bool = true,
        supportsRealtime: Bool = true,
        gpuCostTier: CPGPUCostTier = .low,
        parameters: [CPParameterSpec] = [],
        autoRule: CPAutoModeRuleMetadata = CPAutoModeRuleMetadata(canAutoEnable: false)
    ) {
        self.id = id
        self.name = name
        self.category = category
        self.kernelVariant = kernelVariant
        self.originRepo = originRepo
        self.license = license
        self.supportsPhoto = supportsPhoto
        self.supportsVideo = supportsVideo
        self.supportsRealtime = supportsRealtime
        self.gpuCostTier = gpuCostTier
        self.parameters = parameters
        self.autoRule = autoRule
    }
}

public struct CPAppliedEffectInstance: Codable, Identifiable, Hashable, Sendable {
    public let instanceID: UUID
    public let effectID: String
    public var displayName: String
    public var isEnabled: Bool
    public var parameterValues: [String: Double]
    public var maskID: UUID?

    public var id: UUID { instanceID }

    public init(
        instanceID: UUID = UUID(),
        effectID: String,
        displayName: String,
        isEnabled: Bool = true,
        parameterValues: [String: Double] = [:],
        maskID: UUID? = nil
    ) {
        self.instanceID = instanceID
        self.effectID = effectID
        self.displayName = displayName
        self.isEnabled = isEnabled
        self.parameterValues = parameterValues
        self.maskID = maskID
    }
}

public protocol CPAutoEvaluatable: Sendable {
    var effectID: String { get }
    var autoRule: CPAutoModeRuleMetadata { get }
}

private struct RawShaderCatalogDTO: Decodable {
    let effects: [RawShaderItemDTO]
}

private struct RawShaderItemDTO: Decodable {
    let id: String
    let name: String
    let category: String
    let kernelVariant: Int
    let originRepo: String
    let license: String
    let supportsPhoto: Bool
    let supportsVideo: Bool
    let supportsRealtime: Bool
    let parameters: [CPParameterSpec]
}

public final class CPEffectRegistry: @unchecked Sendable {
    public static let shared = CPEffectRegistry()

    private let lock = NSLock()
    private var descriptorsByID: [String: CPEffectDescriptor] = [:]
    private var orderedIDs: [String] = []

    private init() {
        registerBuiltInColorLabTools()
        registerBuiltInUtilityTools()
        loadCatalogedShadersFromBundleIfPresent()
    }

    public var allEffects: [CPEffectDescriptor] {
        lock.lock()
        defer { lock.unlock() }
        return orderedIDs.compactMap { descriptorsByID[$0] }
    }

    public func descriptor(for id: String) -> CPEffectDescriptor? {
        lock.lock()
        defer { lock.unlock() }
        return descriptorsByID[id]
    }

    public func effects(in category: CPEffectCategory) -> [CPEffectDescriptor] {
        allEffects.filter { $0.category == category }
    }

    public func search(query: String) -> [CPEffectDescriptor] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allEffects }
        return allEffects.filter {
            $0.name.lowercased().contains(q)
                || $0.id.lowercased().contains(q)
                || $0.category.rawValue.lowercased().contains(q)
                || $0.originRepo.lowercased().contains(q)
        }
    }

    public func register(_ descriptor: CPEffectDescriptor) {
        lock.lock()
        defer { lock.unlock() }
        if descriptorsByID[descriptor.id] == nil {
            orderedIDs.append(descriptor.id)
        }
        descriptorsByID[descriptor.id] = descriptor
    }

    public func loadShaderCatalogJSON(from url: URL) throws {
        let data = try Data(contentsOf: url)
        let decoded = try JSONDecoder().decode(RawShaderCatalogDTO.self, from: data)
        for item in decoded.effects {
            let cat = mapCategory(item.category)
            let canAuto = (item.id == "cine_film_grain" || item.id == "cine_vignette" || item.id == "cine_tonal_compression")
            let rule = CPAutoModeRuleMetadata(
                canAutoEnable: canAuto,
                requiresContentConfirmation: false,
                preservesNaturalness: true,
                diagnosticMetricKey: canAuto ? "bandingOrHighlightRolloff" : "creativeOnly",
                defaultAutoCap: canAuto ? 0.22 : 0.0
            )
            let cost: CPGPUCostTier = (item.id == "cine_halation" || item.id == "cine_deep_glow" || item.id == "cine_lens_blur") ? .medium : .low
            register(CPEffectDescriptor(
                id: item.id,
                name: item.name,
                category: cat,
                kernelVariant: item.kernelVariant,
                originRepo: item.originRepo,
                license: item.license,
                supportsPhoto: item.supportsPhoto,
                supportsVideo: item.supportsVideo,
                supportsRealtime: item.supportsRealtime,
                gpuCostTier: cost,
                parameters: item.parameters,
                autoRule: rule
            ))
        }
    }

    private func loadCatalogedShadersFromBundleIfPresent() {
        let candidates = [
            Bundle.main.url(forResource: "ShaderEffectCatalog", withExtension: "json"),
            Bundle.main.url(forResource: "ShaderEffectCatalog", withExtension: "json", subdirectory: "Catalogs"),
            Bundle.main.url(forResource: "ShaderEffectCatalog", withExtension: "json", subdirectory: "Resources/Catalogs"),
        ].compactMap { $0 }
        for url in candidates {
            if (try? loadShaderCatalogJSON(from: url)) != nil {
                return
            }
        }
    }

    private func mapCategory(_ raw: String) -> CPEffectCategory {
        CPEffectCategory.allCases.first { $0.rawValue.caseInsensitiveCompare(raw) == .orderedSame } ?? .opticalOffcut
    }

    private func registerBuiltInColorLabTools() {
        let tools: [(String, String, Double, Double, Double, String)] = [
            ("color_exposure", "Exposição (EV)", -4.0, 4.0, 0.0, "exposureEV"),
            ("color_contrast", "Contraste", -1.0, 1.0, 0.0, "contrastRange"),
            ("color_saturation", "Saturação", -1.0, 1.0, 0.0, "chromaPercentile"),
            ("color_vibrance", "Vibrance (Proteção de Pele)", -1.0, 1.0, 0.0, "saturationBalance"),
            ("color_temperature", "Temperatura (Kelvin Shift)", -1.0, 1.0, 0.0, "illuminantKelvin"),
            ("color_tint", "Tint (Verde / Magenta)", -1.0, 1.0, 0.0, "illuminantDuv"),
            ("color_shadows", "Sombras", -1.0, 1.0, 0.0, "shadowDensity"),
            ("color_highlights", "Realces (Highlights)", -1.0, 1.0, 0.0, "highlightClipRatio"),
            ("color_whites", "Brancos", -1.0, 1.0, 0.0, "whitePointHeadroom"),
            ("color_blacks", "Pretos", -1.0, 1.0, 0.0, "blackPointFloor"),
            ("color_curves_rgb", "Curvas RGB & Luminância", 0.0, 1.0, 0.5, "tonalCurve"),
            ("color_hsl_8band", "HSL 8 Bandas (Matiz/Sat/Lum)", -1.0, 1.0, 0.0, "hueSpread"),
            ("color_wheels_lgg", "Color Wheels (Lift/Gamma/Gain/Offset)", -1.0, 1.0, 0.0, "castBalance"),
            ("color_split_toning", "Split Toning", 0.0, 1.0, 0.0, "creativeOnly"),
            ("color_balance_3way", "Color Balance 3-Vias", -1.0, 1.0, 0.0, "castBalance"),
            ("color_skin_tone", "Ajuste Seletivo de Tons de Pele", -1.0, 1.0, 0.0, "skinProtection"),
            ("color_selective", "Correção Seletiva de Cores", -1.0, 1.0, 0.0, "creativeOnly"),
            ("color_channel_mixer", "Mistura de Canais (Channel Mixer)", -1.0, 2.0, 1.0, "creativeOnly"),
            ("color_sharpness", "Nitidez (Unsharp Mask)", 0.0, 2.0, 0.0, "sharpnessScore"),
            ("color_clarity", "Claridade (Contraste Local)", -1.0, 1.0, 0.0, "localContrast"),
            ("color_texture", "Textura (Frequência Média)", -1.0, 1.0, 0.0, "microDetail"),
            ("color_dehaze", "Dehaze (Remoção de Neblina)", -1.0, 1.0, 0.0, "atmosphericHaze"),
            ("color_aces_transform", "Gerenciamento ACEScct / RRT+ODT", 0.0, 1.0, 1.0, "acesWorking"),
        ]
        for (id, name, mn, mx, def, metric) in tools {
            let canAuto = metric != "creativeOnly" && metric != "acesWorking"
            register(CPEffectDescriptor(
                id: id,
                name: name,
                category: .colorLab,
                kernelVariant: 1,
                originRepo: "TareqAmeer/Chroma-App + darktable + OpenColorIO",
                license: "GPL-3.0 / BSD-3-Clause",
                parameters: [CPParameterSpec(id: "value", name: name, min: mn, max: mx, defaultValue: def)],
                autoRule: CPAutoModeRuleMetadata(canAutoEnable: canAuto, preservesNaturalness: true, diagnosticMetricKey: metric, defaultAutoCap: 0.65)
            ))
        }
    }

    private func registerBuiltInUtilityTools() {
        let utilities: [(String, String, CPEffectCategory, String, String, Bool, CPGPUCostTier, String)] = [
            ("stab_auto_gyro_flow", "Auto Stabilize (Giroscópio + Fluxo Óptico + Horizon Lock)", .stabilization, "gyroflow/gyroflow + Apple CoreMotion", "GPL-3.0", true, .medium, "shakeVariance"),
            ("stab_rolling_shutter", "Correção de Rolling Shutter", .stabilization, "gyroflow/gyroflow", "GPL-3.0", true, .medium, "rollingShutterSkew"),
            ("rest_auto_deflicker", "Auto Deflicker (Oscilação de Iluminação)", .restoration, "ChenyangLEI/All-In-One-Deflicker", "Apache-2.0", true, .medium, "flickerVariance"),
            ("rest_auto_deblur", "Auto Deblur & Recuperação de Nitidez", .restoration, "swz30/Restormer + Metal", "MIT", false, .high, "blurIndex"),
            ("rest_spatial_denoise", "Redução de Ruído Espacial (Bilateral/Wavelet)", .restoration, "darktable + Metal", "GPL-3.0", true, .low, "noiseSigma"),
            ("rest_temporal_denoise", "Redução de Ruído Temporal Compensada", .restoration, "Metal Motion-Compensated", "GPL-3.0-or-later", true, .medium, "noiseSigma"),
            ("rest_fsr_super_res", "Super-Resolução AMD FSR 1.0 Metal", .restoration, "cinemore/fsr-metal", "MIT", false, .medium, "lowResUpscale"),
            ("rest_rife_interpolation", "Interpolação de Quadros RIFE Metal", .restoration, "cinemore/rife-metal + ECCV2022-RIFE", "Apache-2.0 / MIT", false, .offlineRender, "frameInterpolation"),
            ("rest_low_light_llve", "Aprimoramento Noturno Temporal (Low-Light)", .restoration, "FastLLVE + StableLLVE", "Apache-2.0 / MIT", true, .low, "lowLightScore"),
            ("rest_lens_correction", "Correção Óptica de Lentes & Aberração (Lensfun)", .restoration, "lensfun/lensfun", "LGPL-3.0", true, .low, "lensDistortion"),
            ("rest_object_removal", "Remoção Inteligente de Objetos (Inpainting)", .restoration, "advimman/lama + Apple Vision", "Apache-2.0", false, .offlineRender, "userManualOnly"),
            ("audio_rnnoise_voice", "Redução Neural de Ruído de Voz (RNNoise)", .audioDSP, "xiph/rnnoise", "BSD-3-Clause", true, .low, "voiceNoiseFloor"),
            ("audio_eq_comp_limiter", "Equalizador Paramétrico + Compressor + Limiter 32-bit Float", .audioDSP, "AudioKit + SignalKit", "MIT", true, .low, "audioDynamics"),
        ]
        for (id, name, cat, origin, lic, rt, cost, metric) in utilities {
            register(CPEffectDescriptor(
                id: id,
                name: name,
                category: cat,
                kernelVariant: 900,
                originRepo: origin,
                license: lic,
                supportsPhoto: cat != .stabilization && cat != .audioDSP,
                supportsVideo: true,
                supportsRealtime: rt,
                gpuCostTier: cost,
                parameters: [CPParameterSpec(id: "strength", name: "Intensidade", min: 0.0, max: 1.0, defaultValue: 0.5)],
                autoRule: CPAutoModeRuleMetadata(
                    canAutoEnable: metric != "userManualOnly",
                    requiresContentConfirmation: metric == "userManualOnly",
                    preservesNaturalness: true,
                    diagnosticMetricKey: metric,
                    defaultAutoCap: 0.75
                )
            ))
        }
    }
}
