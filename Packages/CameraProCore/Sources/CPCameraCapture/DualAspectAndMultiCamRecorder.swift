import AVFoundation
import CoreGraphics
import Foundation
import Vision
import CPCoreModels

public struct CPDualFramingConfiguration: Codable, Equatable, Sendable {
    public var enableHorizontal16x9: Bool = true
    public var enableVertical9x16: Bool = true
    public var enableSquare1x1: Bool = false
    public var enableSmartPersonTrackingReframe: Bool = true
    public var horizontalCropOffset: CGPoint = CGPoint(x: 0.5, y: 0.5)
    public var verticalCropOffset: CGPoint = CGPoint(x: 0.5, y: 0.5)
    public var verticalIndependentLUTID: String?
    public var horizontalIndependentLUTID: String?

    public init() {}
}

public struct CPDualCropRects: Equatable, Sendable {
    public let landscape16x9: CGRect
    public let portrait9x16: CGRect
    public let square1x1: CGRect?
}

/// Captura Simultânea Horizontal (16:9) + Vertical (9:16) + 1:1 em Open Gate + MultiCam (Seção 21).
/// Baseado conceitualmente em `jason0x24/CoFrame`, `mrsathyasankar/dualcam-studio` e `TryAILab/DualCamBlackout` (MIT).
public final class DualAspectAndMultiCamRecorder: @unchecked Sendable {
    public static let shared = DualAspectAndMultiCamRecorder()

    public var framing = CPDualFramingConfiguration()
    private var smoothedSubjectCenterX: CGFloat = 0.5
    private var multiCamSession: AVCaptureMultiCamSession?

    private init() {}

    /// Calcula retângulos exatos sem upscaling artificial dentro da área nativa máxima do sensor Open Gate (ex.: 4:3).
    public func computeDualCropRects(
        sensorWidth: Int,
        sensorHeight: Int,
        subjectNormalizedX: CGFloat? = nil
    ) -> CPDualCropRects {
        let W = CGFloat(max(sensorWidth, 1))
        let H = CGFloat(max(sensorHeight, 1))

        if let sx = subjectNormalizedX, framing.enableSmartPersonTrackingReframe {
            smoothedSubjectCenterX = smoothedSubjectCenterX * 0.85 + min(max(sx, 0.15), 0.85) * 0.15
        } else {
            smoothedSubjectCenterX = framing.verticalCropOffset.x
        }

        // 16:9 usa largura máxima nativa do sensor Open Gate
        let h16x9 = min(H, W * 9.0 / 16.0)
        let y16x9 = min(max((H - h16x9) * framing.horizontalCropOffset.y, 0), H - h16x9)
        let rect16x9 = CGRect(x: 0, y: y16x9, width: W, height: h16x9)

        // 9:16 usa altura máxima nativa do sensor Open Gate com enquadramento horizontal rastreado
        let w9x16 = min(W, H * 9.0 / 16.0)
        let desiredX = smoothedSubjectCenterX * W - w9x16 * 0.5
        let x9x16 = min(max(desiredX, 0), W - w9x16)
        let rect9x16 = CGRect(x: x9x16, y: 0, width: w9x16, height: H)

        let rect1x1: CGRect? = framing.enableSquare1x1
            ? CGRect(x: (W - min(W, H)) * 0.5, y: (H - min(W, H)) * 0.5, width: min(W, H), height: min(W, H))
            : nil

        return CPDualCropRects(landscape16x9: rect16x9, portrait9x16: rect9x16, square1x1: rect1x1)
    }

    /// Detecta centro horizontal de pessoas para reframe automático vertical em tempo real via Apple Vision.
    public func detectPrimaryPersonNormalizedX(in cgImage: CGImage) -> CGFloat? {
        let req = VNDetectHumanRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([req])) != nil, let first = req.results?.first else { return nil }
        return first.boundingBox.midX
    }

    public func isMultiCamHardwareSupported() -> Bool {
        #if targetEnvironment(simulator)
        return false
        #else
        return AVCaptureMultiCamSession.isMultiCamSupported
        #endif
    }

    public func configureMultiCam(
        primaryType: AVCaptureDevice.DeviceType = .builtInWideAngleCamera,
        primaryPosition: AVCaptureDevice.Position = .back,
        secondaryType: AVCaptureDevice.DeviceType = .builtInTrueDepthCamera,
        secondaryPosition: AVCaptureDevice.Position = .front
    ) -> AVCaptureMultiCamSession? {
        guard isMultiCamHardwareSupported() else { return nil }
        let mc = AVCaptureMultiCamSession()
        mc.beginConfiguration()
        guard let d1 = AVCaptureDevice.default(primaryType, for: .video, position: primaryPosition),
              let d2 = AVCaptureDevice.default(secondaryType, for: .video, position: secondaryPosition),
              let i1 = try? AVCaptureDeviceInput(device: d1),
              let i2 = try? AVCaptureDeviceInput(device: d2),
              mc.canAddInput(i1), mc.canAddInput(i2) else {
            mc.commitConfiguration()
            return nil
        }
        mc.addInputWithNoConnections(i1)
        mc.addInputWithNoConnections(i2)
        mc.commitConfiguration()
        self.multiCamSession = mc
        return mc
    }
}
