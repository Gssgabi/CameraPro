import AVFoundation
import CoreGraphics
import Foundation
import Speech
import Vision

public struct CPTimedCaptionSegment: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public let startSeconds: Double
    public let endSeconds: Double
    public let text: String

    public init(id: UUID = UUID(), startSeconds: Double, endSeconds: Double, text: String) {
        self.id = id
        self.startSeconds = startSeconds
        self.endSeconds = endSeconds
        self.text = text
    }

    public func formattedSRT(index: Int) -> String {
        func fmt(_ t: Double) -> String {
            let ms = Int((t * 1000.0).rounded())
            let h = ms / 3_600_000
            let m = (ms % 3_600_000) / 60_000
            let s = (ms % 60_000) / 1000
            let rem = ms % 1000
            return String(format: "%02d:%02d:%02d,%03d", h, m, s, rem)
        }
        return "\(index)\n\(fmt(startSeconds)) --> \(fmt(endSeconds))\n\(text)\n"
    }
}

public struct CPBestTakeScore: Codable, Equatable, Sendable {
    public let overallScore0To100: Double
    public let sharpnessScore: Double
    public let stabilityScore: Double
    public let lightingScore: Double
    public let compositionRuleOfThirdsScore: Double
    public let sceneTags: [String]
    public let verdict: String

    public init(
        overallScore0To100: Double,
        sharpnessScore: Double,
        stabilityScore: Double,
        lightingScore: Double,
        compositionRuleOfThirdsScore: Double,
        sceneTags: [String],
        verdict: String
    ) {
        self.overallScore0To100 = overallScore0To100
        self.sharpnessScore = sharpnessScore
        self.stabilityScore = stabilityScore
        self.lightingScore = lightingScore
        self.compositionRuleOfThirdsScore = compositionRuleOfThirdsScore
        self.sceneTags = sceneTags
        self.verdict = verdict
    }
}

/// Teleprompter offline sincronizado com a voz (`open-prompter` + `textream` + `reebopensource` + `SFSpeechRecognizer`).
public final class VoiceSyncedTeleprompter: @unchecked Sendable {
    public static let shared = VoiceSyncedTeleprompter()

    private var scriptTokens: [String] = []
    private var currentWordIndex: Int = 0
    private var speechRecognizer: SFSpeechRecognizer?
    private var recognitionRequest: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?

    private init() {}

    public func loadScript(_ text: String) {
        scriptTokens = text
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        currentWordIndex = 0
    }

    public var words: [String] { scriptTokens }
    public var activeWordIndex: Int { currentWordIndex }

    /// Avança o cursor de leitura de acordo com a transcrição em tempo real (tolerante a pequenos erros de fala).
    @discardableResult
    public func advanceMatchingSpokenText(_ spokenTranscript: String) -> Int {
        let spokenWords = spokenTranscript
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: .current)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !spokenWords.isEmpty, !scriptTokens.isEmpty else { return currentWordIndex }

        let lookAheadLimit = min(scriptTokens.count - 1, currentWordIndex + 8)
        let recentSpoken = Array(spokenWords.suffix(3))

        for sw in recentSpoken.reversed() {
            for idx in currentWordIndex...lookAheadLimit {
                let candidate = scriptTokens[idx]
                    .lowercased()
                    .folding(options: .diacriticInsensitive, locale: .current)
                    .trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
                if candidate == sw && candidate.count >= 2 {
                    currentWordIndex = min(idx + 1, scriptTokens.count - 1)
                    return currentWordIndex
                }
            }
        }
        return currentWordIndex
    }

    public func startOfflineSpeechTracking(locale: Locale = Locale(identifier: "pt-BR"), onWordAdvance: @escaping (Int, String) -> Void) {
        speechRecognizer = SFSpeechRecognizer(locale: locale)
        guard let speechRecognizer, speechRecognizer.isAvailable else { return }
        let req = SFSpeechAudioBufferRecognitionRequest()
        req.requiresOnDeviceRecognition = true
        req.shouldReportPartialResults = true
        self.recognitionRequest = req

        recognitionTask = speechRecognizer.recognitionTask(with: req) { [weak self] result, _ in
            guard let self, let result else { return }
            let text = result.bestTranscription.formattedString
            let idx = self.advanceMatchingSpokenText(text)
            onWordAdvance(idx, text)
        }
    }

    public func appendAudioBuffer(_ buffer: AVAudioPCMBuffer) {
        recognitionRequest?.append(buffer)
    }

    public func stopOfflineSpeechTracking() {
        recognitionTask?.cancel()
        recognitionRequest?.endAudio()
        recognitionTask = nil
        recognitionRequest = nil
    }
}

/// Análise offline de tomadas (Best-Take AI), classificação de cenas e exportação de legendas SRT (Seção 26).
public enum OfflineAITools {
    public static func evaluateTakeQuality(
        sharpnessScore: Double,
        motionShakeVariance: Double,
        meanLuminance: Double,
        highlightClipRatio: Double,
        subjectCenter: CGPoint? = nil,
        cgImageForSceneTagging: CGImage? = nil
    ) -> CPBestTakeScore {
        let sharpNorm = min(max(sharpnessScore * 8.0, 0.0), 1.0)
        let stabNorm = max(1.0 - motionShakeVariance * 28.0, 0.0)
        let lightNorm = max(1.0 - abs(meanLuminance - 0.48) * 1.8 - highlightClipRatio * 2.5, 0.0)

        let compNorm: Double
        if let pt = subjectCenter {
            // Regra dos terços (0.33 / 0.66)
            let dx = min(abs(pt.x - 0.333), abs(pt.x - 0.667), abs(pt.x - 0.5) + 0.08)
            let dy = min(abs(pt.y - 0.333), abs(pt.y - 0.667), abs(pt.y - 0.5) + 0.08)
            compNorm = max(1.0 - hypot(dx, dy) * 2.2, 0.3)
        } else {
            compNorm = 0.78
        }

        let total = (sharpNorm * 0.32 + stabNorm * 0.28 + lightNorm * 0.24 + compNorm * 0.16) * 100.0
        var tags: [String] = []
        if let img = cgImageForSceneTagging {
            let req = VNClassifyImageRequest()
            let handler = VNImageRequestHandler(cgImage: img, options: [:])
            if (try? handler.perform([req])) != nil, let obs = req.results {
                tags = obs.filter { $0.confidence > 0.35 }.prefix(4).map { $0.identifier }
            }
        }
        if tags.isEmpty {
            tags = meanLuminance < 0.22 ? ["cena_noturna"] : ["cena_geral"]
        }

        let verdict: String
        if total >= 82 { verdict = "Melhor Tomada (Excelente)" }
        else if total >= 65 { verdict = "Tomada Aproveitável" }
        else { verdict = "Tomada com Alerta (Foco/Luz/Vibração)" }

        return CPBestTakeScore(
            overallScore0To100: (total * 10).rounded() / 10.0,
            sharpnessScore: (sharpNorm * 100).rounded() / 100.0,
            stabilityScore: (stabNorm * 100).rounded() / 100.0,
            lightingScore: (lightNorm * 100).rounded() / 100.0,
            compositionRuleOfThirdsScore: (compNorm * 100).rounded() / 100.0,
            sceneTags: tags,
            verdict: verdict
        )
    }

    public static func exportSRT(segments: [CPTimedCaptionSegment]) -> String {
        segments.enumerated().map { idx, seg in
            seg.formattedSRT(index: idx + 1)
        }.joined(separator: "\n")
    }
}
