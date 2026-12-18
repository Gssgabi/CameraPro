import AVFoundation
import Foundation
import Metal
import os
import UIKit

public enum CPCapabilityPrecisionBadge: String, Codable, Sendable {
    case nativeHardware = "Hardware Nativo"
    case hardwareTenBitToCustomLog = "HLG 10-bit → CPLog10 (16-bit Float)"
    case softwareSimulated = "Processamento Computacional"
    case unavailableOnDevice = "Indisponível neste Hardware"
}

public struct CPLensCapability: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let localizedName: String
    public let position: String
    public let deviceTypeRaw: String
    public let minZoomFactor: Double
    public let maxZoomFactor: Double
    public let supportsContinuousAutoFocus: Bool
    public let supportsManualFocus: Bool
    public let supportsMacroFocus: Bool
    public let maxPhotoResolutionMP: Double
    public let supportsBayerRAW: Bool
    public let supportsAppleProRAW: Bool
    public let maxVideoWidth: Int
    public let maxVideoHeight: Int
    public let supportsOpenGate4x3: Bool
    public let maxVideoFPS: Double
    public let supports10BitHLG: Bool
    public let supportsAppleLog: Bool
    public let supportsDepthData: Bool
    public let hasOpticalStabilization: Bool

    public init(
        id: String,
        localizedName: String,
        position: String,
        deviceTypeRaw: String,
        minZoomFactor: Double,
        maxZoomFactor: Double,
        supportsContinuousAutoFocus: Bool,
        supportsManualFocus: Bool,
        supportsMacroFocus: Bool,
        maxPhotoResolutionMP: Double,
        supportsBayerRAW: Bool,
        supportsAppleProRAW: Bool,
        maxVideoWidth: Int,
        maxVideoHeight: Int,
        supportsOpenGate4x3: Bool,
        maxVideoFPS: Double,
        supports10BitHLG: Bool,
        supportsAppleLog: Bool,
        supportsDepthData: Bool,
        hasOpticalStabilization: Bool
    ) {
        self.id = id
        self.localizedName = localizedName
        self.position = position
        self.deviceTypeRaw = deviceTypeRaw
        self.minZoomFactor = minZoomFactor
        self.maxZoomFactor = maxZoomFactor
        self.supportsContinuousAutoFocus = supportsContinuousAutoFocus
        self.supportsManualFocus = supportsManualFocus
        self.supportsMacroFocus = supportsMacroFocus
        self.maxPhotoResolutionMP = maxPhotoResolutionMP
        self.supportsBayerRAW = supportsBayerRAW
        self.supportsAppleProRAW = supportsAppleProRAW
        self.maxVideoWidth = maxVideoWidth
        self.maxVideoHeight = maxVideoHeight
        self.supportsOpenGate4x3 = supportsOpenGate4x3
        self.maxVideoFPS = maxVideoFPS
        self.supports10BitHLG = supports10BitHLG
        self.supportsAppleLog = supportsAppleLog
        self.supportsDepthData = supportsDepthData
        self.hasOpticalStabilization = hasOpticalStabilization
    }
}

public struct CPDeviceCapabilitiesReport: Codable, Sendable {
    public let machineIdentifier: String
    public let marketingModelName: String
    public let iosVersionString: String
    public let isSimulator: Bool
    public let gpuFamilySummary: String
    public let supportsFloat32Filtering: Bool
    public let recommendedInternalPrecision: String
    public let captureBitDepthSummary: String
    public let exportBitDepthSummary: String
    public let availableMemoryMB: Int
    public let freeStorageGB: Double
    public let thermalStateLabel: String
    public let supportsNativeAppleLog: Bool
    public let supportsNativeAppleLog2: Bool
    public let supports10BitHLGToCPLog10: Bool
    public let supportsProResHardware: Bool
    public let supportsProResRAWInternal: Bool
    public let proResRAWHonestDisclosure: String
    public let supportsMultiCamSimultaneous: Bool
    public let supportsDual16x9And9x16OpenGate: Bool
    public let supportsExternalUSBCStorage: Bool
    public let supportsLiDARDepth: Bool
    public let supportsSpatialAudioCapture: Bool
    public let supportsLiveLiquidGlass: Bool
    public let adaptiveGlassStrategy: String
    public let lenses: [CPLensCapability]
    public let recommendedDefaultLogMode: String
    public let detectedAt: Date

    public init(
        machineIdentifier: String,
        marketingModelName: String,
        iosVersionString: String,
        isSimulator: Bool,
        gpuFamilySummary: String,
        supportsFloat32Filtering: Bool,
        recommendedInternalPrecision: String,
        captureBitDepthSummary: String,
        exportBitDepthSummary: String,
        availableMemoryMB: Int,
        freeStorageGB: Double,
        thermalStateLabel: String,
        supportsNativeAppleLog: Bool,
        supportsNativeAppleLog2: Bool,
        supports10BitHLGToCPLog10: Bool,
        supportsProResHardware: Bool,
        supportsProResRAWInternal: Bool,
        proResRAWHonestDisclosure: String,
        supportsMultiCamSimultaneous: Bool,
        supportsDual16x9And9x16OpenGate: Bool,
        supportsExternalUSBCStorage: Bool,
        supportsLiDARDepth: Bool,
        supportsSpatialAudioCapture: Bool,
        supportsLiveLiquidGlass: Bool,
        adaptiveGlassStrategy: String,
        lenses: [CPLensCapability],
        recommendedDefaultLogMode: String,
        detectedAt: Date = Date()
    ) {
        self.machineIdentifier = machineIdentifier
        self.marketingModelName = marketingModelName
        self.iosVersionString = iosVersionString
        self.isSimulator = isSimulator
        self.gpuFamilySummary = gpuFamilySummary
        self.supportsFloat32Filtering = supportsFloat32Filtering
        self.recommendedInternalPrecision = recommendedInternalPrecision
        self.captureBitDepthSummary = captureBitDepthSummary
        self.exportBitDepthSummary = exportBitDepthSummary
        self.availableMemoryMB = availableMemoryMB
        self.freeStorageGB = freeStorageGB
        self.thermalStateLabel = thermalStateLabel
        self.supportsNativeAppleLog = supportsNativeAppleLog
        self.supportsNativeAppleLog2 = supportsNativeAppleLog2
        self.supports10BitHLGToCPLog10 = supports10BitHLGToCPLog10
        self.supportsProResHardware = supportsProResHardware
        self.supportsProResRAWInternal = supportsProResRAWInternal
        self.proResRAWHonestDisclosure = proResRAWHonestDisclosure
        self.supportsMultiCamSimultaneous = supportsMultiCamSimultaneous
        self.supportsDual16x9And9x16OpenGate = supportsDual16x9And9x16OpenGate
        self.supportsExternalUSBCStorage = supportsExternalUSBCStorage
        self.supportsLiDARDepth = supportsLiDARDepth
        self.supportsSpatialAudioCapture = supportsSpatialAudioCapture
        self.supportsLiveLiquidGlass = supportsLiveLiquidGlass
        self.adaptiveGlassStrategy = adaptiveGlassStrategy
        self.lenses = lenses
        self.recommendedDefaultLogMode = recommendedDefaultLogMode
        self.detectedAt = detectedAt
    }
}

public final class HardwareCapabilityProfiler: @unchecked Sendable {
    public static let shared = HardwareCapabilityProfiler()

    private init() {}

    public func currentMachineIdentifier() -> String {
        #if targetEnvironment(simulator)
        return ProcessInfo.processInfo.environment["SIMULATOR_MODEL_IDENTIFIER"] ?? "iPhone13,3-Simulator"
        #else
        var systemInfo = utsname()
        uname(&systemInfo)
        let mirror = Mirror(reflecting: systemInfo.machine)
        return mirror.children.reduce(into: "") { acc, el in
            guard let v = el.value as? Int8, v != 0 else { return }
            acc.append(Character(UnicodeScalar(UInt8(v))))
        }
        #endif
    }

    public static func marketingName(for identifier: String) -> String {
        let clean = identifier.replacingOccurrences(of: "-Simulator", with: "")
        let map: [String: String] = [
            "iPhone11,2": "iPhone XS",
            "iPhone11,4": "iPhone XS Max",
            "iPhone11,6": "iPhone XS Max",
            "iPhone11,8": "iPhone XR",
            "iPhone12,1": "iPhone 11",
            "iPhone12,3": "iPhone 11 Pro",
            "iPhone12,5": "iPhone 11 Pro Max",
            "iPhone13,1": "iPhone 12 mini",
            "iPhone13,2": "iPhone 12",
            "iPhone13,3": "iPhone 12 Pro",
            "iPhone13,4": "iPhone 12 Pro Max",
            "iPhone14,2": "iPhone 13 Pro",
            "iPhone14,3": "iPhone 13 Pro Max",
            "iPhone14,4": "iPhone 13 mini",
            "iPhone14,5": "iPhone 13",
            "iPhone14,7": "iPhone 14",
            "iPhone14,8": "iPhone 14 Plus",
            "iPhone15,2": "iPhone 14 Pro",
            "iPhone15,3": "iPhone 14 Pro Max",
            "iPhone15,4": "iPhone 15",
            "iPhone15,5": "iPhone 15 Plus",
            "iPhone16,1": "iPhone 15 Pro",
            "iPhone16,2": "iPhone 15 Pro Max",
            "iPhone17,1": "iPhone 16 Pro",
            "iPhone17,2": "iPhone 16 Pro Max",
            "iPhone17,3": "iPhone 16",
            "iPhone17,4": "iPhone 16 Plus",
            "iPhone17,5": "iPhone 16e",
            "iPhone18,1": "iPhone 17 Pro",
            "iPhone18,2": "iPhone 17 Pro Max",
            "iPhone18,3": "iPhone 17",
        ]
        return map[clean] ?? clean
    }

    public func probeCapabilities(metalDevice: MTLDevice? = MTLCreateSystemDefaultDevice()) -> CPDeviceCapabilitiesReport {
        let machine = currentMachineIdentifier()
        let marketing = Self.marketingName(for: machine)
        let osVer = ProcessInfo.processInfo.operatingSystemVersionString
        #if targetEnvironment(simulator)
        let isSim = true
        #else
        let isSim = false
        #endif

        let gpuSummary: String
        let supportsF32: Bool
        if let dev = metalDevice {
            if dev.supportsFamily(.apple9) {
                gpuSummary = "\(dev.name) (Apple9 GPU)"
            } else if dev.supportsFamily(.apple8) {
                gpuSummary = "\(dev.name) (Apple8 GPU)"
            } else if dev.supportsFamily(.apple7) {
                gpuSummary = "\(dev.name) (Apple7 GPU — A14/iPhone 12 Pro)"
            } else {
                gpuSummary = "\(dev.name)"
            }
            supportsF32 = dev.supports32BitFloatFiltering
        } else {
            gpuSummary = "Software / Unavailable"
            supportsF32 = false
        }

        let memMB = Int(os_proc_available_memory() / (1024 * 1024))
        let freeGB: Double
        if let vals = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let cap = vals.volumeAvailableCapacityForImportantUsage {
            freeGB = Double(cap) / 1_000_000_000.0
        } else {
            freeGB = 0
        }

        let thermalLabel: String
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: thermalLabel = "Nominal"
        case .fair: thermalLabel = "Moderada"
        case .serious: thermalLabel = "Elevada"
        case .critical: thermalLabel = "Crítica"
        @unknown default: thermalLabel = "Desconhecida"
        }

        let lenses = discoverPhysicalLenses(machineIdentifier: machine, isSimulator: isSim)
        let anyAppleLog = lenses.contains { $0.supportsAppleLog }
        let any10BitHLG = lenses.contains { $0.supports10BitHLG }
        let anyLiDAR = lenses.contains { $0.supportsDepthData }
        let anyProRAW = lenses.contains { $0.supportsAppleProRAW }

        let isIPhone15ProOrNewer = machine.contains("iPhone16") || machine.contains("iPhone17") || machine.contains("iPhone18")
        let isIPhone13ProOrNewer = isIPhone15ProOrNewer || machine.contains("iPhone14,2") || machine.contains("iPhone14,3") || machine.contains("iPhone15,2") || machine.contains("iPhone15,3")
        let supportsProResHW = !isSim && isIPhone13ProOrNewer && (try? AVAssetWriter(outputURL: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("probe.mov"), fileType: .mov)) != nil
        let supportsAppleLog2 = anyAppleLog && (machine.contains("iPhone18") || ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26)
        let supportsUSBSSD = isIPhone15ProOrNewer

        let multiCamSupported = !isSim && AVCaptureMultiCamSession.isMultiCamSupported
        let isIOS26Plus = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26

        let captureBits: String
        if anyAppleLog {
            captureBits = "10-bit Apple Log / 10-bit HLG HDR + \(anyProRAW ? "12-bit ProRAW DNG" : "10/12-bit Bayer RAW")"
        } else if any10BitHLG {
            captureBits = "10-bit HLG BT.2020 (Dolby Vision HDR → CPLog10) + \(anyProRAW ? "12-bit ProRAW DNG" : "Bayer RAW")"
        } else {
            captureBits = "8-bit Rec.709/Display P3 + Bayer RAW"
        }

        let defaultLog: String
        if anyAppleLog {
            defaultLog = "Apple Log Nativo"
        } else if any10BitHLG {
            defaultLog = "CPLog10 (via HDR HLG 10-bit — Recomendado iPhone 12 Pro+)"
        } else {
            defaultLog = "CPLog8 / CPFlat"
        }

        return CPDeviceCapabilitiesReport(
            machineIdentifier: machine,
            marketingModelName: marketing,
            iosVersionString: osVer,
            isSimulator: isSim,
            gpuFamilySummary: gpuSummary,
            supportsFloat32Filtering: supportsF32,
            recommendedInternalPrecision: supportsF32 ? "16-bit Float padrão · 32-bit Float Mastering disponível" : "16-bit Float Linear (ACEScg)",
            captureBitDepthSummary: captureBits,
            exportBitDepthSummary: supportsProResHW ? "10-bit ProRes 422 HQ / 10-bit HEVC Main10 / 16-bit TIFF / DNG" : "10-bit HEVC Main10 (H.265) / 8-bit H.264 / 16-bit TIFF / DNG",
            availableMemoryMB: memMB,
            freeStorageGB: (freeGB * 100).rounded() / 100.0,
            thermalStateLabel: thermalLabel,
            supportsNativeAppleLog: anyAppleLog,
            supportsNativeAppleLog2: supportsAppleLog2,
            supports10BitHLGToCPLog10: any10BitHLG || machine.contains("iPhone13,3") || machine.contains("iPhone13,4"),
            supportsProResHardware: supportsProResHW,
            supportsProResRAWInternal: false,
            proResRAWHonestDisclosure: "O iOS AVFoundation não expõe gravação interna em ProRes RAW diretamente da câmera sem gravador externo dedicado. O Câmera Pro oferece 12-bit Apple ProRAW/Bayer RAW para fotos (e sequências RAW) e vídeo 10-bit Apple Log / CPLog10 em ProRes 422 HQ (nos modelos suportados) ou HEVC 10-bit com sidecar não destrutivo.",
            supportsMultiCamSimultaneous: multiCamSupported,
            supportsDual16x9And9x16OpenGate: true,
            supportsExternalUSBCStorage: supportsUSBSSD,
            supportsLiDARDepth: anyLiDAR || machine.contains("iPhone13,3") || machine.contains("iPhone13,4"),
            supportsSpatialAudioCapture: !isSim && isIPhone15ProOrNewer,
            supportsLiveLiquidGlass: isIOS26Plus,
            adaptiveGlassStrategy: isIOS26Plus ? "Apple Liquid Glass nativo (.glassEffect)" : "Equivalente Metal + .ultraThinMaterial com refração especular (iOS 17–18)",
            lenses: lenses,
            recommendedDefaultLogMode: defaultLog
        )
    }

    private func discoverPhysicalLenses(machineIdentifier: String, isSimulator: Bool) -> [CPLensCapability] {
        var deviceTypes: [AVCaptureDevice.DeviceType] = [
            .builtInUltraWideCamera,
            .builtInWideAngleCamera,
            .builtInTelephotoCamera,
            .builtInTrueDepthCamera
        ]
        if #available(iOS 15.4, *) {
            deviceTypes.append(.builtInLiDARDepthCamera)
        }
        let session = AVCaptureDevice.DiscoverySession(
            deviceTypes: deviceTypes,
            mediaType: .video,
            position: .unspecified
        )
        let devices = session.devices
        if devices.isEmpty || isSimulator {
            // Expose simulated reference profile matching iPhone 12 Pro in Simulator tests
            return [
                CPLensCapability(
                    id: "sim_ultrawide",
                    localizedName: "Ultra Grande-Angular 0.5x (Simulada)",
                    position: "Traseira",
                    deviceTypeRaw: "builtInUltraWideCamera",
                    minZoomFactor: 0.5,
                    maxZoomFactor: 1.0,
                    supportsContinuousAutoFocus: false,
                    supportsManualFocus: false,
                    supportsMacroFocus: false,
                    maxPhotoResolutionMP: 12.0,
                    supportsBayerRAW: true,
                    supportsAppleProRAW: true,
                    maxVideoWidth: 3840,
                    maxVideoHeight: 2160,
                    supportsOpenGate4x3: true,
                    maxVideoFPS: 60.0,
                    supports10BitHLG: true,
                    supportsAppleLog: false,
                    supportsDepthData: false,
                    hasOpticalStabilization: false
                ),
                CPLensCapability(
                    id: "sim_wide",
                    localizedName: "Grande-Angular 1x f/1.6 (Referência iPhone 12 Pro)",
                    position: "Traseira",
                    deviceTypeRaw: "builtInWideAngleCamera",
                    minZoomFactor: 1.0,
                    maxZoomFactor: 10.0,
                    supportsContinuousAutoFocus: true,
                    supportsManualFocus: true,
                    supportsMacroFocus: false,
                    maxPhotoResolutionMP: 12.0,
                    supportsBayerRAW: true,
                    supportsAppleProRAW: true,
                    maxVideoWidth: 3840,
                    maxVideoHeight: 2160,
                    supportsOpenGate4x3: true,
                    maxVideoFPS: 240.0,
                    supports10BitHLG: true,
                    supportsAppleLog: machineIdentifier.contains("iPhone16") || machineIdentifier.contains("iPhone17"),
                    supportsDepthData: true,
                    hasOpticalStabilization: true
                ),
                CPLensCapability(
                    id: "sim_tele",
                    localizedName: "Teleobjetiva 2x (Simulada)",
                    position: "Traseira",
                    deviceTypeRaw: "builtInTelephotoCamera",
                    minZoomFactor: 2.0,
                    maxZoomFactor: 10.0,
                    supportsContinuousAutoFocus: true,
                    supportsManualFocus: true,
                    supportsMacroFocus: false,
                    maxPhotoResolutionMP: 12.0,
                    supportsBayerRAW: true,
                    supportsAppleProRAW: true,
                    maxVideoWidth: 3840,
                    maxVideoHeight: 2160,
                    supportsOpenGate4x3: true,
                    maxVideoFPS: 60.0,
                    supports10BitHLG: true,
                    supportsAppleLog: false,
                    supportsDepthData: true,
                    hasOpticalStabilization: true
                )
            ]
        }

        return devices.map { dev in
            var maxW = 1920
            var maxH = 1080
            var maxFPS = 30.0
            var openGate = false
            var hasHLG = false
            var hasAppleLog = false
            var hasDepth = false

            for fmt in dev.formats {
                let dims = CMVideoFormatDescriptionGetDimensions(fmt.formatDescription)
                if Int(dims.width) >= maxW {
                    maxW = Int(dims.width)
                    maxH = Int(dims.height)
                }
                if dims.width * 3 == dims.height * 4 && dims.width >= 1440 {
                    openGate = true
                }
                for r in fmt.videoSupportedFrameRateRanges {
                    if r.maxFrameRate > maxFPS {
                        maxFPS = r.maxFrameRate
                    }
                }
                for cs in fmt.supportedColorSpaces {
                    if cs == .HLG_BT2020 { hasHLG = true }
                    if #available(iOS 17.0, *) {
                        if cs == .appleLog { hasAppleLog = true }
                    }
                }
                if !fmt.supportedDepthDataFormats.isEmpty {
                    hasDepth = true
                }
            }

            let pos: String
            switch dev.position {
            case .back: pos = "Traseira"
            case .front: pos = "Frontal"
            default: pos = "Externa"
            }

            return CPLensCapability(
                id: dev.uniqueID,
                localizedName: dev.localizedName,
                position: pos,
                deviceTypeRaw: dev.deviceType.rawValue,
                minZoomFactor: Double(dev.minAvailableVideoZoomFactor),
                maxZoomFactor: Double(dev.maxAvailableVideoZoomFactor),
                supportsContinuousAutoFocus: dev.isFocusModeSupported(.continuousAutoFocus),
                supportsManualFocus: dev.isFocusModeSupported(.locked),
                supportsMacroFocus: dev.minimumFocusDistance > 0 && dev.minimumFocusDistance < 60,
                maxPhotoResolutionMP: Double(maxW * maxH) / 1_000_000.0,
                supportsBayerRAW: true,
                supportsAppleProRAW: dev.position == .back && (machineIdentifier.contains("Pro") || machineIdentifier.contains("13,3") || machineIdentifier.contains("13,4") || machineIdentifier.contains("14,2") || machineIdentifier.contains("14,3") || machineIdentifier.contains("15,2") || machineIdentifier.contains("16,1") || machineIdentifier.contains("17,1")),
                maxVideoWidth: maxW,
                maxVideoHeight: maxH,
                supportsOpenGate4x3: openGate,
                maxVideoFPS: maxFPS,
                supports10BitHLG: hasHLG,
                supportsAppleLog: hasAppleLog,
                supportsDepthData: hasDepth,
                hasOpticalStabilization: dev.activeFormat.isVideoStabilizationModeSupported(.cinematicExtended)
            )
        }
    }
}
