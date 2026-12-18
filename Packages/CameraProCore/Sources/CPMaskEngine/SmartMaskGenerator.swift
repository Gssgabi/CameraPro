import AVFoundation
import CoreImage
import Foundation
import Metal
import Vision
import simd
import CPCoreModels
import CPMetalPipeline

public enum CPMaskKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case person = "Pessoas"
    case background = "Fundo"
    case sky = "Céu"
    case subjectObject = "Objeto / Sujeito"
    case face = "Rosto"
    case skin = "Pele (Protegida)"
    case depth = "Profundidade"
    case colorRange = "Faixa de Cor"
    case luminanceRange = "Luminosidade"
    case radial = "Gradiente Radial"
    case linear = "Gradiente Linear"
    case brush = "Pincel Livre"

    public var id: String { rawValue }
}

public enum CPMaskBooleanOperation: String, Codable, CaseIterable, Sendable {
    case replace = "Substituir"
    case add = "Adicionar (+)"
    case subtract = "Subtrair (-)"
    case intersect = "Intersecção (∩)"
}

public struct CPMaskParameters: Codable, Equatable, Sendable {
    public var kind: CPMaskKind
    public var booleanOperation: CPMaskBooleanOperation = .replace
    public var isInverted: Bool = false
    public var feather: Float = 0.15
    public var intensity: Float = 1.0
    public var temporalSmoothing: Float = 0.75
    public var center: SIMD2<Float> = SIMD2<Float>(0.5, 0.5)
    public var radii: SIMD2<Float> = SIMD2<Float>(0.35, 0.35)
    public var angleRadians: Float = 0.0
    public var targetColorRGB: SIMD3<Float> = SIMD3<Float>(0.2, 0.5, 0.9)
    public var colorTolerance: Float = 0.25
    public var lumaMin: Float = 0.0
    public var lumaMax: Float = 0.4
    public var depthRangeMin: Float = 0.0
    public var depthRangeMax: Float = 0.6
    public var brushStrokes: [SIMD3<Float>] = [] // x, y, radius

    public init(kind: CPMaskKind) {
        self.kind = kind
    }
}

public final class SmartMaskGenerator: @unchecked Sendable {
    public static let shared = SmartMaskGenerator()

    private let engine = MetalRenderEngine.shared
    private var previousTemporalMasks: [UUID: [Float]] = [:]
    private let lock = NSLock()

    private init() {}

    /// Interpola keyframes de máscara no instante `timeSeconds` (Seção 13).
    public static func interpolateKeyframes(_ keyframes: [CPMaskKeyframeRecord], at timeSeconds: Double) -> CPMaskKeyframeRecord? {
        guard !keyframes.isEmpty else { return nil }
        let sorted = keyframes.sorted { $0.timeSeconds < $1.timeSeconds }
        if timeSeconds <= sorted.first!.timeSeconds { return sorted.first! }
        if timeSeconds >= sorted.last!.timeSeconds { return sorted.last! }

        for i in 0..<(sorted.count - 1) {
            let a = sorted[i]
            let b = sorted[i + 1]
            if timeSeconds >= a.timeSeconds && timeSeconds <= b.timeSeconds {
                let dt = max(b.timeSeconds - a.timeSeconds, 1e-6)
                let t = Float((timeSeconds - a.timeSeconds) / dt)
                return CPMaskKeyframeRecord(
                    timeSeconds: timeSeconds,
                    centerX: a.centerX + (b.centerX - a.centerX) * t,
                    centerY: a.centerY + (b.centerY - a.centerY) * t,
                    radiusX: a.radiusX + (b.radiusX - a.radiusX) * t,
                    radiusY: a.radiusY + (b.radiusY - a.radiusY) * t,
                    angleRadians: a.angleRadians + (b.angleRadians - a.angleRadians) * t,
                    opacity: a.opacity + (b.opacity - a.opacity) * t
                )
            }
        }
        return sorted.last
    }

    /// Combina duas máscaras escalares [0..1] com inversão, adição, subtração, intersecção, intensidade e suavização de borda (feather).
    public static func combineMasks(
        base: [Float],
        incoming: [Float],
        operation: CPMaskBooleanOperation,
        invertIncoming: Bool,
        intensity: Float,
        temporalPrevious: [Float]? = nil,
        temporalSmoothing: Float = 0.0
    ) -> [Float] {
        let count = min(base.count, incoming.count)
        var out = [Float](repeating: 0, count: count)
        let k = min(max(intensity, 0), 1)
        let alphaTemporal = min(max(temporalSmoothing, 0), 0.95)

        for i in 0..<count {
            var m = min(max(incoming[i], 0), 1)
            if invertIncoming { m = 1.0 - m }
            m *= k

            let combined: Float
            switch operation {
            case .replace: combined = m
            case .add: combined = min(max(base[i] + m, 0), 1)
            case .subtract: combined = min(max(base[i] - m, 0), 1)
            case .intersect: combined = min(base[i], m)
            }

            if let prev = temporalPrevious, i < prev.count, alphaTemporal > 0.001 {
                out[i] = prev[i] * alphaTemporal + combined * (1.0 - alphaTemporal)
            } else {
                out[i] = combined
            }
        }
        return out
    }

    /// Gera máscara escalar (largura x altura) usando Apple Vision nativo (Pessoa, Fundo, Sujeito, Rosto/Pele) ou classificador geométrico/espectral (Céu, Profundidade, Cor, Luminância, Radial, Linear, Pincel).
    public func generateMaskBuffer(
        for image: CGImage,
        parameters: CPMaskParameters,
        width: Int = 128,
        height: Int = 128,
        depthDisparityMap: [Float]? = nil,
        maskID: UUID? = nil
    ) -> [Float] {
        let count = width * height
        var raw = [Float](repeating: 0, count: count)

        switch parameters.kind {
        case .person, .background:
            raw = runPersonSegmentationVision(cgImage: image, width: width, height: height)
            if parameters.kind == .background {
                raw = raw.map { 1.0 - $0 }
            }
        case .subjectObject:
            raw = runForegroundInstanceVision(cgImage: image, width: width, height: height)
        case .face, .skin:
            let person = runPersonSegmentationVision(cgImage: image, width: width, height: height)
            let face = runFaceOvalVision(cgImage: image, width: width, height: height)
            if parameters.kind == .face {
                raw = face
            } else {
                let skinColors = computeSkinLocusMask(cgImage: image, width: width, height: height)
                for i in 0..<count {
                    raw[i] = max(face[i], min(person[i], skinColors[i]))
                }
            }
        case .sky:
            raw = computeSkyProbabilityMask(cgImage: image, width: width, height: height)
        case .depth:
            if let depthDisparityMap, depthDisparityMap.count == count {
                for i in 0..<count {
                    let d = depthDisparityMap[i]
                    raw[i] = (d >= parameters.depthRangeMin && d <= parameters.depthRangeMax) ? 1.0 : 0.0
                }
            } else {
                // Estimativa computacional combinando saliência de primeiro plano e gradiente vertical
                let fg = runForegroundInstanceVision(cgImage: image, width: width, height: height)
                for y in 0..<height {
                    let vWeight = Float(y) / Float(max(height - 1, 1))
                    for x in 0..<width {
                        let idx = y * width + x
                        let estDepth = min(max(fg[idx] * 0.75 + vWeight * 0.25, 0), 1)
                        raw[idx] = (estDepth >= parameters.depthRangeMin && estDepth <= parameters.depthRangeMax) ? 1.0 : 0.0
                    }
                }
            }
        case .radial:
            let ca = cos(-parameters.angleRadians), sa = sin(-parameters.angleRadians)
            let fth = max(parameters.feather, 0.01)
            for y in 0..<height {
                let uy = (Float(y) + 0.5) / Float(height) - parameters.center.y
                for x in 0..<width {
                    let ux = (Float(x) + 0.5) / Float(width) - parameters.center.x
                    let rx = (ux * ca - uy * sa) / max(parameters.radii.x, 0.01)
                    let ry = (ux * sa + uy * ca) / max(parameters.radii.y, 0.01)
                    let d = sqrt(rx * rx + ry * ry)
                    let t = min(max((d - (1.0 - fth)) / (2.0 * fth), 0), 1)
                    raw[y * width + x] = 1.0 - (t * t * (3.0 - 2.0 * t))
                }
            }
        case .linear:
            let fth = max(parameters.feather, 0.01)
            for y in 0..<height {
                let uy = (Float(y) + 0.5) / Float(height) - parameters.center.y
                for x in 0..<width {
                    let ux = (Float(x) + 0.5) / Float(width) - parameters.center.x
                    let proj = ux * cos(parameters.angleRadians) + uy * sin(parameters.angleRadians)
                    let t = min(max((proj + fth) / (2.0 * fth), 0), 1)
                    raw[y * width + x] = t * t * (3.0 - 2.0 * t)
                }
            }
        case .colorRange:
            let rgb = downsampleRGBA(cgImage: image, width: width, height: height)
            let tol = max(parameters.colorTolerance, 0.02)
            for i in 0..<count {
                let p = SIMD3<Float>(rgb[i * 4], rgb[i * 4 + 1], rgb[i * 4 + 2])
                let dist = length(p - parameters.targetColorRGB)
                let t = min(max((dist - tol * 0.5) / (tol + max(parameters.feather, 0.02)), 0), 1)
                raw[i] = 1.0 - t
            }
        case .luminanceRange:
            let rgb = downsampleRGBA(cgImage: image, width: width, height: height)
            let fth = max(parameters.feather * 0.25, 0.01)
            for i in 0..<count {
                let lum = 0.2126 * rgb[i * 4] + 0.7152 * rgb[i * 4 + 1] + 0.0722 * rgb[i * 4 + 2]
                let lo = min(max((lum - (parameters.lumaMin - fth)) / (2 * fth), 0), 1)
                let hi = 1.0 - min(max((lum - (parameters.lumaMax - fth)) / (2 * fth), 0), 1)
                raw[i] = lo * hi
            }
        case .brush:
            for stroke in parameters.brushStrokes {
                let rad = max(stroke.z, 0.01)
                for y in 0..<height {
                    let uy = (Float(y) + 0.5) / Float(height)
                    for x in 0..<width {
                        let ux = (Float(x) + 0.5) / Float(width)
                        let d = hypot(ux - stroke.x, uy - stroke.y)
                        if d < rad {
                            let falloff = 1.0 - min(max((d / rad - (1.0 - parameters.feather)) / max(parameters.feather, 0.05), 0), 1)
                            raw[y * width + x] = max(raw[y * width + x], falloff)
                        }
                    }
                }
            }
        }

        // Feather espacial suave + Suavização temporal opcional
        if parameters.feather > 0.02 && (parameters.kind == .person || parameters.kind == .background || parameters.kind == .sky || parameters.kind == .subjectObject || parameters.kind == .face || parameters.kind == .skin) {
            raw = boxFeather(raw, width: width, height: height, passes: 2)
        }

        let prev: [Float]?
        if let maskID {
            lock.lock()
            prev = previousTemporalMasks[maskID]
            lock.unlock()
        } else {
            prev = nil
        }

        let finalMask = Self.combineMasks(
            base: [Float](repeating: 0, count: count),
            incoming: raw,
            operation: .replace,
            invertIncoming: parameters.isInverted,
            intensity: parameters.intensity,
            temporalPrevious: prev,
            temporalSmoothing: parameters.temporalSmoothing
        )

        if let maskID {
            lock.lock()
            previousTemporalMasks[maskID] = finalMask
            lock.unlock()
        }
        return finalMask
    }

    private func runPersonSegmentationVision(cgImage: CGImage, width: Int, height: Int) -> [Float] {
        let req = VNGeneratePersonSegmentationRequest()
        req.qualityLevel = .balanced
        req.outputPixelFormat = kCVPixelFormatType_OneComponent8
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([req])) != nil,
              let obs = req.results?.first else {
            return [Float](repeating: 0, count: width * height)
        }
        return resampleOneComponent8PixelBuffer(obs.pixelBuffer, width: width, height: height)
    }

    private func runForegroundInstanceVision(cgImage: CGImage, width: Int, height: Int) -> [Float] {
        if #available(iOS 17.0, *) {
            let req = VNGenerateForegroundInstanceMaskRequest()
            let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
            if (try? handler.perform([req])) != nil, let obs = req.results?.first, !obs.allInstances.isEmpty {
                if let pb = try? obs.generateScaledMaskForImage(forInstances: obs.allInstances, from: handler) {
                    return resampleOneComponent8PixelBuffer(pb, width: width, height: height)
                }
            }
        }
        return runPersonSegmentationVision(cgImage: cgImage, width: width, height: height)
    }

    private func runFaceOvalVision(cgImage: CGImage, width: Int, height: Int) -> [Float] {
        let req = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        var mask = [Float](repeating: 0, count: width * height)
        guard (try? handler.perform([req])) != nil, let faces = req.results else { return mask }
        for face in faces {
            let bb = face.boundingBox
            let cx = Float(bb.midX)
            let cy = 1.0 - Float(bb.midY)
            let rx = max(Float(bb.width) * 0.45, 0.02)
            let ry = max(Float(bb.height) * 0.52, 0.02)
            for y in 0..<height {
                let uy = (Float(y) + 0.5) / Float(height)
                for x in 0..<width {
                    let ux = (Float(x) + 0.5) / Float(width)
                    let d = hypot((ux - cx) / rx, (uy - cy) / ry)
                    if d < 1.0 {
                        mask[y * width + x] = max(mask[y * width + x], 1.0 - pow(d, 2.2))
                    }
                }
            }
        }
        return mask
    }

    private func computeSkinLocusMask(cgImage: CGImage, width: Int, height: Int) -> [Float] {
        let rgba = downsampleRGBA(cgImage: cgImage, width: width, height: height)
        var out = [Float](repeating: 0, count: width * height)
        for i in 0..<(width * height) {
            let r = rgba[i * 4], g = rgba[i * 4 + 1], b = rgba[i * 4 + 2]
            let cb = 0.5 - 0.168736 * r - 0.331264 * g + 0.5 * b
            let cr = 0.5 + 0.5 * r - 0.418688 * g - 0.081312 * b
            let inSkin = (cb >= 0.30 && cb <= 0.51) && (cr >= 0.52 && cr <= 0.69) && (r > g * 0.98)
            out[i] = inSkin ? 1.0 : 0.0
        }
        return out
    }

    private func computeSkyProbabilityMask(cgImage: CGImage, width: Int, height: Int) -> [Float] {
        let rgba = downsampleRGBA(cgImage: cgImage, width: width, height: height)
        var out = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let verticalPrior = max(1.0 - Float(y) / (Float(height) * 0.72), 0.0)
            for x in 0..<width {
                let i = y * width + x
                let r = rgba[i * 4], g = rgba[i * 4 + 1], b = rgba[i * 4 + 2]
                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let skyBlue = max(b - r * 0.85, 0.0) * 2.5
                let brightOvercast = smoothstep(0.55, 0.92, lum) * (1.0 - min(abs(r - b) * 4.0, 1.0))
                out[i] = min(max(verticalPrior * max(skyBlue, brightOvercast), 0), 1)
            }
        }
        return out
    }

    private func smoothstep(_ edge0: Float, _ edge1: Float, _ x: Float) -> Float {
        let t = min(max((x - edge0) / max(edge1 - edge0, 1e-5), 0), 1)
        return t * t * (3.0 - 2.0 * t)
    }

    private func downsampleRGBA(cgImage: CGImage, width: Int, height: Int) -> [Float] {
        var floats = [Float](repeating: 0, count: width * height * 4)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &floats,
                width: width,
                height: height,
                bitsPerComponent: 32,
                bytesPerRow: width * 16,
                space: cs,
                bitmapInfo: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return floats }
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        return floats
    }

    private func resampleOneComponent8PixelBuffer(_ pb: CVPixelBuffer, width: Int, height: Int) -> [Float] {
        CVPixelBufferLockBaseAddress(pb, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pb, .readOnly) }
        let srcW = CVPixelBufferGetWidth(pb)
        let srcH = CVPixelBufferGetHeight(pb)
        let bpr = CVPixelBufferGetBytesPerRow(pb)
        guard let base = CVPixelBufferGetBaseAddress(pb) else { return [Float](repeating: 0, count: width * height) }
        let ptr = base.assumingMemoryBound(to: UInt8.self)
        var out = [Float](repeating: 0, count: width * height)
        for y in 0..<height {
            let sy = min((y * srcH) / max(height, 1), max(srcH - 1, 0))
            for x in 0..<width {
                let sx = min((x * srcW) / max(width, 1), max(srcW - 1, 0))
                out[y * width + x] = Float(ptr[sy * bpr + sx]) / 255.0
            }
        }
        return out
    }

    private func boxFeather(_ input: [Float], width: Int, height: Int, passes: Int) -> [Float] {
        var cur = input
        var next = input
        for _ in 0..<passes {
            for y in 0..<height {
                for x in 0..<width {
                    var sum: Float = 0
                    var cnt: Float = 0
                    for dy in -1...1 {
                        let yy = min(max(y + dy, 0), height - 1)
                        for dx in -1...1 {
                            let xx = min(max(x + dx, 0), width - 1)
                            sum += cur[yy * width + xx]
                            cnt += 1
                        }
                    }
                    next[y * width + x] = sum / cnt
                }
            }
            cur = next
        }
        return cur
    }
}
