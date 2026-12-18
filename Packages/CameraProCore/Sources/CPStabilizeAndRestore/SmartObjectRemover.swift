import CoreGraphics
import Foundation
import Metal
import Vision
import CPCoreModels
import CPMetalPipeline

public struct CPObjectRemovalPreview: Sendable {
    public let maskWidth: Int
    public let maskHeight: Int
    public let trackingBox: CGRect
    public let resultImage: CGImage?
}

/// Remoção Inteligente de Objetos (Seção 17):
/// Ferramenta independente e não destrutiva (jamais acionada sem ação explícita do usuário).
public final class SmartObjectRemover: @unchecked Sendable {
    public static let shared = SmartObjectRemover()
    private let engine = MetalRenderEngine.shared

    private init() {}

    /// Executa reconstrução piramidal / PatchMatch em GPU Metal preservando textura ao redor da máscara.
    public func removeObjectPreview(
        from sourceTexture: MTLTexture,
        maskBufferNormalized: [Float],
        maskWidth: Int,
        maskHeight: Int,
        trackingBox: CGRect = .zero
    ) throws -> MTLTexture {
        guard let device = engine.device,
              let queue = engine.commandQueue,
              let loader = engine.shaderLoader,
              let pool = engine.texturePool else {
            throw NSError(domain: "com.camerapro.inpaint", code: -1, userInfo: nil)
        }

        let maskDesc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r32Float, width: maskWidth, height: maskHeight, mipmapped: false)
        maskDesc.usage = [.shaderRead]
        maskDesc.storageMode = .shared
        guard let maskTex = device.makeTexture(descriptor: maskDesc),
              let outTex = pool.checkout(width: sourceTexture.width, height: sourceTexture.height, pixelFormat: sourceTexture.pixelFormat),
              let tmpTex = pool.checkout(width: sourceTexture.width, height: sourceTexture.height, pixelFormat: sourceTexture.pixelFormat),
              let cmd = queue.makeCommandBuffer() else {
            throw NSError(domain: "com.camerapro.inpaint", code: -2, userInfo: nil)
        }

        maskBufferNormalized.withUnsafeBytes { bytes in
            maskTex.replace(
                region: MTLRegionMake2D(0, 0, maskWidth, maskHeight),
                mipmapLevel: 0,
                withBytes: bytes.baseAddress!,
                bytesPerRow: maskWidth * 4
            )
        }

        let pso = try loader.computePipeline(named: "cpPyramidInpaintBlendKernel")
        // Executa 3 passagens multi-escala progressivas para suavidade e preservação de textura
        var src: MTLTexture = sourceTexture
        var dst: MTLTexture = tmpTex
        for pass in 0..<3 {
            dst = (pass % 2 == 0) ? tmpTex : outTex
            if let enc = cmd.makeComputeCommandEncoder() {
                enc.setComputePipelineState(pso)
                enc.setTexture(src, index: 0)
                enc.setTexture(maskTex, index: 1)
                enc.setTexture(dst, index: 2)
                engine.dispatch2D(encoder: enc, pipeline: pso, width: sourceTexture.width, height: sourceTexture.height)
                enc.endEncoding()
            }
            src = dst
        }

        cmd.commit()
        cmd.waitUntilCompleted()
        let unused = (dst === tmpTex) ? outTex : tmpTex
        pool.checkin(unused)
        return dst
    }

    /// Rastreia o objeto selecionado quadro a quadro usando `VNTrackObjectRequest` para consistência temporal em vídeo.
    public func trackMaskBoundingBox(
        initialNormalizedBox: CGRect,
        pixelBuffers: [CVPixelBuffer]
    ) -> [CGRect] {
        guard !pixelBuffers.isEmpty else { return [] }
        let seqHandler = VNSequenceRequestHandler()
        var currentObs = VNDetectedObjectObservation(boundingBox: initialNormalizedBox)
        var boxes: [CGRect] = []

        for pb in pixelBuffers {
            let req = VNTrackObjectRequest(detectedObjectObservation: currentObs)
            req.trackingLevel = .accurate
            if (try? seqHandler.perform([req], on: pb)) != nil,
               let updated = req.results?.first as? VNDetectedObjectObservation {
                currentObs = updated
                boxes.append(updated.boundingBox)
            } else {
                boxes.append(currentObs.boundingBox)
            }
        }
        return boxes
    }
}
