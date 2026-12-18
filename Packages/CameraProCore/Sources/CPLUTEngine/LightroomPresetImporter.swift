import Foundation
import ImageIO
import simd
import CPCoreModels

public struct ImportedLightroomPreset: Sendable {
    public let name: String
    public let sourceFormat: String
    public let lutDimension: Int
    public let lutRGBFloat32: [Float]
    public let colorLabParameters: CPColorLabParameters
    public let filmGrainParameters: CPFilmGrainParameters
    public let nonLUTSpatialSummary: [String: Double]
}

/// Importador em tempo de execução para presets Adobe Lightroom `.xmp`, `.lrtemplate` e perfis/ajustes embutidos em `.dng` (Seção 9).
/// Separa estritamente os ajustes globais convertidos para LUT 3D dos ajustes espaciais preservados como parâmetros separados.
public enum LightroomPresetImporter {
    public static func importPreset(from url: URL, lutDimension: Int = 33) throws -> ImportedLightroomPreset {
        let ext = url.pathExtension.lowercased()
        let name = url.deletingPathExtension().lastPathComponent
        switch ext {
        case "xmp":
            let text = try String(contentsOf: url, encoding: .utf8)
            return try parseXMPString(text, name: name, sourceFormat: "Lightroom XMP", lutDimension: lutDimension)
        case "lrtemplate":
            let text = try String(contentsOf: url, encoding: .utf8)
            return try parseLRTemplateString(text, name: name, lutDimension: lutDimension)
        case "dng":
            return try parseDNGMetadata(at: url, name: name, lutDimension: lutDimension)
        default:
            throw CPLUTError.malformedXMPOrPreset("Formato não suportado: .\(ext)")
        }
    }

    public static func parseXMPString(_ xml: String, name: String, sourceFormat: String = "Lightroom XMP", lutDimension: Int = 33) throws -> ImportedLightroomPreset {
        var fields: [String: String] = [:]
        let attrPattern = #"crs:([A-Za-z0-9_]+)="([^"]*)""#
        if let regex = try? NSRegularExpression(pattern: attrPattern) {
            let ns = xml as NSString
            for match in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
                fields[ns.substring(with: match.range(at: 1))] = ns.substring(with: match.range(at: 2))
            }
        }
        let elemPattern = #"<crs:([A-Za-z0-9_]+)>\s*([+-]?\d+(?:\.\d+)?)\s*</crs:\1>"#
        if let regex = try? NSRegularExpression(pattern: elemPattern) {
            let ns = xml as NSString
            for match in regex.matches(in: xml, range: NSRange(location: 0, length: ns.length)) {
                fields[ns.substring(with: match.range(at: 1))] = ns.substring(with: match.range(at: 2))
            }
        }
        if fields.isEmpty {
            throw CPLUTError.malformedXMPOrPreset("Nenhuma tag crs:* localizada no arquivo XMP.")
        }
        return compileFields(fields, rawXML: xml, name: name, sourceFormat: sourceFormat, lutDimension: lutDimension)
    }

    public static func parseLRTemplateString(_ text: String, name: String, lutDimension: Int = 33) throws -> ImportedLightroomPreset {
        var fields: [String: String] = [:]
        let kvPattern = #"([A-Za-z0-9_]+)\s*=\s*([+-]?\d+(?:\.\d+)?|true|false)"#
        if let regex = try? NSRegularExpression(pattern: kvPattern) {
            let ns = text as NSString
            for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
                fields[ns.substring(with: match.range(at: 1))] = ns.substring(with: match.range(at: 2))
            }
        }
        guard !fields.isEmpty else {
            throw CPLUTError.malformedXMPOrPreset("Nenhuma chave válida localizada no arquivo .lrtemplate.")
        }
        return compileFields(fields, rawXML: text, name: name, sourceFormat: "Lightroom .lrtemplate", lutDimension: lutDimension)
    }

    private static func parseDNGMetadata(at url: URL, name: String, lutDimension: Int) throws -> ImportedLightroomPreset {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let meta = CGImageSourceCopyMetadataAtIndex(src, 0, nil) else {
            throw CPLUTError.malformedXMPOrPreset("Não foi possível ler metadados XMP do DNG.")
        }
        var fields: [String: String] = [:]
        if let tags = CGImageMetadataCopyTags(meta) as? [CGImageMetadataTag] {
            for tag in tags {
                if let tagName = CGImageMetadataTagCopyName(tag) as String?,
                   let val = CGImageMetadataTagCopyValue(tag) {
                    fields[tagName] = "\(val)"
                }
            }
        }
        if fields.isEmpty {
            // DNG sem edições crs embutidas gera LUT identidade neutra
            fields["Exposure2012"] = "0"
        }
        return compileFields(fields, rawXML: "", name: name, sourceFormat: "Adobe DNG XMP", lutDimension: lutDimension)
    }

    private static func compileFields(
        _ fields: [String: String],
        rawXML: String,
        name: String,
        sourceFormat: String,
        lutDimension dim: Int
    ) -> ImportedLightroomPreset {
        func f(_ key: String, _ alt: String? = nil, default def: Double = 0.0) -> Double {
            if let v = fields[key], let d = Double(v) { return d }
            if let alt, let v = fields[alt], let d = Double(v) { return d }
            return def
        }

        let ev = f("Exposure2012", "Exposure")
        let contrast = f("Contrast2012", "Contrast") / 100.0
        let shadows = f("Shadows2012", "Shadows") / 100.0
        let highlights = f("Highlights2012", "Highlights") / 100.0
        let whites = f("Whites2012", "Whites") / 100.0
        let blacks = f("Blacks2012", "Blacks") / 100.0
        let sat = f("Saturation") / 100.0
        let vib = f("Vibrance") / 100.0
        var incTemp = f("IncrementalTemperature")
        if incTemp == 0, let rawT = fields["Temperature"], let t = Double(rawT) {
            incTemp = min(max((t - 5500.0) / 120.0, -50.0), 50.0)
        }
        let incTint = f("IncrementalTint", "Tint")

        // Ajustes espaciais NÃO representáveis em LUT 3D (preservados em parâmetros separados!)
        let clarity = f("Clarity2012", "Clarity")
        let texture = f("Texture")
        let dehaze = f("Dehaze")
        let grainAmount = f("GrainAmount")
        let grainSize = f("GrainSize", default: 25.0)
        let vignetteAmount = f("PostCropVignetteAmount")
        let vignetteMid = f("PostCropVignetteMidpoint", default: 50.0)
        let sharpness = f("SharpenDetail", "Sharpness")

        var lab = CPColorLabParameters()
        lab.clarity = Float(clarity / 100.0)
        lab.texture = Float(texture / 100.0)
        lab.dehaze = Float(dehaze / 100.0)
        lab.vignetteAmount = Float(vignetteAmount / 100.0)
        lab.vignetteMidpoint = Float(vignetteMid / 100.0)
        lab.sharpness = Float(sharpness / 100.0)

        var grain = CPFilmGrainParameters()
        if grainAmount > 0.5 {
            grain.enabled = true
            grain.intensity = Float(grainAmount / 100.0)
            grain.size = Float(0.5 + grainSize / 50.0)
        }

        var spatialMap: [String: Double] = [:]
        for (k, v) in [
            ("clarity", clarity), ("texture", texture), ("dehaze", dehaze),
            ("grainAmount", grainAmount), ("grainSize", grainSize),
            ("vignetteAmount", vignetteAmount), ("sharpness", sharpness),
        ] where abs(v) > 1e-4 {
            spatialMap[k] = v
        }

        let isBW = fields["ConvertToGrayscale"]?.lowercased() == "true"
        let shHue = f("SplitToningShadowHue", "ColorGradeShadowHue")
        let shSat = f("SplitToningShadowSaturation", "ColorGradeShadowSat") / 100.0
        let hiHue = f("SplitToningHighlightHue", "ColorGradeHighlightHue")
        let hiSat = f("SplitToningHighlightSaturation", "ColorGradeHighlightSat") / 100.0

        var table = [Float]()
        table.reserveCapacity(dim * dim * dim * 3)
        let denom = Float(max(dim - 1, 1))
        let expGain = Float(pow(2.0, ev))

        for b in 0..<dim {
            for g in 0..<dim {
                for r in 0..<dim {
                    var c = SIMD3<Float>(Float(r) / denom, Float(g) / denom, Float(b) / denom)
                    // sRGB -> Linear -> EV/WB -> sRGB
                    c = SIMD3<Float>(
                        c.x <= 0.04045 ? c.x / 12.92 : pow((c.x + 0.055) / 1.055, 2.4),
                        c.y <= 0.04045 ? c.y / 12.92 : pow((c.y + 0.055) / 1.055, 2.4),
                        c.z <= 0.04045 ? c.z / 12.92 : pow((c.z + 0.055) / 1.055, 2.4)
                    ) * expGain
                    let ts = Float(incTemp / 100.0 * 0.22), ms = Float(incTint / 100.0 * 0.16)
                    c.x *= (1.0 + ts + ms * 0.5)
                    c.y *= (1.0 - ms)
                    c.z *= (1.0 - ts + ms * 0.5)
                    c = simd_clamp(c, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
                    c = SIMD3<Float>(
                        c.x <= 0.0031308 ? c.x * 12.92 : 1.055 * pow(c.x, 1.0 / 2.4) - 0.055,
                        c.y <= 0.0031308 ? c.y * 12.92 : 1.055 * pow(c.y, 1.0 / 2.4) - 0.055,
                        c.z <= 0.0031308 ? c.z * 12.92 : 1.055 * pow(c.z, 1.0 / 2.4) - 0.055
                    )

                    let luma = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
                    let shW = pow(1.0 - min(max(luma * 2.0, 0), 1), 2)
                    let hiW = pow(min(max((luma - 0.5) * 2.0, 0), 1), 2)
                    c += SIMD3<Float>(repeating: Float(shadows * 0.22) * shW + Float(highlights * 0.22) * hiW)
                    c += SIMD3<Float>(repeating: Float(blacks * 0.12) * pow(1.0 - luma, 3) + Float(whites * 0.14) * pow(luma, 3))
                    c = 0.5 + (c - 0.5) * Float(1.0 + contrast * 0.45)

                    if isBW {
                        let gMix = 0.299 * c.x + 0.587 * c.y + 0.114 * c.z
                        c = SIMD3<Float>(repeating: gMix)
                    } else {
                        let maxC = max(c.x, max(c.y, c.z))
                        let minC = min(c.x, min(c.y, c.z))
                        let chS = maxC > 1e-4 ? (maxC - minC) / maxC : 0
                        let satFactor = Float(1.0 + sat + vib * Double(1.0 - chS) * 0.6)
                        let l2 = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
                        c = simd_mix(SIMD3<Float>(repeating: l2), c, SIMD3<Float>(repeating: max(satFactor, 0)))
                    }

                    if shSat > 0.001 {
                        let rad = shHue * .pi / 180.0
                        let tint = SIMD3<Float>(Float(cos(rad)), Float(cos(rad - 2.094)), Float(cos(rad + 2.094))) * 0.5 + 0.5
                        c += (tint - 0.5) * Float(shSat * 0.18) * (1.0 - luma)
                    }
                    if hiSat > 0.001 {
                        let rad = hiHue * .pi / 180.0
                        let tint = SIMD3<Float>(Float(cos(rad)), Float(cos(rad - 2.094)), Float(cos(rad + 2.094))) * 0.5 + 0.5
                        c += (tint - 0.5) * Float(hiSat * 0.18) * luma
                    }

                    c = simd_clamp(c, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
                    table.append(contentsOf: [c.x, c.y, c.z])
                }
            }
        }

        return ImportedLightroomPreset(
            name: name,
            sourceFormat: sourceFormat,
            lutDimension: dim,
            lutRGBFloat32: table,
            colorLabParameters: lab,
            filmGrainParameters: grain,
            nonLUTSpatialSummary: spatialMap
        )
    }
}
