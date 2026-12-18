import CoreGraphics
import CoreImage
import CoreVideo
import Foundation
import Metal
import simd
import CPCoreModels
import CPColorManagement
import CPLUTEngine

// MARK: - GPU Uniform Layouts (Alinhados exatamente com os arquivos .metal)

public struct CPColorSpaceUniformsGPU {
    public var inputProfileCode: Int32 = 11
    public var workingProfileCode: Int32 = 10
    public var outputProfileCode: Int32 = 11
    public var isLogPassthrough: Int32 = 0
    public var lut1Intensity: Float = 1.0
    public var lut2Intensity: Float = 1.0
    public var technicalLUTIntensity: Float = 1.0
    public var hasLUT1: Int32 = 0
    public var hasLUT2: Int32 = 0
    public var hasTechnicalLUT: Int32 = 0
    public var gamutMatrix: simd_float3x3 = matrix_identity_float3x3
}

public struct CPColorLabUniformsGPU {
    public var exposureEV: Float = 0
    public var contrast: Float = 0
    public var saturation: Float = 0
    public var vibrance: Float = 0
    public var temperatureKelvin: Float = 5600
    public var tint: Float = 0
    public var shadows: Float = 0
    public var highlights: Float = 0
    public var whites: Float = 0
    public var blacks: Float = 0
    public var liftRGB: SIMD3<Float> = .zero
    public var gammaRGB: SIMD3<Float> = .zero
    public var gainRGB: SIMD3<Float> = .zero
    public var offsetRGB: SIMD3<Float> = .zero
    public var splitShadowHue: Float = 0
    public var splitShadowSat: Float = 0
    public var splitHighlightHue: Float = 0
    public var splitHighlightSat: Float = 0
    public var splitBalance: Float = 0
    public var skinWarmth: Float = 0
    public var sharpness: Float = 0
    public var clarity: Float = 0
    public var textureAmount: Float = 0
    public var dehaze: Float = 0
    public var blackPedestal: SIMD3<Float> = .zero
    public var channelMixR: SIMD3<Float> = SIMD3<Float>(1, 0, 0)
    public var channelMixG: SIMD3<Float> = SIMD3<Float>(0, 1, 0)
    public var channelMixB: SIMD3<Float> = SIMD3<Float>(0, 0, 1)
    public var beforeAfterSplitX: Float = 0
    public var useACESODT: Int32 = 0
    public var hslHue: (Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0)
    public var hslSat: (Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0)
    public var hslLum: (Float, Float, Float, Float, Float, Float, Float, Float) = (0, 0, 0, 0, 0, 0, 0, 0)
}

public struct CPCineHalationUniformsGPU {
    public var intensity: Float = 0
    public var colorHue: Float = 0.025
    public var radius: Float = 8.0
    public var dispersion: Float = 0.45
    public var threshold: Float = 0.72
    public var softness: Float = 0.60
    public var mixAmount: Float = 1.0
    public var enabled: Int32 = 0
}

public struct CPCineFilmUniformsGPU {
    public var bloomIntensity: Float = 0
    public var glowIntensity: Float = 0
    public var deepGlowIntensity: Float = 0
    public var blackMist: Float = 0
    public var diffusion: Float = 0
    public var softFocus: Float = 0
    public var grainIntensity: Float = 0
    public var grainSize: Float = 1.0
    public var grainLumaResp: Float = 0.65
    public var grainChroma: Float = 0.35
    public var filmFade: Float = 0
    public var filmDust: Float = 0
    public var filmScratches: Float = 0
    public var filmBurn: Float = 0
    public var lightLeaks: Float = 0
    public var gateWeave: Float = 0
    public var filmFlicker: Float = 0
    public var vignetteAmount: Float = 0
    public var vignetteMidpoint: Float = 0.5
    public var chromaticAberration: Float = 0
    public var lensFlare: Float = 0
    public var motionBlur: Float = 0
    public var lensBlur: Float = 0
    public var tonalCompression: Float = 0
    public var vhsAnalog: Float = 0
    public var timeSeconds: Float = 0
    public var frameIndex: UInt32 = 0
}

public struct CPOffcutShaderUniformsGPU {
    public var kernelVariant: Int32 = 201
    public var intensity: Float = 0.65
    public var scale: Float = 1.0
    public var speed: Float = 0.5
    public var mixAmount: Float = 1.0
    public var timeSeconds: Float = 0.0
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
}

public struct CPScopeOverlayUniformsGPU {
    public var falseColorEnabled: Int32 = 0
    public var zebrasEnabled: Int32 = 0
    public var zebraLowIRE: Float = 0.04
    public var zebraHighIRE: Float = 0.94
    public var focusPeakingEnabled: Int32 = 0
    public var peakingThreshold: Float = 0.14
    public var peakingColor: SIMD3<Float> = SIMD3<Float>(0.2, 1.0, 0.35)
    public var clippingWarningEnabled: Int32 = 0
    public var gamutWarningEnabled: Int32 = 0
    public var anamorphicDeSqueeze: Float = 1.0

    public init() {}
}

public struct CPScopesTelemetryData: Sendable {
    public let histogramR: [Float]
    public let histogramG: [Float]
    public let histogramB: [Float]
    public let histogramLuma: [Float]
    public let waveformDownsampled: [Float] // 64 x 32 grid normalized 0..1
    public let vectorscopeDownsampled: [Float] // 32 x 32 grid normalized 0..1
    public let averageLuma: Float
    public let highlightClipFraction: Float
    public let shadowClipFraction: Float

    public init(
        histogramR: [Float],
        histogramG: [Float],
        histogramB: [Float],
        histogramLuma: [Float],
        waveformDownsampled: [Float],
        vectorscopeDownsampled: [Float],
        averageLuma: Float,
        highlightClipFraction: Float,
        shadowClipFraction: Float
    ) {
        self.histogramR = histogramR
        self.histogramG = histogramG
        self.histogramB = histogramB
        self.histogramLuma = histogramLuma
        self.waveformDownsampled = waveformDownsampled
        self.vectorscopeDownsampled = vectorscopeDownsampled
        self.averageLuma = averageLuma
        self.highlightClipFraction = highlightClipFraction
        self.shadowClipFraction = shadowClipFraction
    }
}

/// Pool de texturas reutilizáveis de 16-bit / 32-bit Float evitando alocações contínuas de memória e quedas para 8 bits.
public final class MetalTexturePool: @unchecked Sendable {
    private let device: MTLDevice
    private let lock = NSLock()
    private var pool: [String: [MTLTexture]] = [:]

    public init(device: MTLDevice) {
        self.device = device
    }

    public func checkout(width: Int, height: Int, pixelFormat: MTLPixelFormat = .rgba16Float) -> MTLTexture? {
        let w = max(width, 1), h = max(height, 1)
        let key = "\(w)x\(h)x\(pixelFormat.rawValue)"
        lock.lock()
        if var list = pool[key], !list.isEmpty {
            let tex = list.removeLast()
            pool[key] = list
            lock.unlock()
            return tex
        }
        lock.unlock()

        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: pixelFormat, width: w, height: h, mipmapped: false)
        desc.usage = [.shaderRead, .shaderWrite, .renderTarget]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    public func checkin(_ texture: MTLTexture) {
        let key = "\(texture.width)x\(texture.height)x\(texture.pixelFormat.rawValue)"
        lock.lock()
        var list = pool[key] ?? []
        if list.count < 6 {
            list.append(texture)
            pool[key] = list
        }
        lock.unlock()
    }

    public func purge() {
        lock.lock()
        pool.removeAll()
        lock.unlock()
    }
}

public final class MetalRenderEngine: @unchecked Sendable {
    public static let shared = MetalRenderEngine()

    public let device: MTLDevice?
    public let commandQueue: MTLCommandQueue?
    public let shaderLoader: MetalShaderLoader?
    public let texturePool: MetalTexturePool?
    private var cvTextureCache: CVMetalTextureCache?
    private var identityLUT1x1: MTLTexture?
    private var identityCurves1x1: MTLTexture?
    private let ciContext: CIContext

    private init() {
        let dev = MTLCreateSystemDefaultDevice()
        self.device = dev
        self.commandQueue = dev?.makeCommandQueue()
        if let dev {
            self.shaderLoader = MetalShaderLoader(device: dev)
            self.texturePool = MetalTexturePool(device: dev)
            var cache: CVMetalTextureCache?
            CVMetalTextureCacheCreate(kCFAllocatorDefault, nil, dev, nil, &cache)
            self.cvTextureCache = cache
            self.ciContext = CIContext(mtlDevice: dev, options: [
                .workingFormat: CIFormat.RGBAh,
                .workingColorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB) as Any
            ])
            self.identityLUT1x1 = Self.makeDummy3DTexture(device: dev)
            self.identityCurves1x1 = Self.makeDummy2DTexture(device: dev)
        } else {
            self.shaderLoader = nil
            self.texturePool = nil
            self.ciContext = CIContext()
        }
    }

    private static func makeDummy3DTexture(device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor()
        desc.textureType = .type3D
        desc.pixelFormat = .rgba16Float
        desc.width = 2
        desc.height = 2
        desc.depth = 2
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }
        let zero = CPHalfFloatCodec.floatToHalf(0.0), one = CPHalfFloatCodec.floatToHalf(1.0)
        let data: [UInt16] = [
            zero, zero, zero, one, one, zero, zero, one,
            zero, one, zero, one, one, one, zero, one,
            zero, zero, one, one, one, zero, one, one,
            zero, one, one, one, one, one, one, one,
        ]
        data.withUnsafeBytes {
            tex.replace(region: MTLRegionMake3D(0, 0, 0, 2, 2, 2), mipmapLevel: 0, slice: 0, withBytes: $0.baseAddress!, bytesPerRow: 16, bytesPerImage: 32)
        }
        return tex
    }

    private static func makeDummy2DTexture(device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 2, height: 2, mipmapped: false)
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        return device.makeTexture(descriptor: desc)
    }

    /// Escala adaptativa de prévia segundo estado térmico e memória sem reduzir o arquivo original gravado (Seção 46).
    public func recommendedPreviewScale(for thermalState: ProcessInfo.ThermalState = ProcessInfo.processInfo.thermalState) -> Double {
        switch thermalState {
        case .nominal: return 1.0
        case .fair: return 0.85
        case .serious: return 0.65
        case .critical: return 0.50
        @unknown default: return 0.75
        }
    }

    public func preferredPixelFormat(mode: CPInternalBitDepthMode) -> MTLPixelFormat {
        guard let device else { return .rgba16Float }
        if mode == .float32 && device.supports32BitFloatFiltering {
            return .rgba32Float
        }
        return .rgba16Float
    }

    public func generateSyntheticTestChart(width: Int = 640, height: Int = 360, phase: Float = 0, bitDepth: CPInternalBitDepthMode = .float16) throws -> MTLTexture {
        guard let device, let queue = commandQueue, let loader = shaderLoader, let pool = texturePool else {
            throw NSError(domain: "com.camerapro.metal", code: -1, userInfo: [NSLocalizedDescriptionKey: "Dispositivo Metal indisponível"])
        }
        let fmt = preferredPixelFormat(mode: bitDepth)
        guard let outTex = pool.checkout(width: width, height: height, pixelFormat: fmt),
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else {
            throw NSError(domain: "com.camerapro.metal", code: -2, userInfo: nil)
        }
        let pso = try loader.computePipeline(named: "cpGenerateSyntheticTestChart")
        var p = phase
        enc.setComputePipelineState(pso)
        enc.setTexture(outTex, index: 0)
        enc.setBytes(&p, length: MemoryLayout<Float>.stride, index: 0)
        dispatch2D(encoder: enc, pipeline: pso, width: width, height: height)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()
        return outTex
    }

    public func makeTexture(from pixelBuffer: CVPixelBuffer, bitDepth: CPInternalBitDepthMode = .float16) throws -> MTLTexture {
        guard let cache = cvTextureCache, let queue = commandQueue, let loader = shaderLoader, let pool = texturePool else {
            throw NSError(domain: "com.camerapro.metal", code: -3, userInfo: nil)
        }
        let planeCount = CVPixelBufferGetPlaneCount(pixelBuffer)
        let w = CVPixelBufferGetWidth(pixelBuffer)
        let h = CVPixelBufferGetHeight(pixelBuffer)
        let pxFmt = CVPixelBufferGetPixelFormatType(pixelBuffer)
        let is10BitHLG = (pxFmt == kCVPixelFormatType_420YpCbCr10BiPlanarVideoRange || pxFmt == kCVPixelFormatType_420YpCbCr10BiPlanarFullRange)

        if planeCount >= 2 {
            var yCV: CVMetalTexture?
            var uvCV: CVMetalTexture?
            let yFmt: MTLPixelFormat = is10BitHLG ? .r16Unorm : .r8Unorm
            let uvFmt: MTLPixelFormat = is10BitHLG ? .rg16Unorm : .rg8Unorm
            CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, yFmt, w, h, 0, &yCV)
            CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, uvFmt, w / 2, h / 2, 1, &uvCV)
            guard let yCV, let uvCV,
                  let yTex = CVMetalTextureGetTexture(yCV),
                  let uvTex = CVMetalTextureGetTexture(uvCV),
                  let outTex = pool.checkout(width: w, height: h, pixelFormat: preferredPixelFormat(mode: bitDepth)),
                  let cmd = queue.makeCommandBuffer(),
                  let enc = cmd.makeComputeCommandEncoder() else {
                throw NSError(domain: "com.camerapro.metal", code: -4, userInfo: nil)
            }
            let pso = try loader.computePipeline(named: "cpDecodeYCbCrBiplanarToLinear")
            var flag: Int32 = is10BitHLG ? 1 : 0
            enc.setComputePipelineState(pso)
            enc.setTexture(yTex, index: 0)
            enc.setTexture(uvTex, index: 1)
            enc.setTexture(outTex, index: 2)
            enc.setBytes(&flag, length: MemoryLayout<Int32>.stride, index: 0)
            dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
            enc.endEncoding()
            cmd.commit()
            cmd.waitUntilCompleted()
            return outTex
        } else {
            var bgraCV: CVMetalTexture?
            CVMetalTextureCacheCreateTextureFromImage(kCFAllocatorDefault, cache, pixelBuffer, nil, .bgra8Unorm, w, h, 0, &bgraCV)
            guard let bgraCV, let tex = CVMetalTextureGetTexture(bgraCV) else {
                throw NSError(domain: "com.camerapro.metal", code: -5, userInfo: nil)
            }
            return tex
        }
    }

    public func makeTexture(from cgImage: CGImage, bitDepth: CPInternalBitDepthMode = .float16) throws -> MTLTexture {
        guard let device, let pool = texturePool else {
            throw NSError(domain: "com.camerapro.metal", code: -6, userInfo: nil)
        }
        let w = cgImage.width, h = cgImage.height
        let fmt = preferredPixelFormat(mode: bitDepth)
        guard let tex = pool.checkout(width: w, height: h, pixelFormat: fmt) else {
            throw NSError(domain: "com.camerapro.metal", code: -7, userInfo: nil)
        }
        var floats = [Float](repeating: 0, count: w * h * 4)
        guard let cs = CGColorSpace(name: CGColorSpace.extendedLinearSRGB) ?? CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &floats,
                width: w,
                height: h,
                bitsPerComponent: 32,
                bytesPerRow: w * 16,
                space: cs,
                bitmapInfo: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw NSError(domain: "com.camerapro.metal", code: -8, userInfo: nil)
        }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: w, height: h))

        if fmt == .rgba32Float {
            floats.withUnsafeBytes {
                tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 16)
            }
        } else {
            var halfs = [UInt16](repeating: 0, count: floats.count)
            for i in 0..<floats.count {
                halfs[i] = CPHalfFloatCodec.floatToHalf(floats[i])
            }
            halfs.withUnsafeBytes {
                tex.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: w * 8)
            }
        }
        return tex
    }

    /// Executa a cadeia completa 16/32-bit Float: Color Space/Log + LUTs + Color Lab + Halation + Efeitos Cinematográficos + Shaders Offcut/Catálogo + Overlays.
    public func renderFrame(
        sourceTexture: MTLTexture,
        colorConfig: CPColorPipelineConfiguration,
        lutStack: [CPLUTAttachment],
        colorLab: CPColorLabParameters,
        halation: CPHalationParameters,
        grain: CPFilmGrainParameters,
        effectStack: [CPAppliedEffectInstance],
        overlays: CPScopeOverlayUniformsGPU = CPScopeOverlayUniformsGPU(),
        timeSeconds: Float = 0,
        frameIndex: UInt32 = 0,
        beforeAfterSplitX: Float = 0,
        bitDepth: CPInternalBitDepthMode = .float16
    ) throws -> MTLTexture {
        guard let device, let queue = commandQueue, let loader = shaderLoader, let pool = texturePool,
              let dummy3D = identityLUT1x1, let dummy2D = identityCurves1x1 else {
            throw NSError(domain: "com.camerapro.metal", code: -9, userInfo: nil)
        }

        let w = sourceTexture.width, h = sourceTexture.height
        let fmt = preferredPixelFormat(mode: bitDepth)
        guard let texA = pool.checkout(width: w, height: h, pixelFormat: fmt),
              let texB = pool.checkout(width: w, height: h, pixelFormat: fmt),
              let cmd = queue.makeCommandBuffer() else {
            throw NSError(domain: "com.camerapro.metal", code: -10, userInfo: nil)
        }

        var currentIn: MTLTexture = sourceTexture
        var currentOut: MTLTexture = texA

        func swapTextures() {
            currentIn = currentOut
            currentOut = (currentOut === texA) ? texB : texA
        }

        // Passo 1: Color Space, Log & até 2 LUTs + LUT Técnica
        do {
            let pso = try loader.computePipeline(named: "cpColorSpaceAndLUTPass")
            var u = CPColorSpaceUniformsGPU()
            u.inputProfileCode = Self.profileCode(colorConfig.captureProfile)
            u.workingProfileCode = Self.profileCode(colorConfig.workingProfile)
            u.outputProfileCode = Self.profileCode(colorConfig.exportProfile)
            u.gamutMatrix = ColorGamutMatrices.conversionMatrix(
                from: CPGamutSpace.gamut(for: colorConfig.captureProfile),
                to: CPGamutSpace.gamut(for: colorConfig.workingProfile)
            )
            let techTex = colorConfig.technicalLUTID.flatMap { CPLUTLibrary.shared.metalTexture3D(for: $0, device: device) }
            let lut1 = lutStack.indices.contains(0) ? CPLUTLibrary.shared.metalTexture3D(for: lutStack[0].lutID, device: device) : nil
            let lut2 = lutStack.indices.contains(1) ? CPLUTLibrary.shared.metalTexture3D(for: lutStack[1].lutID, device: device) : nil

            u.hasTechnicalLUT = techTex != nil ? 1 : 0
            u.technicalLUTIntensity = 1.0
            u.hasLUT1 = lut1 != nil ? 1 : 0
            u.lut1Intensity = lutStack.indices.contains(0) ? lutStack[0].intensity : 1.0
            u.hasLUT2 = lut2 != nil ? 1 : 0
            u.lut2Intensity = lutStack.indices.contains(1) ? lutStack[1].intensity : 1.0

            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(currentIn, index: 0)
                enc.setTexture(currentOut, index: 1)
                enc.setTexture(techTex ?? dummy3D, index: 2)
                enc.setTexture(lut1 ?? dummy3D, index: 3)
                enc.setTexture(lut2 ?? dummy3D, index: 4)
                enc.setBytes(&u, length: MemoryLayout<CPColorSpaceUniformsGPU>.stride, index: 0)
                dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
                enc.endEncoding()
                swapTextures()
            }
        }

        // Passo 2: Color Lab Completo
        do {
            let pso = try loader.computePipeline(named: "cpColorLabGradeKernel")
            var u = Self.makeColorLabUniforms(from: colorLab, splitX: beforeAfterSplitX)
            let curvesTex = make1DCurvesTexture(from: colorLab, device: device) ?? dummy2D
            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(currentIn, index: 0)
                enc.setTexture(currentOut, index: 1)
                enc.setTexture(curvesTex, index: 2)
                enc.setBytes(&u, length: MemoryLayout<CPColorLabUniformsGPU>.stride, index: 0)
                dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
                enc.endEncoding()
                swapTextures()
            }
        }

        // Passo 3: Halação Física (se ativa)
        if halation.enabled && halation.intensity > 0.001 {
            let pso = try loader.computePipeline(named: "cpPhysicalHalationKernel")
            var hu = CPCineHalationUniformsGPU(
                intensity: halation.intensity,
                colorHue: halation.colorHue,
                radius: halation.radius,
                dispersion: halation.dispersion,
                threshold: halation.threshold,
                softness: halation.softness,
                mixAmount: halation.mix,
                enabled: 1
            )
            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(currentIn, index: 0)
                enc.setTexture(currentOut, index: 1)
                enc.setBytes(&hu, length: MemoryLayout<CPCineHalationUniformsGPU>.stride, index: 0)
                dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
                enc.endEncoding()
                swapTextures()
            }
        }

        // Passo 4: Efeitos Cinematográficos + Grão Orgânico
        let filmU = Self.makeFilmUniforms(grain: grain, colorLab: colorLab, effects: effectStack, timeSeconds: timeSeconds, frameIndex: frameIndex)
        if filmU.grainIntensity > 0.001 || filmU.bloomIntensity > 0.001 || filmU.glowIntensity > 0.001 || filmU.deepGlowIntensity > 0.001 || filmU.blackMist > 0.001 || filmU.diffusion > 0.001 || filmU.softFocus > 0.001 || abs(filmU.vignetteAmount) > 0.001 || filmU.chromaticAberration > 0.001 || filmU.lensFlare > 0.001 || filmU.lightLeaks > 0.001 || filmU.filmBurn > 0.001 || filmU.filmFade > 0.001 {
            let pso = try loader.computePipeline(named: "cpCinematographicEffectsKernel")
            var fu = filmU
            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(currentIn, index: 0)
                enc.setTexture(currentOut, index: 1)
                enc.setBytes(&fu, length: MemoryLayout<CPCineFilmUniformsGPU>.stride, index: 0)
                dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
                enc.endEncoding()
                swapTextures()
            }
        }

        // Passo 5: Shaders Ópticos Offcut / Paper / ShadersKit / Harbeth / BBMetalImage ordenáveis
        for fx in effectStack where fx.isEnabled {
            guard let desc = CPEffectRegistry.shared.descriptor(for: fx.effectID),
                  desc.kernelVariant >= 200 && desc.kernelVariant < 900 else { continue }
            let pso = try loader.computePipeline(named: "cpOffcutAndCreativeDispatchKernel")
            var ou = CPOffcutShaderUniformsGPU(
                kernelVariant: Int32(desc.kernelVariant),
                intensity: Float(fx.parameterValues["intensity"] ?? 0.65),
                scale: Float(fx.parameterValues["scale"] ?? 1.0),
                speed: Float(fx.parameterValues["speed"] ?? 0.5),
                mixAmount: Float(fx.parameterValues["mix"] ?? 1.0),
                timeSeconds: timeSeconds,
                center: SIMD2<Float>(0.5, 0.5)
            )
            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(currentIn, index: 0)
                enc.setTexture(currentOut, index: 1)
                enc.setBytes(&ou, length: MemoryLayout<CPOffcutShaderUniformsGPU>.stride, index: 0)
                dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
                enc.endEncoding()
                swapTextures()
            }
        }

        // Passo 6: Overlays de Monitoramento (somente prévia quando habilitados!)
        if overlays.falseColorEnabled != 0 || overlays.zebrasEnabled != 0 || overlays.focusPeakingEnabled != 0 || overlays.clippingWarningEnabled != 0 || overlays.gamutWarningEnabled != 0 {
            let pso = try loader.computePipeline(named: "cpMonitoringOverlaysKernel")
            var ov = overlays
            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(currentIn, index: 0)
                enc.setTexture(currentOut, index: 1)
                enc.setBytes(&ov, length: MemoryLayout<CPScopeOverlayUniformsGPU>.stride, index: 0)
                dispatch2D(encoder: enc, pipeline: pso, width: w, height: h)
                enc.endEncoding()
                swapTextures()
            }
        }

        cmd.commit()
        cmd.waitUntilCompleted()

        // Devolve buffer intermediário não retornado ao pool
        let unused = (currentIn === texA) ? texB : texA
        pool.checkin(unused)
        return currentIn
    }

    public func computeScopes(for texture: MTLTexture) throws -> CPScopesTelemetryData {
        guard let device, let queue = commandQueue, let loader = shaderLoader else {
            throw NSError(domain: "com.camerapro.metal", code: -11, userInfo: nil)
        }
        let waveCount = 256 * 128
        let paradeCount = 3 * 256 * 128
        let vecCount = 128 * 128
        let histCount = 4 * 256
        guard let waveBuf = device.makeBuffer(length: waveCount * 4, options: .storageModeShared),
              let paradeBuf = device.makeBuffer(length: paradeCount * 4, options: .storageModeShared),
              let vecBuf = device.makeBuffer(length: vecCount * 4, options: .storageModeShared),
              let histBuf = device.makeBuffer(length: histCount * 4, options: .storageModeShared),
              let cmd = queue.makeCommandBuffer(),
              let enc = cmd.makeComputeCommandEncoder() else {
            throw NSError(domain: "com.camerapro.metal", code: -12, userInfo: nil)
        }
        memset(waveBuf.contents(), 0, waveCount * 4)
        memset(paradeBuf.contents(), 0, paradeCount * 4)
        memset(vecBuf.contents(), 0, vecCount * 4)
        memset(histBuf.contents(), 0, histCount * 4)

        let pso = try loader.computePipeline(named: "cpAnalyzeScopesCompute")
        enc.setComputePipelineState(pso)
        enc.setTexture(texture, index: 0)
        enc.setBuffer(waveBuf, offset: 0, index: 0)
        enc.setBuffer(paradeBuf, offset: 0, index: 1)
        enc.setBuffer(vecBuf, offset: 0, index: 2)
        enc.setBuffer(histBuf, offset: 0, index: 3)
        dispatch2D(encoder: enc, pipeline: pso, width: texture.width, height: texture.height)
        enc.endEncoding()
        cmd.commit()
        cmd.waitUntilCompleted()

        let hPtr = histBuf.contents().bindMemory(to: UInt32.self, capacity: histCount)
        let totalPx = max(Float(texture.width * texture.height), 1.0)
        func normHist(_ ch: Int) -> [Float] {
            var arr = (0..<256).map { Float(hPtr[ch * 256 + $0]) }
            let mx = max(arr.max() ?? 1.0, 1.0)
            for i in 0..<256 { arr[i] /= mx }
            return arr
        }
        var lumaSum: Float = 0
        var shadowClip: UInt32 = 0
        var hiClip: UInt32 = 0
        for b in 0..<256 {
            let c = hPtr[3 * 256 + b]
            lumaSum += Float(c) * (Float(b) / 255.0)
            if b <= 3 { shadowClip += c }
            if b >= 252 { hiClip += c }
        }

        // Downsample Waveform 64x32 & Vectorscope 32x32 para UI em 60fps
        let wPtr = waveBuf.contents().bindMemory(to: UInt32.self, capacity: waveCount)
        var waveDS = [Float](repeating: 0, count: 64 * 32)
        for y in 0..<32 {
            for x in 0..<64 {
                var sum: UInt32 = 0
                for sy in 0..<4 {
                    for sx in 0..<4 {
                        sum += wPtr[(y * 4 + sy) * 256 + (x * 4 + sx)]
                    }
                }
                waveDS[y * 64 + x] = min(Float(sum) / (totalPx * 0.015), 1.0)
            }
        }

        let vPtr = vecBuf.contents().bindMemory(to: UInt32.self, capacity: vecCount)
        var vecDS = [Float](repeating: 0, count: 32 * 32)
        for y in 0..<32 {
            for x in 0..<32 {
                var sum: UInt32 = 0
                for sy in 0..<4 {
                    for sx in 0..<4 {
                        sum += vPtr[(y * 4 + sy) * 128 + (x * 4 + sx)]
                    }
                }
                vecDS[y * 32 + x] = min(Float(sum) / (totalPx * 0.02), 1.0)
            }
        }

        return CPScopesTelemetryData(
            histogramR: normHist(0),
            histogramG: normHist(1),
            histogramB: normHist(2),
            histogramLuma: normHist(3),
            waveformDownsampled: waveDS,
            vectorscopeDownsampled: vecDS,
            averageLuma: lumaSum / totalPx,
            highlightClipFraction: Float(hiClip) / totalPx,
            shadowClipFraction: Float(shadowClip) / totalPx
        )
    }

    public func readRGBAFloat32(from texture: MTLTexture) -> [Float] {
        let w = texture.width, h = texture.height
        if texture.pixelFormat == .rgba32Float {
            var out = [Float](repeating: 0, count: w * h * 4)
            texture.getBytes(&out, bytesPerRow: w * 16, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            return out
        } else if texture.pixelFormat == .rgba16Float {
            var halfs = [UInt16](repeating: 0, count: w * h * 4)
            texture.getBytes(&halfs, bytesPerRow: w * 8, from: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0)
            return halfs.map { CPHalfFloatCodec.halfToFloat($0) }
        }
        return []
    }

    public func makeCGImage(from texture: MTLTexture) -> CGImage? {
        guard let ci = CIImage(mtlTexture: texture, options: [
            .colorSpace: CGColorSpace(name: CGColorSpace.extendedLinearSRGB) as Any
        ]) else { return nil }
        let flipped = ci.transformed(by: CGAffineTransform(scaleX: 1, y: -1).translatedBy(x: 0, y: -CGFloat(texture.height)))
        return ciContext.createCGImage(flipped, from: CGRect(x: 0, y: 0, width: texture.width, height: texture.height))
    }

    public func dispatch2D(encoder: MTLComputeCommandEncoder, pipeline: MTLComputePipelineState, width: Int, height: Int) {
        let tw = min(16, max(pipeline.threadExecutionWidth, 1))
        let th = min(16, max(pipeline.maxTotalThreadsPerThreadgroup / tw, 1))
        let tg = MTLSize(width: tw, height: th, depth: 1)
        let grid = MTLSize(width: width, height: height, depth: 1)
        encoder.dispatchThreads(grid, threadsPerThreadgroup: tg)
    }

    private func make1DCurvesTexture(from params: CPColorLabParameters, device: MTLDevice) -> MTLTexture? {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba16Float, width: 256, height: 1, mipmapped: false)
        desc.usage = [.shaderRead]
        desc.storageMode = .shared
        guard let tex = device.makeTexture(descriptor: desc) else { return nil }

        func evalCurve(_ pts: [[Float]], x: Float) -> Float {
            guard pts.count >= 2 else { return x }
            let sorted = pts.sorted { ($0.first ?? 0) < ($1.first ?? 0) }
            if x <= (sorted.first?[0] ?? 0) { return sorted.first?[1] ?? x }
            if x >= (sorted.last?[0] ?? 1) { return sorted.last?[1] ?? x }
            for i in 0..<(sorted.count - 1) {
                let x0 = sorted[i][0], y0 = sorted[i][1]
                let x1 = sorted[i + 1][0], y1 = sorted[i + 1][1]
                if x >= x0 && x <= x1 {
                    let t = (x - x0) / max(x1 - x0, 1e-5)
                    return y0 + (y1 - y0) * t
                }
            }
            return x
        }

        var halfs = [UInt16](repeating: CPHalfFloatCodec.floatToHalf(1.0), count: 256 * 4)
        for i in 0..<256 {
            let x = Float(i) / 255.0
            let m = evalCurve(params.curveMasterPoints, x: x)
            halfs[i * 4 + 0] = CPHalfFloatCodec.floatToHalf(evalCurve(params.curveRedPoints, x: m))
            halfs[i * 4 + 1] = CPHalfFloatCodec.floatToHalf(evalCurve(params.curveGreenPoints, x: m))
            halfs[i * 4 + 2] = CPHalfFloatCodec.floatToHalf(evalCurve(params.curveBluePoints, x: m))
        }
        halfs.withUnsafeBytes {
            tex.replace(region: MTLRegionMake2D(0, 0, 256, 1), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: 256 * 8)
        }
        return tex
    }

    private static func profileCode(_ profile: CPColorProfile) -> Int32 {
        switch profile {
        case .appleLog: return 0
        case .appleLog2: return 1
        case .cpLog10: return 2
        case .cpLog8: return 3
        case .cpFlat: return 4
        case .panasonicVLog, .panasonicVGamut: return 5
        case .sonySLog3, .sonySLog2, .sonySLog: return 6
        case .hlg: return 7
        case .pq: return 8
        case .aces: return 9
        case .linearACEScg: return 10
        default: return 11
        }
    }

    private static func makeColorLabUniforms(from p: CPColorLabParameters, splitX: Float) -> CPColorLabUniformsGPU {
        var u = CPColorLabUniformsGPU()
        u.exposureEV = p.exposureEV
        u.contrast = p.contrast
        u.saturation = p.saturation
        u.vibrance = p.vibrance
        u.temperatureKelvin = p.temperatureKelvin
        u.tint = p.tint
        u.shadows = p.shadows
        u.highlights = p.highlights
        u.whites = p.whites
        u.blacks = p.blacks
        if p.liftRGB.count >= 3 { u.liftRGB = SIMD3<Float>(p.liftRGB[0], p.liftRGB[1], p.liftRGB[2]) }
        if p.gammaRGB.count >= 3 { u.gammaRGB = SIMD3<Float>(p.gammaRGB[0], p.gammaRGB[1], p.gammaRGB[2]) }
        if p.gainRGB.count >= 3 { u.gainRGB = SIMD3<Float>(p.gainRGB[0], p.gainRGB[1], p.gainRGB[2]) }
        if p.offsetRGB.count >= 3 { u.offsetRGB = SIMD3<Float>(p.offsetRGB[0], p.offsetRGB[1], p.offsetRGB[2]) }
        u.splitShadowHue = p.splitToneShadowHue
        u.splitShadowSat = p.splitToneShadowSat
        u.splitHighlightHue = p.splitToneHighlightHue
        u.splitHighlightSat = p.splitToneHighlightSat
        u.splitBalance = p.splitToneBalance
        u.skinWarmth = p.skinToneWarmth
        u.sharpness = p.sharpness
        u.clarity = p.clarity
        u.textureAmount = p.texture
        u.dehaze = p.dehaze
        if p.blackPedestalRGB.count >= 3 { u.blackPedestal = SIMD3<Float>(p.blackPedestalRGB[0], p.blackPedestalRGB[1], p.blackPedestalRGB[2]) }
        if p.channelMixerMatrix.count >= 9 {
            u.channelMixR = SIMD3<Float>(p.channelMixerMatrix[0], p.channelMixerMatrix[1], p.channelMixerMatrix[2])
            u.channelMixG = SIMD3<Float>(p.channelMixerMatrix[3], p.channelMixerMatrix[4], p.channelMixerMatrix[5])
            u.channelMixB = SIMD3<Float>(p.channelMixerMatrix[6], p.channelMixerMatrix[7], p.channelMixerMatrix[8])
        }
        u.beforeAfterSplitX = splitX
        u.useACESODT = p.useACESTransform ? 1 : 0
        if p.hslHue8.count == 8 {
            u.hslHue = (p.hslHue8[0], p.hslHue8[1], p.hslHue8[2], p.hslHue8[3], p.hslHue8[4], p.hslHue8[5], p.hslHue8[6], p.hslHue8[7])
            u.hslSat = (p.hslSat8[0], p.hslSat8[1], p.hslSat8[2], p.hslSat8[3], p.hslSat8[4], p.hslSat8[5], p.hslSat8[6], p.hslSat8[7])
            u.hslLum = (p.hslLum8[0], p.hslLum8[1], p.hslLum8[2], p.hslLum8[3], p.hslLum8[4], p.hslLum8[5], p.hslLum8[6], p.hslLum8[7])
        }
        return u
    }

    private static func makeFilmUniforms(
        grain: CPFilmGrainParameters,
        colorLab: CPColorLabParameters,
        effects: [CPAppliedEffectInstance],
        timeSeconds: Float,
        frameIndex: UInt32
    ) -> CPCineFilmUniformsGPU {
        var u = CPCineFilmUniformsGPU()
        u.grainIntensity = grain.enabled ? grain.intensity : 0
        u.grainSize = grain.size
        u.grainLumaResp = grain.luminanceResponse
        u.grainChroma = grain.chromaVariation
        u.vignetteAmount = colorLab.vignetteAmount
        u.vignetteMidpoint = colorLab.vignetteMidpoint
        u.timeSeconds = timeSeconds
        u.frameIndex = frameIndex

        for fx in effects where fx.isEnabled {
            let v = Float(fx.parameterValues["intensity"] ?? 0.5)
            switch fx.effectID {
            case "cine_bloom": u.bloomIntensity = max(u.bloomIntensity, v)
            case "cine_glow": u.glowIntensity = max(u.glowIntensity, v)
            case "cine_deep_glow": u.deepGlowIntensity = max(u.deepGlowIntensity, v)
            case "cine_black_mist": u.blackMist = max(u.blackMist, v)
            case "cine_diffusion": u.diffusion = max(u.diffusion, v)
            case "cine_soft_focus": u.softFocus = max(u.softFocus, v)
            case "cine_film_fade": u.filmFade = max(u.filmFade, v)
            case "cine_film_dust": u.filmDust = max(u.filmDust, v)
            case "cine_film_scratches": u.filmScratches = max(u.filmScratches, v)
            case "cine_film_burn": u.filmBurn = max(u.filmBurn, v)
            case "cine_light_leaks": u.lightLeaks = max(u.lightLeaks, v)
            case "cine_gate_weave": u.gateWeave = max(u.gateWeave, v)
            case "cine_film_flicker": u.filmFlicker = max(u.filmFlicker, v)
            case "cine_chromatic_aberration": u.chromaticAberration = max(u.chromaticAberration, v)
            case "cine_lens_flare": u.lensFlare = max(u.lensFlare, v)
            case "cine_motion_blur": u.motionBlur = max(u.motionBlur, v)
            case "cine_lens_blur": u.lensBlur = max(u.lensBlur, v)
            case "cine_tonal_compression": u.tonalCompression = max(u.tonalCompression, v)
            case "cine_analog_vhs": u.vhsAnalog = max(u.vhsAnalog, v)
            case "cine_film_grain": u.grainIntensity = max(u.grainIntensity, v)
            case "cine_vignette": u.vignetteAmount = max(u.vignetteAmount, v)
            default: break
            }
        }
        return u
    }
}
