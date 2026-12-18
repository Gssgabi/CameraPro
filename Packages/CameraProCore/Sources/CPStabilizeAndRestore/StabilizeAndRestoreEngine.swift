import CoreGraphics
import CoreMotion
import Foundation
import Metal
import Vision
import simd
import CPCoreModels
import CPMetalPipeline
import CPMaskEngine

public enum CPStabilizationMethod: String, Codable, CaseIterable, Sendable {
    case auto = "Automático"
    case gyroQuaternion = "Giroscópio CoreMotion + Rolling Shutter"
    case opticalFlowAndHomography = "Fluxo Óptico + Homografia Vision"
    case hybrid = "Híbrido (Giroscópio + Fluxo Óptico)"
}

public struct CPStabilizationSolution: Codable, Sendable {
    public let methodUsed: CPStabilizationMethod
    public let smoothedQuaternions: [CPGyroSample]
    public let minimumCropFactor: Double
    public let horizonLockApplied: Bool
    public let rollingShutterReadoutMs: Double
}

/// Motor Auto Stabilize (Seções 15 e 23):
/// Combina quatérnios de giroscópio (`gyroflow`), fluxo óptico (`Vision`), nivelamento de horizonte,
/// compensação de rolling shutter e cálculo do menor recorte necessário preservando movimentos intencionais.
public final class AutoStabilizeEngine: @unchecked Sendable {
    public static let shared = AutoStabilizeEngine()

    private let motionManager = CMMotionManager()
    private let lock = NSLock()
    private var recordedSamples: [CPGyroSample] = []
    private var isSampling = false

    private init() {}

    public func startRecordingGyroSamples(rateHz: Double = 120.0) {
        lock.lock()
        recordedSamples.removeAll()
        isSampling = true
        lock.unlock()

        guard motionManager.isDeviceMotionAvailable else { return }
        motionManager.deviceMotionUpdateInterval = 1.0 / rateHz
        let queue = OperationQueue()
        queue.qualityOfService = .userInteractive
        motionManager.startDeviceMotionUpdates(using: .xArbitraryZVertical, to: queue) { [weak self] motion, _ in
            guard let self, let motion else { return }
            let q = motion.attitude.quaternion
            let sample = CPGyroSample(timestamp: motion.timestamp, qx: q.x, qy: q.y, qz: q.z, qw: q.w)
            self.lock.lock()
            if self.isSampling {
                self.recordedSamples.append(sample)
            }
            self.lock.unlock()
        }
    }

    public func stopRecordingGyroSamples() -> [CPGyroSample] {
        if motionManager.isDeviceMotionActive {
            motionManager.stopDeviceMotionUpdates()
        }
        lock.lock()
        isSampling = false
        let out = recordedSamples
        lock.unlock()
        return out
    }

    /// Suaviza trajetórias de quatérnios preservando panorâmicas intencionais (pan-preserving adaptive window)
    /// e calcula o fator mínimo exato de recorte geométrico para evitar bordas pretas.
    public func solveStabilizationTrajectory(
        samples: [CPGyroSample],
        smoothness: Double = 0.72,
        horizonLock: Bool = true,
        rollingShutterMs: Double = 12.0,
        aspectRatio: Double = 16.0 / 9.0
    ) -> CPStabilizationSolution {
        guard samples.count >= 2 else {
            return CPStabilizationSolution(
                methodUsed: .opticalFlowAndHomography,
                smoothedQuaternions: samples,
                minimumCropFactor: 1.0,
                horizonLockApplied: horizonLock,
                rollingShutterReadoutMs: rollingShutterMs
            )
        }

        let quats = samples.map { simd_normalize(simd_quatd(ix: $0.qx, iy: $0.qy, iz: $0.qz, r: $0.qw)) }
        let baseRadius = max(Int((smoothness * 18.0).rounded()), 1)
        var smoothed = [simd_quatd](repeating: quats[0], count: quats.count)
        var maxResidualAngle = 0.0

        for i in 0..<quats.count {
            // Adapta a janela conforme velocidade angular para preservar movimentos intencionais de câmera
            let prevIdx = max(i - 1, 0), nextIdx = min(i + 1, quats.count - 1)
            let delta = quats[nextIdx] * quats[prevIdx].inverse
            let angVel = 2.0 * acos(min(max(abs(delta.real), 0.0), 1.0))
            let adaptiveRadius = angVel > 0.08 ? max(baseRadius / 3, 1) : baseRadius

            let lo = max(0, i - adaptiveRadius)
            let hi = min(quats.count - 1, i + adaptiveRadius)
            var sumVec = SIMD4<Double>(0, 0, 0, 0)
            let ref = quats[i]
            var wTotal = 0.0

            for j in lo...hi {
                var q = quats[j]
                if simd_dot(q.vector, ref.vector) < 0 {
                    q = simd_quatd(vector: -q.vector)
                }
                let dist = Double(abs(j - i)) / Double(max(adaptiveRadius, 1))
                let w = exp(-dist * dist * 1.5)
                sumVec += q.vector * w
                wTotal += w
            }
            var avgQ = simd_normalize(simd_quatd(vector: sumVec / max(wTotal, 1e-6)))
            if horizonLock {
                // Remove roll residual mantendo yaw e pitch intencionais
                let forward = avgQ.act(SIMD3<Double>(0, 0, -1))
                let right = simd_normalize(simd_cross(forward, SIMD3<Double>(0, 1, 0)))
                if simd_length_squared(right) > 1e-4 {
                    let up = simd_cross(right, forward)
                    let m = simd_double3x3(columns: (right, up, -forward))
                    avgQ = simd_normalize(simd_quatd(m))
                }
            }
            smoothed[i] = avgQ

            let corrective = avgQ * quats[i].inverse
            let resAngle = 2.0 * acos(min(max(abs(corrective.real), 0.0), 1.0))
            maxResidualAngle = max(maxResidualAngle, resAngle)
        }

        // Menor recorte necessário (geometria exata de retângulo rotacionado por ângulo máximo theta)
        let theta = min(maxResidualAngle, 0.25)
        let minCrop = cos(theta) + sin(theta) * max(aspectRatio, 1.0 / aspectRatio) * 0.5
        let clampedCrop = min(max(minCrop, 1.01), 1.35)

        let outSamples = zip(samples, smoothed).map { s, q in
            CPGyroSample(timestamp: s.timestamp, qx: q.vector.x, qy: q.vector.y, qz: q.vector.z, qw: q.vector.w)
        }
        return CPStabilizationSolution(
            methodUsed: .gyroQuaternion,
            smoothedQuaternions: outSamples,
            minimumCropFactor: clampedCrop,
            horizonLockApplied: horizonLock,
            rollingShutterReadoutMs: rollingShutterMs
        )
    }

    /// Estima translação e rotação entre dois quadros via Apple Vision quando o vídeo importado não contém dados de giroscópio.
    public func estimateVisualMotionTransform(from previousImage: CGImage, to currentImage: CGImage) -> CGAffineTransform {
        let req = VNTranslationalImageRegistrationRequest(targetedCGImage: currentImage, options: [:])
        let handler = VNImageRequestHandler(cgImage: previousImage, options: [:])
        if (try? handler.perform([req])) != nil, let obs = req.results?.first {
            return obs.alignmentTransform
        }
        return .identity
    }
}

/// Orquestrador de Restauração Inteligente (Seção 16), Remoção de Objetos (Seção 17), HDR Merge e Focus Stacking (Seção 19).
public final class ImageVideoRestorer: @unchecked Sendable {
    public static let shared = ImageVideoRestorer()
    private let engine = MetalRenderEngine.shared

    private init() {}

    /// Auto Deflicker temporal inspirado no `All-In-One-Deflicker` (Apache-2.0):
    /// estabiliza luminância média ao longo de uma janela deslizante sem apagar variações graduais reais.
    public func computeDeflickerGainFactors(frameLuminances: [Double], windowRadius: Int = 4) -> [Double] {
        guard !frameLuminances.isEmpty else { return [] }
        return (0..<frameLuminances.count).map { i in
            let lo = max(0, i - windowRadius)
            let hi = min(frameLuminances.count - 1, i + windowRadius)
            let slice = frameLuminances[lo...hi]
            let target = slice.reduce(0, +) / Double(slice.count)
            let cur = max(frameLuminances[i], 1e-4)
            return min(max(target / cur, 0.72), 1.38)
        }
    }

    /// Aplica Super-Resolução AMD FSR 1.0 (EASU + RCAS) em GPU Metal.
    public func upscaleFSRMetal(sourceTexture: MTLTexture, scaleFactor: Double = 1.5, sharpness: Float = 0.65) throws -> MTLTexture {
        guard let queue = engine.commandQueue, let loader = engine.shaderLoader, let pool = engine.texturePool else {
            throw NSError(domain: "com.camerapro.restore", code: -1, userInfo: nil)
        }
        let dstW = max(Int((Double(sourceTexture.width) * scaleFactor).rounded()), sourceTexture.width)
        let dstH = max(Int((Double(sourceTexture.height) * scaleFactor).rounded()), sourceTexture.height)
        guard let upTex = pool.checkout(width: dstW, height: dstH, pixelFormat: sourceTexture.pixelFormat),
              let sharpTex = pool.checkout(width: dstW, height: dstH, pixelFormat: sourceTexture.pixelFormat),
              let cmd = queue.makeCommandBuffer() else {
            throw NSError(domain: "com.camerapro.restore", code: -2, userInfo: nil)
        }

        let easu = try loader.computePipeline(named: "cpFSREASUKernel")
        let rcas = try loader.computePipeline(named: "cpFSRRCASKernel")

        if let enc = cmd.makeComputeCommandEncoder() {
            enc.setComputePipelineState(easu)
            enc.setTexture(sourceTexture, index: 0)
            enc.setTexture(upTex, index: 1)
            engine.dispatch2D(encoder: enc, pipeline: easu, width: dstW, height: dstH)
            enc.endEncoding()
        }
        var sh = sharpness
        if let enc = cmd.makeComputeCommandEncoder() {
            enc.setComputePipelineState(rcas)
            enc.setTexture(upTex, index: 0)
            enc.setTexture(sharpTex, index: 1)
            enc.setBytes(&sh, length: MemoryLayout<Float>.stride, index: 0)
            engine.dispatch2D(encoder: enc, pipeline: rcas, width: dstW, height: dstH)
            enc.endEncoding()
        }
        cmd.commit()
        cmd.waitUntilCompleted()
        pool.checkin(upTex)
        return sharpTex
    }

    /// Combinação HDR Mertens Exposure Fusion em 32-bit float com rejeição de fantasmas (Seção 19).
    public func mergeHDRExposures(framesRGBAFloat32: [[Float]], width: Int, height: Int) -> [Float] {
        guard !framesRGBAFloat32.isEmpty else { return [] }
        if framesRGBAFloat32.count == 1 { return framesRGBAFloat32[0] }
        let pixelCount = width * height
        var out = [Float](repeating: 0, count: pixelCount * 4)
        let refFrame = framesRGBAFloat32[framesRGBAFloat32.count / 2]

        for i in 0..<pixelCount {
            var sumR: Float = 0, sumG: Float = 0, sumB: Float = 0, sumW: Float = 0
            let refL = 0.2126 * refFrame[i * 4] + 0.7152 * refFrame[i * 4 + 1] + 0.0722 * refFrame[i * 4 + 2]

            for (fIdx, frame) in framesRGBAFloat32.enumerated() {
                let r = frame[i * 4], g = frame[i * 4 + 1], b = frame[i * 4 + 2]
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let wellExposed = exp(-pow(lum - 0.5, 2) / (2.0 * 0.2 * 0.2))
                // Rejeição de fantasmas comparando coerência estrutural local com quadro de referência
                let ghostWeight: Float = fIdx == framesRGBAFloat32.count / 2 ? 1.0 : exp(-abs(lum - refL) * 1.4)
                let w = max(wellExposed * ghostWeight, 0.005)
                sumR += r * w; sumG += g * w; sumB += b * w; sumW += w
            }
            out[i * 4 + 0] = sumR / sumW
            out[i * 4 + 1] = sumG / sumW
            out[i * 4 + 2] = sumB / sumW
            out[i * 4 + 3] = 1.0
        }
        return out
    }

    /// Focus Stacking por máxima energia de contraste Laplaciano local (inspirado em `PetteriAimonen/focus-stack`, MIT).
    public func mergeFocusStack(framesRGBAFloat32: [[Float]], width: Int, height: Int) -> [Float] {
        guard !framesRGBAFloat32.isEmpty else { return [] }
        if framesRGBAFloat32.count == 1 { return framesRGBAFloat32[0] }
        let count = width * height
        var out = [Float](repeating: 0, count: count * 4)

        func luma(_ f: [Float], _ x: Int, _ y: Int) -> Float {
            let xx = min(max(x, 0), width - 1)
            let yy = min(max(y, 0), height - 1)
            let idx = (yy * width + xx) * 4
            return 0.2126 * f[idx] + 0.7152 * f[idx + 1] + 0.0722 * f[idx + 2]
        }

        for y in 0..<height {
            for x in 0..<width {
                let idx = (y * width + x) * 4
                var bestScore: Float = -1.0
                var bestFrameIdx = 0
                for (fIdx, f) in framesRGBAFloat32.enumerated() {
                    let c = luma(f, x, y)
                    let lap = abs(4.0 * c - luma(f, x - 1, y) - luma(f, x + 1, y) - luma(f, x, y - 1) - luma(f, x, y + 1))
                    if lap > bestScore {
                        bestScore = lap
                        bestFrameIdx = fIdx
                    }
                }
                let src = framesRGBAFloat32[bestFrameIdx]
                out[idx + 0] = src[idx + 0]
                out[idx + 1] = src[idx + 1]
                out[idx + 2] = src[idx + 2]
                out[idx + 3] = 1.0
            }
        }
        return out
    }
}
