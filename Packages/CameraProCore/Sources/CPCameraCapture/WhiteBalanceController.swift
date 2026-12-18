import AVFoundation
import Foundation
import simd
import CPCoreModels

public enum CPWhiteBalanceMode: String, Codable, CaseIterable, Sendable {
    case auto = "Automático (AWB)"
    case manual = "Manual Kelvin / Tint"
    case locked = "Bloqueado (AWB Lock)"
    case preset = "Preset de Iluminação"
    case calibratedCard = "Calibrado por Cartão"
}

public enum CPLightingPreset: String, Codable, CaseIterable, Identifiable, Sendable {
    case daylight = "Luz do Dia (5600K)"
    case cloudy = "Nublado (6500K)"
    case shade = "Sombra (7500K)"
    case tungsten = "Tungstênio (3200K)"
    case fluorescent = "Fluorescente (4200K · +Magenta)"
    case flash = "Flash (5800K)"
    case goldenHour = "Golden Hour (4800K)"

    public var id: String { rawValue }

    public var kelvin: Float {
        switch self {
        case .daylight: return 5600
        case .cloudy: return 6500
        case .shade: return 7500
        case .tungsten: return 3200
        case .fluorescent: return 4200
        case .flash: return 5800
        case .goldenHour: return 4800
        }
    }

    public var tint: Float {
        switch self {
        case .fluorescent: return 18
        case .cloudy: return 4
        default: return 0
        }
    }
}

public struct CPWhiteBalanceReading: Equatable, Sendable {
    public let kelvin: Float
    public let tint: Float
    public let gains: AVCaptureDevice.WhiteBalanceGains
    public let cameraMatchMatrix: simd_float3x3
    public let blackLevelPedestal: SIMD3<Float>
}

/// Estúdio de Balanço de Branco Profissional inspirado no Rabbit Cam (Seção 5):
/// Medição em tempo real de Kelvin e Tint, conta-gotas de neutralização, cartão branco/cinza 18%,
/// calibração de nível de preto, preservação na troca de lentes, Color Match entre câmeras e ajuste ao vivo durante gravação.
public final class WhiteBalanceController: @unchecked Sendable {
    public static let shared = WhiteBalanceController()

    public private(set) var mode: CPWhiteBalanceMode = .auto
    public private(set) var currentKelvin: Float = 5600.0
    public private(set) var currentTint: Float = 0.0
    public private(set) var blackPedestal: SIMD3<Float> = .zero
    public private(set) var cameraMatchMatrix: simd_float3x3 = matrix_identity_float3x3
    public private(set) var lockedCrossLensTemperatureAndTint: AVCaptureDevice.WhiteBalanceTemperatureAndTintValues?

    private init() {}

    /// Calcula Kelvin e Tint exatos a partir de uma região amostrada (Conta-gotas, Cartão Branco ou Cartão Cinza 18%).
    public func calibrateFromNeutralSample(rgbLinear: SIMD3<Float>, targetReflectance: Float = 0.18) -> (kelvin: Float, tint: Float, colorShiftCorrection: SIMD3<Float>) {
        let safeR = max(rgbLinear.x, 1e-4)
        let safeG = max(rgbLinear.y, 1e-4)
        let safeB = max(rgbLinear.z, 1e-4)

        let avg = (safeR + safeG + safeB) / 3.0
        let gainR = avg / safeR
        let gainB = avg / safeB
        let gainG = avg / safeG

        let ratioRB = log2(max(gainR / max(gainB, 1e-4), 1e-4))
        let kelvin = min(max(5600.0 + ratioRB * 2100.0, 2000.0), 10000.0)
        let tint = min(max((gainG - 1.0) * -140.0, -150.0), 150.0)

        currentKelvin = kelvin
        currentTint = tint
        mode = .calibratedCard

        let exposureHint = targetReflectance / max(avg, 1e-4)
        let gains = SIMD3<Float>(gainR, gainG, gainB) * min(max(exposureHint, 0.25), 4.0)
        return (kelvin, tint, gains)
    }

    /// Calibração do nível de preto (dark-frame pedestal subtraction).
    public func calibrateBlackLevels(darkFrameSampleRGB: SIMD3<Float>) -> SIMD3<Float> {
        let clamped = simd_clamp(darkFrameSampleRGB, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 0.12))
        blackPedestal = clamped
        return clamped
    }

    /// Calcula matriz 3x3 de Color Matching entre câmeras/lentes diferentes a partir de alvos de referência.
    public func solveCameraColorMatch(sourcePatches: [SIMD3<Float>], referencePatches: [SIMD3<Float>]) -> simd_float3x3 {
        guard sourcePatches.count == referencePatches.count, sourcePatches.count >= 3 else {
            return matrix_identity_float3x3
        }
        var num = SIMD3<Float>(repeating: 0)
        var den = SIMD3<Float>(repeating: 1e-4)
        for (s, r) in zip(sourcePatches, referencePatches) {
            num += r * s
            den += s * s
        }
        let diag = num / den
        let m = simd_float3x3(diagonal: simd_clamp(diag, SIMD3<Float>(repeating: 0.5), SIMD3<Float>(repeating: 1.8)))
        cameraMatchMatrix = m
        return m
    }

    public func applyPreset(_ preset: CPLightingPreset, to device: AVCaptureDevice?) {
        mode = .preset
        applyManual(kelvin: preset.kelvin, tint: preset.tint, to: device)
    }

    public func applyManual(kelvin: Float, tint: Float, to device: AVCaptureDevice?) {
        currentKelvin = min(max(kelvin, 2000), 10000)
        currentTint = min(max(tint, -150), 150)
        if mode == .auto { mode = .manual }

        let tempAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: currentKelvin, tint: currentTint)
        lockedCrossLensTemperatureAndTint = tempAndTint

        guard let device else { return }
        let gains = clampedGains(device.deviceWhiteBalanceGains(for: tempAndTint), for: device)
        do {
            try device.lockForConfiguration()
            if device.isWhiteBalanceModeSupported(.locked) {
                device.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            }
            device.unlockForConfiguration()
        } catch {}
    }

    public func setAutoWhiteBalance(device: AVCaptureDevice?, locked: Bool) {
        mode = locked ? .locked : .auto
        guard let device else { return }
        do {
            try device.lockForConfiguration()
            if locked && device.isWhiteBalanceModeSupported(.locked) {
                device.whiteBalanceMode = .locked
                lockedCrossLensTemperatureAndTint = device.temperatureAndTintValues(for: device.deviceWhiteBalanceGains)
                if let tt = lockedCrossLensTemperatureAndTint {
                    currentKelvin = tt.temperature
                    currentTint = tt.tint
                }
            } else if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
            device.unlockForConfiguration()
        } catch {}
    }

    /// Preserva temperatura e tint exatos ao alternar entre lentes (0.5x / 1x / 2x / 3x / 5x) na câmera.
    public func preserveWhiteBalanceOnLensSwitch(newDevice: AVCaptureDevice) {
        guard mode != .auto else { return }
        let tt = lockedCrossLensTemperatureAndTint ?? AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(temperature: currentKelvin, tint: currentTint)
        let gains = clampedGains(newDevice.deviceWhiteBalanceGains(for: tt), for: newDevice)
        do {
            try newDevice.lockForConfiguration()
            if newDevice.isWhiteBalanceModeSupported(.locked) {
                newDevice.setWhiteBalanceModeLocked(with: gains, completionHandler: nil)
            }
            newDevice.unlockForConfiguration()
        } catch {}
    }

    public func readLiveKelvinAndTint(from device: AVCaptureDevice?) -> (kelvin: Float, tint: Float) {
        guard let device else { return (currentKelvin, currentTint) }
        let gains = clampedGains(device.deviceWhiteBalanceGains, for: device)
        let tt = device.temperatureAndTintValues(for: gains)
        return (tt.temperature, tt.tint)
    }

    private func clampedGains(_ g: AVCaptureDevice.WhiteBalanceGains, for device: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
        let mx = max(device.maxWhiteBalanceGain, 1.0)
        return AVCaptureDevice.WhiteBalanceGains(
            redGain: min(max(g.redGain, 1.0), mx),
            greenGain: min(max(g.greenGain, 1.0), mx),
            blueGain: min(max(g.blueGain, 1.0), mx)
        )
    }
}
