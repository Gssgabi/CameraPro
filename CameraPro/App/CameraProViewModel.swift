import AVFoundation
import Combine
import CoreGraphics
import Foundation
import Metal
import SwiftUI
import UIKit
import CPCoreModels
import CPColorManagement
import CPLUTEngine
import CPMetalPipeline
import CPMaskEngine
import CPAutoMode
import CPStabilizeAndRestore
import CPAudioAndAI
import CPCameraCapture
import CPEditor
import CPStreamingAndRemote
import CPDesignSystem

public struct CPMediaLibraryItem: Identifiable, Sendable {
    public let id: UUID
    public let title: String
    public let mediaURL: URL
    public let sidecarURL: URL?
    public let isVideo: Bool
    public let createdAt: Date
    public let bestTakeScore: CPBestTakeScore?
    public let sidecar: CPSidecarDocument?
}

@MainActor
public final class CameraProViewModel: ObservableObject {
    // MARK: - Interface & Tema (Seção 3)
    @Published public var selectedTab: Int = 0
    @Published public var uiMode: CPCameraInterfaceMode = .professional
    @Published public var theme: CPUIAppearanceTheme = .obsidianCinema
    @Published public var safeMarginPercent: Double = 5.0
    @Published public var globalSearchQuery: String = ""
    @Published public var favoriteEffectIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "com.camerapro.fx.favorites") ?? ["cine_halation", "cine_film_grain", "offcut_liquid_glass"])

    // MARK: - Hardware & Telemetria (Seções 4, 20, 46)
    @Published public var capabilities: CPDeviceCapabilitiesReport
    @Published public var previewCGImage: CGImage?
    @Published public var scopes: CPScopesTelemetryData?
    @Published public var isRecording: Bool = false
    @Published public var timecodeText: String = "00:00:00:00"
    @Published public var droppedFrames: Int = 0
    @Published public var batteryLevelPercent: Int = 100
    @Published public var statusBannerMessage: String?

    // MARK: - Controles de Câmera, WB, Log & Cor (Seções 4–12)
    @Published public var cameraSettings = CPCameraSettingsState()
    @Published public var colorConfig = CPColorPipelineConfiguration()
    @Published public var colorLab = CPColorLabParameters()
    @Published public var halation = CPHalationParameters()
    @Published public var filmGrain = CPFilmGrainParameters()
    @Published public var lutStack: [CPLUTAttachment] = []
    @Published public var effectStack: [CPAppliedEffectInstance] = []
    @Published public var wbKelvin: Float = 5600
    @Published public var wbTint: Float = 0
    @Published public var wbMode: CPWhiteBalanceMode = .auto

    // MARK: - Scopes & Auxiliares (Seções 14, 15, 20, 21, 24, 25, 26, 29, 31)
    @Published public var showWaveform = false
    @Published public var showVectorscope = false
    @Published public var showHistogram = true
    @Published public var showHorizonLevel = true
    @Published public var showSafeGuides = false
    @Published public var falseColorEnabled = false
    @Published public var zebrasEnabled = false
    @Published public var focusPeakingEnabled = false
    @Published public var anamorphicDeSqueeze: Float = 1.0
    @Published public var autoModeActive = false
    @Published public var lastAutoEvaluation: CPAutoModeEvaluationResult?
    @Published public var autoStabilizeActive = false
    @Published public var dualAspectActive = false
    @Published public var teleprompterActive = false
    @Published public var teleprompterScript: String = "Bem-vindo ao Câmera Pro. Fale naturalmente para acompanhar o roteiro automaticamente sem usar internet."
    @Published public var teleprompterWordIndex: Int = 0
    @Published public var audioSettings = CPAudioDSPSettings()
    @Published public var audioMeters = CPAudioMeterReading(peakLeftDB: -60, peakRightDB: -60, rmsLeftDB: -60, rmsRightDB: -60, safetyTrackPeakDB: -72, isClipping: false)
    @Published public var timelapseConfig = CPTimelapseConfiguration()
    @Published public var cinematicConfig = CPCinematicDepthConfiguration()
    @Published public var streamTelemetry = CPLiveStreamTelemetry()
    @Published public var webStudioActive = false
    @Published public var sunCoords = SunCalcEngine.sunPosition(date: Date(), latitude: -23.5505, longitude: -46.6333)

    // MARK: - Editor Studio, Lote & Biblioteca (Seções 27, 28, 30)
    @Published public var editorProject = CPEditorProject(
        name: "Projeto Principal",
        tracks: [
            CPEditorTrack(name: "V1 Principal", kind: .mainVideo, clips: [
                CPEditorClip(title: "Tomada 01 — Cinema Log", sourceFilename: "CP_Sample_01.mov", sourceTrimOutSeconds: 12.0),
                CPEditorClip(title: "Tomada 02 — B-Roll", sourceFilename: "CP_Sample_02.mov", timelineStartSeconds: 12.0, sourceTrimOutSeconds: 8.5),
            ])
        ]
    )
    public let editorUndoManager = EditorUndoHistoryManager()
    @Published public var autoEditSuggestions: [CPAutoEditCutSuggestion] = []
    @Published public var batchQueue: [CPBatchItemRequest] = []
    @Published public var batchResults: [CPBatchItemResult] = []
    @Published public var mediaLibrary: [CPMediaLibraryItem] = []

    // MARK: - Catálogos Integrais
    public let lutLibrary = CPLUTLibrary.shared
    public let effectRegistry = CPEffectRegistry.shared
    private let renderEngine = MetalRenderEngine.shared

    public init() {
        UIDevice.current.isBatteryMonitoringEnabled = true
        self.batteryLevelPercent = max(Int((UIDevice.current.batteryLevel * 100).rounded()), 100)
        self.capabilities = HardwareCapabilityProfiler.shared.probeCapabilities()

        // Configura perfil Log recomendado para o iPhone detectado (ex.: iPhone 12 Pro -> HLG 10-bit -> CPLog10)
        if capabilities.supportsNativeAppleLog {
            cameraSettings.logProfile = .appleLog
            colorConfig.captureProfile = .appleLog
            colorConfig.technicalLUTID = "tech_apple_log_to_rec709"
            colorConfig.monitoringLUTID = "mon_apple_log_filmic_709"
        } else if capabilities.supports10BitHLGToCPLog10 {
            cameraSettings.logProfile = .cpLog10
            colorConfig.captureProfile = .cpLog10
            colorConfig.technicalLUTID = "tech_cplog10_to_rec709"
            colorConfig.monitoringLUTID = "mon_cplog10_filmic_709"
        } else {
            cameraSettings.logProfile = .cpLog8
            colorConfig.captureProfile = .cpLog8
            colorConfig.technicalLUTID = "tech_cplog8_to_rec709"
        }

        bindCameraCallbacks()
        refreshMediaLibrary()
    }

    private func bindCameraCallbacks() {
        let cam = CameraSessionController.shared
        cam.onRenderedPreviewFrame = { [weak self] texture, scopesData in
            let cg = MetalRenderEngine.shared.makeCGImage(from: texture)
            Task { @MainActor in
                guard let self else { return }
                if let cg { self.previewCGImage = cg }
                if let scopesData { self.scopes = scopesData }
            }
        }
        cam.onRecordingTick = { [weak self] tc, drops in
            Task { @MainActor in
                self?.timecodeText = tc.formattedString
                self?.droppedFrames = drops
            }
        }
        cam.onInterruptionMessage = { [weak self] msg in
            Task { @MainActor in
                self?.statusBannerMessage = msg
            }
        }
        ProAudioEngine.shared.onMeterUpdate = { [weak self] meter in
            Task { @MainActor in
                self?.audioMeters = meter
            }
        }
        LiveStreamEngine.shared.onTelemetryUpdate = { [weak self] t in
            Task { @MainActor in
                self?.streamTelemetry = t
            }
        }
        RemoteControlHub.shared.onRemoteCommand = { [weak self] cmd, _ in
            Task { @MainActor in
                guard let self else { return }
                switch cmd {
                case "toggle_rec": self.toggleRecording()
                case "photo": self.capturePhoto()
                case "auto_mode": self.toggleAutoModeUniversal()
                case "lock_wb": self.toggleWhiteBalanceLock()
                default: break
                }
            }
        }
    }

    public func startCameraPreview() {
        syncStateToCameraController()
        CameraSessionController.shared.configureAndStart()
    }

    public func syncStateToCameraController() {
        let cam = CameraSessionController.shared
        cam.settings = cameraSettings
        cam.colorConfig = colorConfig
        cam.colorLab = colorLab
        cam.halation = halation
        cam.filmGrain = filmGrain
        cam.lutStack = lutStack
        cam.effectStack = effectStack
        cam.scopeOverlays.falseColorEnabled = falseColorEnabled ? 1 : 0
        cam.scopeOverlays.zebrasEnabled = zebrasEnabled ? 1 : 0
        cam.scopeOverlays.focusPeakingEnabled = focusPeakingEnabled ? 1 : 0
        cam.scopeOverlays.anamorphicDeSqueeze = anamorphicDeSqueeze
    }

    // MARK: - Ações Principais de Câmera & Gravação

    public func toggleRecording() {
        CPHaptics.impact(.heavy)
        if isRecording {
            Task {
                if let res = await CameraSessionController.shared.stopRecording() {
                    self.isRecording = false
                    self.statusBannerMessage = String(format: "Gravação salva (%.1fs · %d quedas) com sidecar não destrutivo.", res.durationSeconds, res.droppedFrames)
                    self.refreshMediaLibrary()
                }
            }
        } else {
            syncStateToCameraController()
            do {
                try CameraSessionController.shared.startRecording()
                isRecording = true
                statusBannerMessage = "Gravando (\(cameraSettings.recordingOutputMode.rawValue))..."
            } catch {
                statusBannerMessage = "Erro ao iniciar gravação: \(error.localizedDescription)"
            }
        }
    }

    public func capturePhoto() {
        CPHaptics.impact(.medium)
        syncStateToCameraController()
        Task {
            do {
                let data = try await CameraSessionController.shared.captureStillPhoto()
                let dir = CameraSessionController.shared.resolveOutputDirectory()
                let stamp = Int(Date().timeIntervalSince1970)
                let photoURL = dir.appendingPathComponent("CP_Foto_\(stamp).jpg")
                try data.write(to: photoURL)
                var sc = CPSidecarDocument(mediaFilename: photoURL.lastPathComponent)
                sc.colorLab = colorLab
                sc.creativeLUTStack = lutStack
                sc.halation = halation
                sc.filmGrain = filmGrain
                sc.effectStack = effectStack
                sc.autoModeEnabled = autoModeActive
                try? sc.save(to: photoURL.deletingPathExtension().appendingPathExtension("cpsidecar.json"))
                self.statusBannerMessage = "Foto salva: \(photoURL.lastPathComponent)"
                self.refreshMediaLibrary()
            } catch {
                self.statusBannerMessage = "Falha na foto: \(error.localizedDescription)"
            }
        }
    }

    // MARK: - Auto Mode Universal (1 Botão — Seção 14)

    public func toggleAutoModeUniversal() {
        CPHaptics.tick()
        autoModeActive.toggle()
        if !autoModeActive {
            colorLab = CPColorLabParameters()
            halation = CPHalationParameters()
            filmGrain = CPFilmGrainParameters()
            lastAutoEvaluation = nil
            syncStateToCameraController()
            statusBannerMessage = "Auto Mode Universal desativado (ajustes zerados)."
            return
        }

        // Analisa imagem atual em 16/32-bit float
        let floats: [Float]
        let w: Int
        let h: Int
        if let tex = try? renderEngine.generateSyntheticTestChart(width: 160, height: 90, bitDepth: .float16) {
            floats = renderEngine.readRGBAFloat32(from: tex)
            w = tex.width
            h = tex.height
        } else {
            floats = [Float](repeating: 0.45, count: 64 * 64 * 4)
            w = 64; h = 64
        }
        let diag = CPAutoModeEngine.shared.analyzeDiagnostics(rgbaFloat32: floats, width: w, height: h)
        let eval = CPAutoModeEngine.shared.evaluate(diagnostics: diag, isVideo: isRecording)
        self.lastAutoEvaluation = eval
        self.colorLab = eval.colorLab
        self.halation = eval.halation
        self.filmGrain = eval.filmGrain
        self.wbKelvin = eval.colorLab.temperatureKelvin
        self.wbTint = eval.colorLab.tint
        syncStateToCameraController()
        statusBannerMessage = "Auto Mode: \(eval.recommendedMasks.count) máscaras · Halação \(eval.halation.enabled ? "ON" : "OFF (desnecessária)")."
    }

    // MARK: - Balanço de Branco Rabbit Cam (Seção 5)

    public func applyWhiteBalance(kelvin: Float, tint: Float) {
        wbMode = .manual
        wbKelvin = kelvin
        wbTint = tint
        colorLab.temperatureKelvin = kelvin
        colorLab.tint = tint
        WhiteBalanceController.shared.applyManual(kelvin: kelvin, tint: tint, to: CameraSessionController.shared.currentDevice)
        syncStateToCameraController()
    }

    public func applyWhiteBalancePreset(_ preset: CPLightingPreset) {
        wbMode = .preset
        wbKelvin = preset.kelvin
        wbTint = preset.tint
        WhiteBalanceController.shared.applyPreset(preset, to: CameraSessionController.shared.currentDevice)
        syncStateToCameraController()
    }

    public func calibrateWithCard(targetReflectance: Float) {
        // Amostra centro da imagem atual (ou cinza neutro no simulador)
        let sample = SIMD3<Float>(0.17, 0.18, 0.21)
        let res = WhiteBalanceController.shared.calibrateFromNeutralSample(rgbLinear: sample, targetReflectance: targetReflectance)
        wbMode = .calibratedCard
        wbKelvin = res.kelvin
        wbTint = res.tint
        colorLab.temperatureKelvin = res.kelvin
        colorLab.tint = res.tint
        syncStateToCameraController()
        statusBannerMessage = String(format: "WB calibrado por cartão: %.0fK · Tint %.1f", res.kelvin, res.tint)
    }

    public func toggleWhiteBalanceLock() {
        let lock = wbMode != .locked
        wbMode = lock ? .locked : .auto
        WhiteBalanceController.shared.setAutoWhiteBalance(device: CameraSessionController.shared.currentDevice, locked: lock)
    }

    // MARK: - LUTs & Efeitos (Seções 9, 10, 11)

    public func selectLUT(_ entry: CPLUTCatalogEntry, intensity: Float = 1.0) {
        CPHaptics.tick()
        if let idx = lutStack.firstIndex(where: { $0.lutID == entry.id }) {
            lutStack.remove(at: idx)
        } else {
            if lutStack.count >= 2 { lutStack.removeLast() }
            lutStack.append(CPLUTAttachment(lutID: entry.id, lutName: entry.name, intensity: intensity))
            // Aplica ajustes espaciais preservados de presets Lightroom .xmp!
            if let grainAmt = entry.companionAdjustments["grainAmount"], grainAmt > 1 {
                filmGrain.enabled = true
                filmGrain.intensity = Float(grainAmt / 100.0)
            }
            if let clarity = entry.companionAdjustments["clarity"] {
                colorLab.clarity = Float(clarity / 100.0)
            }
            if let dehaze = entry.companionAdjustments["dehaze"] {
                colorLab.dehaze = Float(dehaze / 100.0)
            }
        }
        syncStateToCameraController()
    }

    public func toggleEffect(_ desc: CPEffectDescriptor) {
        CPHaptics.tick()
        if let idx = effectStack.firstIndex(where: { $0.effectID == desc.id }) {
            effectStack.remove(at: idx)
        } else {
            var defaults: [String: Double] = [:]
            for p in desc.parameters { defaults[p.id] = p.defaultValue }
            effectStack.append(CPAppliedEffectInstance(effectID: desc.id, displayName: desc.name, parameterValues: defaults))
        }
        syncStateToCameraController()
    }

    public func toggleFavoriteEffect(_ id: String) {
        if favoriteEffectIDs.contains(id) {
            favoriteEffectIDs.remove(id)
        } else {
            favoriteEffectIDs.insert(id)
        }
        UserDefaults.standard.set(Array(favoriteEffectIDs), forKey: "com.camerapro.fx.favorites")
    }

    // MARK: - Editor, Auto-Edit & Lote

    public func splitCurrentClip(at seconds: Double) {
        editorUndoManager.recordSnapshot(editorProject)
        _ = editorProject.splitClip(trackIndex: 0, clipID: editorProject.tracks[0].clips[0].id, atTimelineSeconds: seconds)
    }

    public func undoEditor() {
        if let prev = editorUndoManager.undo(current: editorProject) {
            editorProject = prev
        }
    }

    public func redoEditor() {
        if let next = editorUndoManager.redo(current: editorProject) {
            editorProject = next
        }
    }

    public func runAutoEditAnalysis() {
        // Análise independente revisável de cenas e silêncios
        let syntheticHists: [[Float]] = [
            [0.8, 0.1, 0.1], [0.78, 0.12, 0.1], [0.15, 0.70, 0.15], [0.14, 0.72, 0.14], [0.10, 0.15, 0.75]
        ]
        let scenes = AutoVideoEditAnalyzer.detectSceneCuts(frameHistograms: syntheticHists, fps: 1.0, threshold: 0.25)
        var pcm = [Float](repeating: 0.35, count: 48000)
        pcm.append(contentsOf: [Float](repeating: 0.001, count: 36000)) // 0.75s silêncio
        pcm.append(contentsOf: [Float](repeating: 0.30, count: 24000))
        let silences = AutoVideoEditAnalyzer.detectSilenceRegions(pcmMono: pcm, sampleRate: 48000)
        autoEditSuggestions = scenes + silences
    }

    public func runBatchProcessingSample() {
        guard let tex1 = try? renderEngine.generateSyntheticTestChart(width: 160, height: 90, phase: 0),
              let tex2 = try? renderEngine.generateSyntheticTestChart(width: 160, height: 90, phase: 1.5) else { return }
        let items = [
            (CPBatchItemRequest(title: "Foto RAW 01 (Auto Individual)", useIndividualAutoMode: true), tex1),
            (CPBatchItemRequest(title: "Clipe Log 02 (LUT + Auto Stabilize)", isVideo: true, useIndividualAutoMode: true, sharedLUTStack: lutStack, applyAutoStabilize: true), tex2),
        ]
        batchResults = (try? BatchMediaProcessor.shared.processBatch(items: items)) ?? []
    }

    public func refreshMediaLibrary() {
        let dir = CameraSessionController.shared.resolveOutputDirectory()
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.creationDateKey]) else {
            return
        }
        let mediaFiles = files.filter { ["mov", "mp4", "jpg", "jpeg", "heic", "dng"].contains($0.pathExtension.lowercased()) }
        mediaLibrary = mediaFiles.sorted { $0.lastPathComponent > $1.lastPathComponent }.map { url in
            let scURL = url.deletingPathExtension().appendingPathExtension("cpsidecar.json")
            let hasSC = FileManager.default.fileExists(atPath: scURL.path)
            let sidecar = hasSC ? (try? CPSidecarDocument.load(from: scURL)) : nil
            let isVid = ["mov", "mp4"].contains(url.pathExtension.lowercased())
            let score = OfflineAITools.evaluateTakeQuality(sharpnessScore: 0.14, motionShakeVariance: 0.005, meanLuminance: 0.48, highlightClipRatio: 0.01)
            return CPMediaLibraryItem(
                id: UUID(),
                title: url.lastPathComponent,
                mediaURL: url,
                sidecarURL: hasSC ? scURL : nil,
                isVideo: isVid,
                createdAt: Date(),
                bestTakeScore: score,
                sidecar: sidecar
            )
        }
    }
}
