import AVFoundation
import CoreGraphics
import Foundation
import Metal
import CPCoreModels
import CPColorManagement
import CPLUTEngine
import CPMetalPipeline
import CPAutoMode
import CPStabilizeAndRestore
import CPAudioAndAI

public enum CPEditorTrackKind: String, Codable, Sendable {
    case mainVideo = "Vídeo Principal"
    case overlayLayer = "Camada / PiP"
    case audio = "Áudio"
    case captions = "Legendas"
}

public enum CPTransitionKind: String, Codable, CaseIterable, Sendable {
    case none = "Corte Seco"
    case crossDissolve = "Dissolve Suave"
    case dipToBlack = "Dip to Black"
    case filmBurn = "Film Burn"
    case opticalWhip = "Optical Whip"
}

public struct CPEditorKeyframe: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var timeSeconds: Double
    public var scale: Double
    public var offsetX: Double
    public var offsetY: Double
    public var rotationDegrees: Double
    public var opacity: Double
    public var exposureEV: Double

    public init(
        id: UUID = UUID(),
        timeSeconds: Double,
        scale: Double = 1.0,
        offsetX: Double = 0,
        offsetY: Double = 0,
        rotationDegrees: Double = 0,
        opacity: Double = 1.0,
        exposureEV: Double = 0.0
    ) {
        self.id = id
        self.timeSeconds = timeSeconds
        self.scale = scale
        self.offsetX = offsetX
        self.offsetY = offsetY
        self.rotationDegrees = rotationDegrees
        self.opacity = opacity
        self.exposureEV = exposureEV
    }
}

public struct CPEditorClip: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var sourceFilename: String
    public var proxyFilename: String?
    public var isPhoto: Bool
    public var timelineStartSeconds: Double
    public var sourceTrimInSeconds: Double
    public var sourceTrimOutSeconds: Double
    public var speedMultiplier: Double
    public var rotationDegrees: Double
    public var scale: Double
    public var cropNormalized: [Double] // [x, y, w, h]
    public var isMirrored: Bool
    public var audioVolume: Float
    public var transitionOut: CPTransitionKind
    public var transitionDuration: Double
    public var keyframes: [CPEditorKeyframe]
    public var colorLab: CPColorLabParameters
    public var lutStack: [CPLUTAttachment]
    public var halation: CPHalationParameters
    public var filmGrain: CPFilmGrainParameters
    public var effectStack: [CPAppliedEffectInstance]
    public var masks: [CPMaskRecord]
    public var autoModeEnabled: Bool
    public var autoStabilizeEnabled: Bool

    public var durationSeconds: Double {
        max((sourceTrimOutSeconds - sourceTrimInSeconds) / max(speedMultiplier, 0.05), 0.1)
    }

    public init(
        id: UUID = UUID(),
        title: String,
        sourceFilename: String,
        proxyFilename: String? = nil,
        isPhoto: Bool = false,
        timelineStartSeconds: Double = 0,
        sourceTrimInSeconds: Double = 0,
        sourceTrimOutSeconds: Double = 5.0,
        speedMultiplier: Double = 1.0,
        rotationDegrees: Double = 0,
        scale: Double = 1.0,
        cropNormalized: [Double] = [0, 0, 1, 1],
        isMirrored: Bool = false,
        audioVolume: Float = 1.0,
        transitionOut: CPTransitionKind = .none,
        transitionDuration: Double = 0.5,
        keyframes: [CPEditorKeyframe] = [],
        colorLab: CPColorLabParameters = CPColorLabParameters(),
        lutStack: [CPLUTAttachment] = [],
        halation: CPHalationParameters = CPHalationParameters(),
        filmGrain: CPFilmGrainParameters = CPFilmGrainParameters(),
        effectStack: [CPAppliedEffectInstance] = [],
        masks: [CPMaskRecord] = [],
        autoModeEnabled: Bool = false,
        autoStabilizeEnabled: Bool = false
    ) {
        self.id = id
        self.title = title
        self.sourceFilename = sourceFilename
        self.proxyFilename = proxyFilename
        self.isPhoto = isPhoto
        self.timelineStartSeconds = timelineStartSeconds
        self.sourceTrimInSeconds = sourceTrimInSeconds
        self.sourceTrimOutSeconds = sourceTrimOutSeconds
        self.speedMultiplier = speedMultiplier
        self.rotationDegrees = rotationDegrees
        self.scale = scale
        self.cropNormalized = cropNormalized
        self.isMirrored = isMirrored
        self.audioVolume = audioVolume
        self.transitionOut = transitionOut
        self.transitionDuration = transitionDuration
        self.keyframes = keyframes
        self.colorLab = colorLab
        self.lutStack = lutStack
        self.halation = halation
        self.filmGrain = filmGrain
        self.effectStack = effectStack
        self.masks = masks
        self.autoModeEnabled = autoModeEnabled
        self.autoStabilizeEnabled = autoStabilizeEnabled
    }
}

public struct CPEditorTrack: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var kind: CPEditorTrackKind
    public var isMuted: Bool
    public var clips: [CPEditorClip]

    public init(id: UUID = UUID(), name: String, kind: CPEditorTrackKind, isMuted: Bool = false, clips: [CPEditorClip] = []) {
        self.id = id
        self.name = name
        self.kind = kind
        self.isMuted = isMuted
        self.clips = clips
    }
}

public struct CPEditorProject: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    public var fps: Double
    public var canvasWidth: Int
    public var canvasHeight: Int
    public var colorConfig: CPColorPipelineConfiguration
    public var tracks: [CPEditorTrack]
    public var captions: [CPTimedCaptionSegment]
    public var createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String = "Projeto Câmera Pro",
        fps: Double = 24.0,
        canvasWidth: Int = 1920,
        canvasHeight: Int = 1080,
        colorConfig: CPColorPipelineConfiguration = CPColorPipelineConfiguration(),
        tracks: [CPEditorTrack] = [CPEditorTrack(name: "V1 Principal", kind: .mainVideo)],
        captions: [CPTimedCaptionSegment] = []
    ) {
        self.id = id
        self.name = name
        self.fps = fps
        self.canvasWidth = canvasWidth
        self.canvasHeight = canvasHeight
        self.colorConfig = colorConfig
        self.tracks = tracks
        self.captions = captions
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    public mutating func splitClip(trackIndex: Int, clipID: UUID, atTimelineSeconds splitTime: Double) -> Bool {
        guard tracks.indices.contains(trackIndex),
              let idx = tracks[trackIndex].clips.firstIndex(where: { $0.id == clipID }) else { return false }
        let orig = tracks[trackIndex].clips[idx]
        let localOffset = (splitTime - orig.timelineStartSeconds) * orig.speedMultiplier
        let cutPoint = orig.sourceTrimInSeconds + localOffset
        guard cutPoint > orig.sourceTrimInSeconds + 0.05 && cutPoint < orig.sourceTrimOutSeconds - 0.05 else { return false }

        var left = orig
        left.sourceTrimOutSeconds = cutPoint

        var right = orig
        right = CPEditorClip(
            id: UUID(),
            title: "\(orig.title) (Parte 2)",
            sourceFilename: orig.sourceFilename,
            proxyFilename: orig.proxyFilename,
            isPhoto: orig.isPhoto,
            timelineStartSeconds: splitTime,
            sourceTrimInSeconds: cutPoint,
            sourceTrimOutSeconds: orig.sourceTrimOutSeconds,
            speedMultiplier: orig.speedMultiplier,
            rotationDegrees: orig.rotationDegrees,
            scale: orig.scale,
            cropNormalized: orig.cropNormalized,
            isMirrored: orig.isMirrored,
            audioVolume: orig.audioVolume,
            transitionOut: orig.transitionOut,
            transitionDuration: orig.transitionDuration,
            keyframes: orig.keyframes,
            colorLab: orig.colorLab,
            lutStack: orig.lutStack,
            halation: orig.halation,
            filmGrain: orig.filmGrain,
            effectStack: orig.effectStack,
            masks: orig.masks,
            autoModeEnabled: orig.autoModeEnabled,
            autoStabilizeEnabled: orig.autoStabilizeEnabled
        )
        tracks[trackIndex].clips[idx] = left
        tracks[trackIndex].clips.insert(right, at: idx + 1)
        updatedAt = Date()
        return true
    }

    public var totalTimelineDurationSeconds: Double {
        tracks.flatMap(\.clips).map { $0.timelineStartSeconds + $0.durationSeconds }.max() ?? 0.0
    }
}

/// Pilha completa de Desfazer / Refazer não destrutiva para o Editor Studio.
public final class EditorUndoHistoryManager: @unchecked Sendable {
    private var undoStack: [CPEditorProject] = []
    private var redoStack: [CPEditorProject] = []
    private let maxStates = 40

    public init() {}

    public var canUndo: Bool { !undoStack.isEmpty }
    public var canRedo: Bool { !redoStack.isEmpty }

    public func recordSnapshot(_ project: CPEditorProject) {
        undoStack.append(project)
        if undoStack.count > maxStates {
            undoStack.removeFirst()
        }
        redoStack.removeAll()
    }

    public func undo(current: CPEditorProject) -> CPEditorProject? {
        guard let prev = undoStack.popLast() else { return nil }
        redoStack.append(current)
        return prev
    }

    public func redo(current: CPEditorProject) -> CPEditorProject? {
        guard let next = redoStack.popLast() else { return nil }
        undoStack.append(current)
        return next
    }
}

/// Exportação de timelines para DaVinci Resolve e Adobe Premiere Pro (FCPXML v1.10 e OpenTimelineIO `.otio` JSON).
public enum TimelineInterchangeExporter {
    public static func exportFCPXML(project: CPEditorProject) -> String {
        let fpsInt = max(Int(project.fps.rounded()), 1)
        let frameDur = "100/\(fpsInt * 100)s"
        let totalFrames = Int((project.totalTimelineDurationSeconds * Double(fpsInt)).rounded())
        let totalDur = "\(totalFrames * 100)/\(fpsInt * 100)s"

        var resourcesXML = """
            <format id="r1" name="FFVideoFormat\(project.canvasHeight)p\(fpsInt)" frameDuration="\(frameDur)" width="\(project.canvasWidth)" height="\(project.canvasHeight)"/>
        """
        var spineClipsXML = ""
        var assetCounter = 2

        for track in project.tracks where track.kind == .mainVideo {
            for clip in track.clips {
                let resID = "r\(assetCounter)"
                assetCounter += 1
                let srcEscaped = clip.sourceFilename.replacingOccurrences(of: "&", with: "&amp;")
                let durF = Int((clip.durationSeconds * Double(fpsInt)).rounded()) * 100
                let offsetF = Int((clip.timelineStartSeconds * Double(fpsInt)).rounded()) * 100
                let startF = Int((clip.sourceTrimInSeconds * Double(fpsInt)).rounded()) * 100
                resourcesXML += "\n        <asset id=\"\(resID)\" name=\"\(clip.title)\" src=\"file://./\(srcEscaped)\" start=\"0s\" duration=\"\(durF)/\(fpsInt * 100)s\" hasVideo=\"1\" hasAudio=\"1\"/>"
                spineClipsXML += "\n                    <asset-clip ref=\"\(resID)\" offset=\"\(offsetF)/\(fpsInt * 100)s\" name=\"\(clip.title)\" start=\"\(startF)/\(fpsInt * 100)s\" duration=\"\(durF)/\(fpsInt * 100)s\"/>"
            }
        }

        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE fcpxml>
        <fcpxml version="1.10">
            <resources>
                \(resourcesXML)
            </resources>
            <library>
                <event name="Câmera Pro Export">
                    <project name="\(project.name)">
                        <sequence format="r1" duration="\(totalDur)" tcStart="0s" tcFormat="NDF">
                            <spine>
                                \(spineClipsXML)
                            </spine>
                        </sequence>
                    </project>
                </event>
            </library>
        </fcpxml>
        """
    }

    public static func exportOpenTimelineIOJSON(project: CPEditorProject) throws -> String {
        let rate = project.fps
        let otioTracks: [[String: Any]] = project.tracks.map { track in
            let children: [[String: Any]] = track.clips.map { clip in
                [
                    "OTIO_SCHEMA": "Clip.2",
                    "name": clip.title,
                    "media_reference": [
                        "OTIO_SCHEMA": "ExternalReference.1",
                        "target_url": clip.sourceFilename,
                    ],
                    "source_range": [
                        "OTIO_SCHEMA": "TimeRange.1",
                        "start_time": ["OTIO_SCHEMA": "RationalTime.1", "value": clip.sourceTrimInSeconds * rate, "rate": rate],
                        "duration": ["OTIO_SCHEMA": "RationalTime.1", "value": clip.durationSeconds * rate, "rate": rate],
                    ],
                    "metadata": [
                        "cameraPro": [
                            "exposureEV": clip.colorLab.exposureEV,
                            "luts": clip.lutStack.map(\.lutID),
                            "autoMode": clip.autoModeEnabled,
                            "autoStabilize": clip.autoStabilizeEnabled,
                        ]
                    ]
                ]
            }
            return [
                "OTIO_SCHEMA": "Track.1",
                "name": track.name,
                "kind": track.kind == .audio ? "Audio" : "Video",
                "children": children,
            ]
        }

        let root: [String: Any] = [
            "OTIO_SCHEMA": "Timeline.1",
            "name": project.name,
            "global_start_time": ["OTIO_SCHEMA": "RationalTime.1", "value": 0.0, "rate": rate],
            "tracks": [
                "OTIO_SCHEMA": "Stack.1",
                "name": "tracks",
                "children": otioTracks,
            ],
        ]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        return String(data: data, encoding: .utf8) ?? "{}"
    }
}

/// Gerador de arquivos proxy em segundo plano (`VideoEditorKit` + fluxo profissional).
public enum ProxyMediaGenerator {
    public static func generateProxy(sourceURL: URL, outputURL: URL, maxPreset: String = AVAssetExportPreset960x540) async throws -> URL {
        let asset = AVURLAsset(url: sourceURL)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: maxPreset) else {
            throw NSError(domain: "com.camerapro.proxy", code: -1, userInfo: nil)
        }
        exporter.outputURL = outputURL
        exporter.outputFileType = .mov
        exporter.shouldOptimizeForNetworkUse = false
        await exporter.export()
        if let err = exporter.error { throw err }
        return outputURL
    }
}
