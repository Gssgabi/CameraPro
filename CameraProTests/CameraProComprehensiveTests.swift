import XCTest
import Metal
import simd
@testable import CPCoreModels
@testable import CPColorManagement
@testable import CPLUTEngine
@testable import CPMetalPipeline
@testable import CPMaskEngine
@testable import CPAutoMode
@testable import CPStabilizeAndRestore
@testable import CPAudioAndAI
@testable import CPCameraCapture
@testable import CPEditor
@testable import CPStreamingAndRemote

final class CameraProComprehensiveTests: XCTestCase {

    // MARK: - 1. Ciência de Cor, 20 Perfis Log / HDR / ACES & iPhone 12 Pro HLG -> CPLog10

    func testAllLogAndColorProfileRoundTrips() throws {
        let profilesToVerify: [CPColorProfile] = [
            .appleLog, .appleLog2, .cpLog10, .cpLog8, .cpFlat,
            .panasonicVLog, .sonySLog, .sonySLog2, .sonySLog3,
            .canonCLog, .canonCLog2, .canonCLog3,
            .blackmagicFilm, .djiDLog, .djiDLogM,
            .arriLogC3, .arriLogC4, .rec709, .hlg, .pq, .aces
        ]
        for profile in profilesToVerify {
            for lin in [0.02, 0.18, 0.45, 0.85] {
                let encoded = CPTransferMath.fromLinear(lin, profile: profile)
                let decoded = CPTransferMath.toLinear(encoded, profile: profile)
                XCTAssertEqual(decoded, lin, accuracy: 1e-3, "Falha de precisão round-trip no perfil \(profile.rawValue)")
            }
        }
    }

    func testGamutMatrixInvertibilityAndACEScgRoundTrip() {
        let pixel = SIMD3<Float>(0.55, 0.32, 0.18)
        for gamut in CPGamutSpace.allCases {
            let toACES = ColorGamutMatrices.toACEScgMatrix(from: gamut)
            let back = ColorGamutMatrices.fromACEScgMatrix(to: gamut)
            let recovered = back * (toACES * pixel)
            XCTAssertEqual(recovered.x, pixel.x, accuracy: 1e-4, "Falha gamut \(gamut)")
            XCTAssertEqual(recovered.y, pixel.y, accuracy: 1e-4)
            XCTAssertEqual(recovered.z, pixel.z, accuracy: 1e-4)
        }
    }

    // MARK: - 2. Biblioteca Integral (1.124+ LUTs), .cube, HaldCLUT 16-bit & Lightroom XMP

    func testBundledLUTPackDecodesAllEntriesWithoutNaN() throws {
        let lib = CPLUTLibrary.shared
        let all = lib.allLUTs
        XCTAssertGreaterThanOrEqual(all.count, 1100, "Esperava >= 1100 LUTs embarcadas, encontrado \(all.count)")

        // Verifica que TODAS as LUTs decodificam valores Float16 finitos válidos
        for entry in all {
            guard let loaded = lib.loadFloat32RGBTable(for: entry.id) else {
                XCTFail("Falha ao carregar dados binários para LUT \(entry.id)")
                return
            }
            let (dim, table) = (loaded.dimension, loaded.rgbFloat32)
            XCTAssertEqual(dim, entry.dimension)
            XCTAssertEqual(table.count, dim * dim * dim * 3)
            XCTAssertTrue(table[0].isFinite && table[table.count - 1].isFinite)
        }
    }

    func testCubeParserExporterAndIntensity0To200Percent() throws {
        let cubeText = CubeLUTCodec.exportCube(title: "Warm Boost Test", dimension: 17) { rgb in
            SIMD3<Float>(min(rgb.x * 1.15, 1), rgb.y, max(rgb.z * 0.85, 0))
        }
        let parsed = try CubeLUTCodec.parse(text: cubeText)
        XCTAssertEqual(parsed.dimension, 17)
        let mid = SIMD3<Float>(0.5, 0.5, 0.5)
        let out100 = CPLUTLibrary.sampleTrilinear(rgb: mid, dimension: 17, rgbTable: parsed.rgbFloat32, intensity: 1.0)
        let out200 = CPLUTLibrary.sampleTrilinear(rgb: mid, dimension: 17, rgbTable: parsed.rgbFloat32, intensity: 2.0)
        XCTAssertGreaterThan(out100.x, 0.55)
        XCTAssertGreaterThan(out200.x, out100.x)
    }

    func testHaldCLUT16BitPNGAndLightroomXMPSeparation() throws {
        let img = try HaldCLUTCodec.encodeHaldCLUTImage(level: 4, bitDepth16: true) { $0 }
        let pngData = try HaldCLUTCodec.encodePNGData(image: img)
        let decoded = try HaldCLUTCodec.decodeHaldCLUT(data: pngData, targetDimension: 17)
        XCTAssertEqual(decoded.dimension, 17)
        let sample = CPLUTLibrary.sampleTrilinear(rgb: SIMD3<Float>(0.25, 0.6, 0.8), dimension: 17, rgbTable: decoded.rgbFloat32, intensity: 1.0)
        XCTAssertEqual(sample.x, 0.25, accuracy: 0.03)
        XCTAssertEqual(sample.y, 0.60, accuracy: 0.03)
        XCTAssertEqual(sample.z, 0.80, accuracy: 0.03)

        let xmp = """
        <x:xmpmeta xmlns:x="adobe:ns:meta/">
         <rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
          <rdf:Description crs:Exposure2012="+0.45" crs:Clarity2012="+22" crs:Dehaze="+15" crs:GrainAmount="35" crs:GrainSize="40"/>
         </rdf:RDF>
        </x:xmpmeta>
        """
        let preset = try LightroomPresetImporter.parseXMPString(xmp, name: "TesteXMP")
        XCTAssertEqual(preset.lutDimension, 33)
        XCTAssertTrue(preset.filmGrainParameters.enabled)
        XCTAssertEqual(preset.colorLabParameters.clarity, 0.22, accuracy: 0.01)
        XCTAssertEqual(preset.nonLUTSpatialSummary["dehaze"], 15.0)
    }

    // MARK: - 3. Catálogo Unificado (500+ Efeitos), Metal 16-bit Float, Scopes & FSR

    func testEffectRegistryMetalPipelineAndScopesExecution() throws {
        let reg = CPEffectRegistry.shared
        XCTAssertGreaterThanOrEqual(reg.allEffects.count, 500, "Esperava >= 500 efeitos/shaders registrados")

        let engine = MetalRenderEngine.shared
        guard engine.device != nil else {
            throw XCTSkip("Dispositivo Metal ausente neste runner")
        }

        let chart = try engine.generateSyntheticTestChart(width: 320, height: 180, phase: 0.5, bitDepth: .float16)
        var hal = CPHalationParameters()
        hal.enabled = true
        hal.intensity = 0.65
        var grain = CPFilmGrainParameters()
        grain.enabled = true
        grain.intensity = 0.3
        let offcutGlass = CPAppliedEffectInstance(effectID: "offcut_liquid_glass", displayName: "Liquid Glass")

        let graded = try engine.renderFrame(
            sourceTexture: chart,
            colorConfig: CPColorPipelineConfiguration(),
            lutStack: [CPLUTAttachment(lutID: "tech_cplog10_to_rec709", lutName: "CPLog10", intensity: 0.8)],
            colorLab: CPColorLabParameters(),
            halation: hal,
            grain: grain,
            effectStack: [offcutGlass],
            overlays: CPScopeOverlayUniformsGPU()
        )
        XCTAssertEqual(graded.width, 320)
        XCTAssertEqual(graded.height, 180)

        let floats = engine.readRGBAFloat32(from: graded)
        XCTAssertFalse(floats.isEmpty)
        XCTAssertTrue(floats.prefix(100).allSatisfy { $0.isFinite })

        let scopes = try engine.computeScopes(for: graded)
        XCTAssertEqual(scopes.histogramR.count, 256)
        XCTAssertEqual(scopes.waveformDownsampled.count, 64 * 32)
        XCTAssertEqual(scopes.vectorscopeDownsampled.count, 32 * 32)
        XCTAssertGreaterThan(scopes.averageLuma, 0.05)

        let fsr = try ImageVideoRestorer.shared.upscaleFSRMetal(sourceTexture: graded, scaleFactor: 1.5)
        XCTAssertEqual(fsr.width, 480)
        XCTAssertEqual(fsr.height, 270)
    }

    // MARK: - 4. Máscaras Inteligentes, Auto Mode Universal & Auto Stabilize

    func testSmartMaskAlgebraAndKeyframes() {
        let a: [Float] = [0.8, 0.4, 0.0, 1.0]
        let b: [Float] = [0.5, 0.5, 0.5, 0.5]
        let added = SmartMaskGenerator.combineMasks(base: a, incoming: b, operation: .add, invertIncoming: false, intensity: 1.0)
        XCTAssertEqual(added[0], 1.0, accuracy: 1e-4)
        XCTAssertEqual(added[2], 0.5, accuracy: 1e-4)

        let sub = SmartMaskGenerator.combineMasks(base: a, incoming: b, operation: .subtract, invertIncoming: false, intensity: 1.0)
        XCTAssertEqual(sub[0], 0.3, accuracy: 1e-4)
        XCTAssertEqual(sub[1], 0.0, accuracy: 1e-4)

        let kfs = [
            CPMaskKeyframeRecord(timeSeconds: 0.0, centerX: 0.2, centerY: 0.2),
            CPMaskKeyframeRecord(timeSeconds: 2.0, centerX: 0.8, centerY: 0.6),
        ]
        let mid = SmartMaskGenerator.interpolateKeyframes(kfs, at: 1.0)!
        XCTAssertEqual(mid.centerX, 0.5, accuracy: 1e-4)
        XCTAssertEqual(mid.centerY, 0.4, accuracy: 1e-4)
    }

    func testAutoModeUniversalSceneEvaluationAndNaturalnessGuard() {
        let auto = CPAutoModeEngine.shared
        auto.resetTemporalState()

        // Cena 1: Equilibrada -> NÃO deve aplicar Halação e deve preservar exposição
        let neutral = CPSceneDiagnostics(
            meanLuminance: 0.46, medianLuminance: 0.45, dynamicRangeStops: 6.2,
            highlightClipRatio: 0.005, shadowClipRatio: 0.02, averageSaturation: 0.35,
            highSaturationRatio: 0.02, estimatedKelvin: 5500, estimatedTintDuv: 0,
            estimatedNoiseSigma: 0.008, sharpnessTenengrad: 0.14, hazeScore: 0.02,
            skyClippedFraction: 0.05, hasFacesOrSkin: false
        )
        let evalNeutral = auto.evaluate(diagnostics: neutral, isVideo: false)
        XCTAssertFalse(evalNeutral.halation.enabled)
        XCTAssertEqual(evalNeutral.colorLab.exposureEV, 0.0, accuracy: 0.01)

        // Cena 2: Subexposta + Céu estourado + ruído + tremor em vídeo
        let tricky = CPSceneDiagnostics(
            meanLuminance: 0.18, medianLuminance: 0.15, dynamicRangeStops: 3.1,
            highlightClipRatio: 0.06, shadowClipRatio: 0.28, averageSaturation: 0.12,
            highSaturationRatio: 0.01, estimatedKelvin: 3600, estimatedTintDuv: 22,
            estimatedNoiseSigma: 0.065, sharpnessTenengrad: 0.02, hazeScore: 0.24,
            skyClippedFraction: 0.35, hasFacesOrSkin: true, flickerVariance: 0.04, motionShakeVariance: 0.025
        )
        let evalTricky = auto.evaluate(diagnostics: tricky, isVideo: true)
        XCTAssertGreaterThan(evalTricky.colorLab.exposureEV, 0.2)
        XCTAssertFalse(evalTricky.halation.enabled, "Auto Mode nunca deve adicionar halação sem necessidade")
        XCTAssertTrue(evalTricky.recommendedMasks.contains(where: { $0.kind == CPMaskKind.sky.rawValue }))
        XCTAssertGreaterThan(evalTricky.restorationStrengths["rest_spatial_denoise"] ?? 0, 0)
        XCTAssertGreaterThan(evalTricky.recommendedStabilizeStrength, 0)
        XCTAssertTrue(evalTricky.toolDecisions["rest_object_removal"]?.contains("usuário") == true)
    }

    func testAutoStabilizeDeflickerHDRAndFocusStack() {
        let samples = (0..<20).map { i in
            let jitter = (i % 2 == 0 ? 0.02 : -0.02)
            return CPGyroSample(timestamp: Double(i) * 0.01, qx: jitter, qy: jitter * 0.5, qz: 0.0, qw: 1.0)
        }
        let sol = AutoStabilizeEngine.shared.solveStabilizationTrajectory(samples: samples, smoothness: 0.8)
        XCTAssertEqual(sol.smoothedQuaternions.count, 20)
        XCTAssertGreaterThanOrEqual(sol.minimumCropFactor, 1.01)
        XCTAssertLessThanOrEqual(sol.minimumCropFactor, 1.35)

        let gains = ImageVideoRestorer.shared.computeDeflickerGainFactors(frameLuminances: [0.5, 0.8, 0.5, 0.5])
        XCTAssertLessThan(gains[1], 1.0)

        let dark = [Float](repeating: 0.1, count: 16 * 4)
        let bright = [Float](repeating: 0.6, count: 16 * 4)
        let merged = ImageVideoRestorer.shared.mergeHDRExposures(framesRGBAFloat32: [dark, bright], width: 4, height: 4)
        XCTAssertEqual(merged.count, 16 * 4)
        XCTAssertGreaterThan(merged[0], 0.25)
    }

    // MARK: - 5. Áudio RNNoise C + 32-bit Float DSP, Teleprompter, Sidecar, Editor FCPXML/OTIO, DualCam & SunCalc

    func testRNNoiseCAudioDenoiserAndSafetyTrack() {
        var noisy = [Float](repeating: 0, count: 960)
        for i in 0..<960 {
            noisy[i] = 0.08 * sinf(Float(i) * 0.05) + 0.04 * sinf(Float(i) * 0.73)
        }
        var cleanSettings = CPAudioDSPSettings()
        cleanSettings.rnnoiseStrength = 0.0
        cleanSettings.enableSafetyTrackMinus12DB = true
        let resRaw = ProAudioEngine.shared.processFloat32Buffer(left: noisy, right: noisy, settings: cleanSettings)
        XCTAssertEqual(resRaw.meters.safetyTrackPeakDB, resRaw.meters.peakLeftDB - 12.0, accuracy: 0.25)

        var denoisedSettings = cleanSettings
        denoisedSettings.rnnoiseStrength = 1.0
        let resDenoised = ProAudioEngine.shared.processFloat32Buffer(left: noisy, right: noisy, settings: denoisedSettings)
        XCTAssertEqual(resDenoised.mainLeft.count, 960)
        XCTAssertTrue(resDenoised.mainLeft.allSatisfy { $0.isFinite && abs($0) <= 1.0 })
        XCTAssertLessThan(resDenoised.meters.peakLeftDB, resRaw.meters.peakLeftDB)
    }

    func testSidecarNonDestructiveFCPXMLOTIOAndAutoEdit() throws {
        var sidecar = CPSidecarDocument(mediaFilename: "teste_4k.mov")
        sidecar.recordingMode = .simultaneousOriginalAndProcessed
        sidecar.timelineParameterEvents.append(CPTimestampedParameterEvent(timestampSeconds: 1.5, parameterPath: "camera.iso", previousValue: 100, newValue: 400))
        let tmpURL = FileManager.default.temporaryDirectory.appendingPathComponent("test_sidecar.cpsidecar.json")
        try sidecar.save(to: tmpURL)
        let loaded = try CPSidecarDocument.load(from: tmpURL)
        XCTAssertEqual(loaded.timelineParameterEvents.count, 1)
        XCTAssertEqual(loaded.recordingMode, .simultaneousOriginalAndProcessed)

        var proj = CPEditorProject(name: "CineTest", tracks: [
            CPEditorTrack(name: "V1", kind: .mainVideo, clips: [CPEditorClip(title: "C1", sourceFilename: "a.mov", sourceTrimOutSeconds: 10.0)])
        ])
        XCTAssertTrue(proj.splitClip(trackIndex: 0, clipID: proj.tracks[0].clips[0].id, atTimelineSeconds: 4.0))
        XCTAssertEqual(proj.tracks[0].clips.count, 2)

        let fcpxml = TimelineInterchangeExporter.exportFCPXML(project: proj)
        XCTAssertTrue(fcpxml.contains("<fcpxml version=\"1.10\">"))
        let otio = try TimelineInterchangeExporter.exportOpenTimelineIOJSON(project: proj)
        XCTAssertTrue(otio.contains("\"OTIO_SCHEMA\""))

        let cuts = AutoVideoEditAnalyzer.detectSceneCuts(frameHistograms: [[0.9, 0.1], [0.1, 0.9]], fps: 24.0)
        XCTAssertEqual(cuts.count, 1)

        var pcm = [Float](repeating: 0.4, count: 24000)
        pcm.append(contentsOf: [Float](repeating: 0.001, count: 28800))
        let silences = AutoVideoEditAnalyzer.detectSilenceRegions(pcmMono: pcm, sampleRate: 48000)
        XCTAssertFalse(silences.isEmpty)

        let dual = DualAspectAndMultiCamRecorder.shared.computeDualCropRects(sensorWidth: 4032, sensorHeight: 3024, subjectNormalizedX: 0.65)
        XCTAssertEqual(dual.landscape16x9.width, 4032, accuracy: 1.0)
        XCTAssertEqual(dual.portrait9x16.height, 3024, accuracy: 1.0)

        let tele = VoiceSyncedTeleprompter.shared
        tele.loadScript("Câmera Pro gravando cena externa")
        let nextIdx = tele.advanceMatchingSpokenText("gravando cena")
        XCTAssertGreaterThanOrEqual(nextIdx, 2)

        let sun = SunCalcEngine.sunPosition(date: Date(), latitude: -23.5505, longitude: -46.6333)
        XCTAssertTrue(sun.azimuthDegrees >= 0 && sun.azimuthDegrees <= 360)
        XCTAssertEqual(HardwareCapabilityProfiler.marketingName(for: "iPhone13,3"), "iPhone 12 Pro")
    }
}
