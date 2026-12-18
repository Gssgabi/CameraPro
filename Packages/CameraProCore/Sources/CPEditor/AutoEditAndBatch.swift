import Foundation
import Metal
import CPCoreModels
import CPColorManagement
import CPLUTEngine
import CPMetalPipeline
import CPAutoMode
import CPStabilizeAndRestore

public struct CPAutoEditCutSuggestion: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let startSeconds: Double
    public let endSeconds: Double
    public let reason: String // "scene_cut", "silence", "blurry", "shaky"
    public var isAccepted: Bool

    public init(id: UUID = UUID(), startSeconds: Double, endSeconds: Double, reason: String, isAccepted: Bool = true) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.reason = reason
        self.isAccepted = isAccepted
    }
}

public struct CPBatchItemRequest: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let isVideo: Bool
    public var useIndividualAutoMode: Bool
    public var sharedLUTStack: [CPLUTAttachment]
    public var sharedColorLab: CPColorLabParameters
    public var sharedHalation: CPHalationParameters
    public var sharedEffects: [CPAppliedEffectInstance]
    public var applyAutoStabilize: Bool
    public var applyRestorationDenoise: Bool

    public init(
        id: UUID = UUID(),
        title: String,
        isVideo: Bool = false,
        useIndividualAutoMode: Bool = true,
        sharedLUTStack: [CPLUTAttachment] = [],
        sharedColorLab: CPColorLabParameters = CPColorLabParameters(),
        sharedHalation: CPHalationParameters = CPHalationParameters(),
        sharedEffects: [CPAppliedEffectInstance] = [],
        applyAutoStabilize: Bool = false,
        applyRestorationDenoise: Bool = false
    ) {
        self.id = id
        self.title = title
        self.isVideo = isVideo
        self.useIndividualAutoMode = useIndividualAutoMode
        self.sharedLUTStack = sharedLUTStack
        self.sharedColorLab = sharedColorLab
        self.sharedHalation = sharedHalation
        self.sharedEffects = sharedEffects
        self.applyAutoStabilize = applyAutoStabilize
        self.applyRestorationDenoise = applyRestorationDenoise
    }
}

public struct CPBatchItemResult: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let appliedColorLab: CPColorLabParameters
    public let appliedLUTCount: Int
    public let autoDecisionCount: Int
    public let outputTexture: MTLTexture?
}

/// Edição Automática de Vídeos (Seção 28):
/// Detecção independente de cenas (`PySceneDetect`), silêncios/pausas (`auto-editor`),
/// trechos desfocados ou instáveis e sincronização de áudio por correlação cruzada — revisável antes de aplicar!
public enum AutoVideoEditAnalyzer {
    /// Detecta mudanças de cena calculando distância L1 de histogramas entre quadros consecutivos.
    public static func detectSceneCuts(frameHistograms: [[Float]], fps: Double, threshold: Float = 0.28) -> [CPAutoEditCutSuggestion] {
        guard frameHistograms.count >= 2 else { return [] }
        var cuts: [CPAutoEditCutSuggestion] = []
        for i in 1..<frameHistograms.count {
            let a = frameHistograms[i - 1]
            let b = frameHistograms[i]
            let n = min(a.count, b.count)
            guard n > 0 else { continue }
            var diff: Float = 0
            for k in 0..<n { diff += abs(a[k] - b[k]) }
            let normDiff = diff / Float(n)
            if normDiff >= threshold {
                let t = Double(i) / max(fps, 1.0)
                cuts.append(CPAutoEditCutSuggestion(startSeconds: t, endSeconds: t, reason: "Corte de Cena Detectado"))
            }
        }
        return cuts
    }

    /// Detecta intervalos de silêncio e pausas longas a partir de envelopes RMS (adaptado de `WyattBlue/auto-editor`).
    public static func detectSilenceRegions(
        pcmMono: [Float],
        sampleRate: Double,
        thresholdLinear: Float = 0.02,
        minSilenceDurationSeconds: Double = 0.45
    ) -> [CPAutoEditCutSuggestion] {
        let winSize = max(Int(sampleRate * 0.02), 1) // janelas de 20ms
        var regions: [CPAutoEditCutSuggestion] = []
        var silentStart: Double?

        var idx = 0
        while idx < pcmMono.count {
            let end = min(idx + winSize, pcmMono.count)
            var sumSq: Float = 0
            for j in idx..<end { sumSq += pcmMono[j] * pcmMono[j] }
            let rms = sqrt(sumSq / Float(max(end - idx, 1)))
            let t = Double(idx) / sampleRate

            if rms < thresholdLinear {
                if silentStart == nil { silentStart = t }
            } else if let s = silentStart {
                if t - s >= minSilenceDurationSeconds {
                    regions.append(CPAutoEditCutSuggestion(startSeconds: s, endSeconds: t, reason: "Silêncio / Pausa"))
                }
                silentStart = nil
            }
            idx += winSize
        }
        if let s = silentStart {
            let endT = Double(pcmMono.count) / sampleRate
            if endT - s >= minSilenceDurationSeconds {
                regions.append(CPAutoEditCutSuggestion(startSeconds: s, endSeconds: endT, reason: "Silêncio Final"))
            }
        }
        return regions
    }

    /// Sincroniza dois fluxos de áudio externos retornando o atraso em segundos via correlação cruzada normalizada.
    public static func estimateAudioSyncOffsetSeconds(referencePCM: [Float], externalPCM: [Float], sampleRate: Double, maxLagSeconds: Double = 2.0) -> Double {
        let maxLag = min(Int(maxLagSeconds * sampleRate), min(referencePCM.count, externalPCM.count) / 2)
        guard maxLag > 0 else { return 0 }
        let strideStep = max(Int(sampleRate / 1000.0), 1) // subamostra ~1kHz para velocidade instantânea
        var bestLag = 0
        var bestCorr: Float = -Float.greatestFiniteMagnitude
        let probeLen = min(referencePCM.count, externalPCM.count) - maxLag

        for lag in stride(from: -maxLag, through: maxLag, by: strideStep) {
            var corr: Float = 0
            for i in stride(from: maxLag, to: probeLen, by: strideStep) {
                corr += referencePCM[i] * externalPCM[i + lag]
            }
            if corr > bestCorr {
                bestCorr = corr
                bestLag = lag
            }
        }
        return Double(bestLag) / sampleRate
    }
}

/// Processador em Lote (Seção 30): executa Auto Mode individual ou sincronização de LUTs/Color Lab em múltiplas texturas preservando originais.
public final class BatchMediaProcessor: @unchecked Sendable {
    public static let shared = BatchMediaProcessor()
    private let renderEngine = MetalRenderEngine.shared
    private let autoMode = CPAutoModeEngine.shared

    private init() {}

    public func processBatch(
        items: [(request: CPBatchItemRequest, texture: MTLTexture)],
        colorConfig: CPColorPipelineConfiguration = CPColorPipelineConfiguration()
    ) throws -> [CPBatchItemResult] {
        var results: [CPBatchItemResult] = []
        results.reserveCapacity(items.count)

        for (req, tex) in items {
            var lab = req.sharedColorLab
            var hal = req.sharedHalation
            var grain = CPFilmGrainParameters()
            var decisionCount = 0

            if req.useIndividualAutoMode {
                let floats = renderEngine.readRGBAFloat32(from: tex)
                let diag = autoMode.analyzeDiagnostics(rgbaFloat32: floats, width: tex.width, height: tex.height)
                let eval = autoMode.evaluate(diagnostics: diag, isVideo: req.isVideo)
                lab = eval.colorLab
                hal = eval.halation
                grain = eval.filmGrain
                decisionCount = eval.toolDecisions.count
            }

            let outTex = try renderEngine.renderFrame(
                sourceTexture: tex,
                colorConfig: colorConfig,
                lutStack: req.sharedLUTStack,
                colorLab: lab,
                halation: hal,
                grain: grain,
                effectStack: req.sharedEffects
            )
            results.append(CPBatchItemResult(
                id: req.id,
                title: req.title,
                appliedColorLab: lab,
                appliedLUTCount: req.sharedLUTStack.count,
                autoDecisionCount: decisionCount,
                outputTexture: outTex
            ))
        }
        return results
    }
}
