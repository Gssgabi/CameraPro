import AVFoundation
import CoreImage
import Foundation
import Vision

public struct CPCinematicDepthConfiguration: Codable, Equatable, Sendable {
    public var apertureFStop: Float = 2.8 // f/1.4 ... f/16
    public var bokehShape: String = "Anamórfico Oval"
    public var autoFaceAndSubjectTracking: Bool = true
    public var focusTransitionSpeed: Double = 0.65
    public var targetFocusPoint: CGPoint = CGPoint(x: 0.5, y: 0.5)
    public var isRealHardwareDepth: Bool = false

    public init() {}
}

public struct CPTimelapseConfiguration: Codable, Equatable, Sendable {
    public var intervalSeconds: Double = 2.0
    public var totalDurationSeconds: Double = 600.0
    public var targetPlaybackFPS: Double = 24.0
    public var manualExposureRampEnabled: Bool = false
    public var targetEndEV: Float = 0.0
    public var hyperlapseStabilizeEnabled: Bool = false
    public var nightLightTrailsDecay: Float = 0.0
    public var autoDeflickerEnabled: Bool = true
    public var activeLUTID: String?

    public init() {}

    public var expectedOutputFrames: Int {
        max(Int((totalDurationSeconds / max(intervalSeconds, 0.1)).rounded()), 1)
    }

    public var resultingClipDurationSeconds: Double {
        Double(expectedOutputFrames) / max(targetPlaybackFPS, 1.0)
    }
}

/// Modo Cinematográfico Avançado (Seção 18) com rastreamento de rostos/objetos, transições de foco e bokeh pós-captura.
public final class CinematicDepthController: @unchecked Sendable {
    public static let shared = CinematicDepthController()
    public var config = CPCinematicDepthConfiguration()

    private init() {}

    /// Calcula raio de desfoque bokeh coerente com a abertura f-stop e distância focal relativa ao plano de foco.
    public func bokehBlurRadius(pixelDepthNormalized d: Float, focusDepthNormalized f: Float, apertureFStop: Float) -> Float {
        let coc = abs(d - f) * (16.0 / max(apertureFStop, 1.2)) * 2.2
        return min(max(coc, 0.0), 32.0)
    }

    public func detectTrackedSubjectPoints(in cgImage: CGImage) -> [CGPoint] {
        let req = VNDetectFaceRectanglesRequest()
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        guard (try? handler.perform([req])) != nil, let faces = req.results else { return [] }
        return faces.map { CGPoint(x: $0.boundingBox.midX, y: 1.0 - $0.boundingBox.midY) }
    }
}

/// Controlador de Timelapse Profissional, Holy-Grail Exposure Ramp, Hyperlapse e Rastros de Luz (Seção 29).
public final class TimelapseController: @unchecked Sendable {
    public static let shared = TimelapseController()
    public var config = CPTimelapseConfiguration()
    public private(set) var capturedFrameCount: Int = 0
    private var isRunning = false

    private init() {}

    public func computeGradualExposureEV(forStep step: Int) -> Float {
        guard config.manualExposureRampEnabled else { return 0.0 }
        let total = max(config.expectedOutputFrames - 1, 1)
        let t = Float(min(max(step, 0), total)) / Float(total)
        return config.targetEndEV * t
    }

    public func start(onStep: @escaping (Int, Float) -> Void) {
        isRunning = true
        capturedFrameCount = 0
        Task {
            let sleepNs = UInt64(max(config.intervalSeconds, 0.1) * 1_000_000_000)
            while isRunning && capturedFrameCount < config.expectedOutputFrames {
                let ev = computeGradualExposureEV(forStep: capturedFrameCount)
                onStep(capturedFrameCount, ev)
                capturedFrameCount += 1
                try? await Task.sleep(nanoseconds: sleepNs)
            }
            isRunning = false
        }
    }

    public func stop() {
        isRunning = false
    }
}
