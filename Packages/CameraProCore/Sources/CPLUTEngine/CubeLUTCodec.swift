import Foundation
import simd
import CPCoreModels

public struct ParsedCubeLUT: Sendable {
    public let title: String
    public let dimension: Int
    public let rgbFloat32: [Float]
}

public enum CubeLUTCodec {
    public static func parse(url: URL) throws -> ParsedCubeLUT {
        let text = try String(contentsOf: url, encoding: .utf8)
        return try parse(text: text, defaultTitle: url.deletingPathExtension().lastPathComponent)
    }

    public static func parse(text: String, defaultTitle: String = "LUT Importada") throws -> ParsedCubeLUT {
        var title = defaultTitle
        var size3D: Int?
        var size1D: Int?
        var domainMin = SIMD3<Float>(0, 0, 0)
        var domainMax = SIMD3<Float>(1, 1, 1)
        var values: [SIMD3<Float>] = []
        values.reserveCapacity(33 * 33 * 33)

        for rawLine in text.split(whereSeparator: \.isNewline) {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty || line.hasPrefix("#") { continue }
            let upper = line.uppercased()
            if upper.hasPrefix("TITLE") {
                if let q1 = line.firstIndex(of: "\""), let q2 = line.lastIndex(of: "\""), q1 < q2 {
                    title = String(line[line.index(after: q1)..<q2])
                }
                continue
            }
            if upper.hasPrefix("LUT_3D_SIZE") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let n = Int(parts[1]) { size3D = n }
                continue
            }
            if upper.hasPrefix("LUT_1D_SIZE") {
                let parts = line.split(whereSeparator: \.isWhitespace)
                if parts.count >= 2, let n = Int(parts[1]) { size1D = n }
                continue
            }
            if upper.hasPrefix("DOMAIN_MIN") {
                let parts = line.split(whereSeparator: \.isWhitespace).dropFirst().compactMap { Float($0) }
                if parts.count == 3 { domainMin = SIMD3<Float>(parts[0], parts[1], parts[2]) }
                continue
            }
            if upper.hasPrefix("DOMAIN_MAX") {
                let parts = line.split(whereSeparator: \.isWhitespace).dropFirst().compactMap { Float($0) }
                if parts.count == 3 { domainMax = SIMD3<Float>(parts[0], parts[1], parts[2]) }
                continue
            }
            if let first = line.first, first.isLetter { continue }

            let nums = line.split(whereSeparator: \.isWhitespace).compactMap { Float($0) }
            if nums.count >= 3 {
                values.append(SIMD3<Float>(nums[0], nums[1], nums[2]))
            }
        }

        let span = max(domainMax - domainMin, SIMD3<Float>(repeating: 1e-5))
        if let n = size3D, values.count == n * n * n {
            var flat = [Float]()
            flat.reserveCapacity(values.count * 3)
            for v in values {
                let norm = (v - domainMin) / span
                flat.append(norm.x)
                flat.append(norm.y)
                flat.append(norm.z)
            }
            return ParsedCubeLUT(title: title, dimension: n, rgbFloat32: flat)
        }

        if let n1d = size1D, values.count == n1d, n1d >= 2 {
            // Eleva LUT 1D para grade 3D 17³ preservando canais independentes
            let dim = 17
            var flat = [Float]()
            flat.reserveCapacity(dim * dim * dim * 3)
            for b in 0..<dim {
                let fb = Float(b) / Float(dim - 1) * Float(n1d - 1)
                let b0 = min(Int(fb), n1d - 1), b1 = min(b0 + 1, n1d - 1)
                let outB = simd_mix(values[b0].z, values[b1].z, fb - Float(b0))
                for g in 0..<dim {
                    let fg = Float(g) / Float(dim - 1) * Float(n1d - 1)
                    let g0 = min(Int(fg), n1d - 1), g1 = min(g0 + 1, n1d - 1)
                    let outG = simd_mix(values[g0].y, values[g1].y, fg - Float(g0))
                    for r in 0..<dim {
                        let fr = Float(r) / Float(dim - 1) * Float(n1d - 1)
                        let r0 = min(Int(fr), n1d - 1), r1 = min(r0 + 1, n1d - 1)
                        let outR = simd_mix(values[r0].x, values[r1].x, fr - Float(r0))
                        flat.append(contentsOf: [outR, outG, outB])
                    }
                }
            }
            return ParsedCubeLUT(title: title, dimension: dim, rgbFloat32: flat)
        }

        throw CPLUTError.malformedCubeFile("Contagem de entradas (\(values.count)) não corresponde ao tamanho declarado.")
    }

    public static func exportCube(
        title: String,
        dimension: Int = 33,
        transform: (SIMD3<Float>) -> SIMD3<Float>
    ) -> String {
        var lines: [String] = [
            "# Exportado por Câmera Pro (GPL-3.0-or-later)",
            "TITLE \"\(title)\"",
            "DOMAIN_MIN 0.0 0.0 0.0",
            "DOMAIN_MAX 1.0 1.0 1.0",
            "LUT_3D_SIZE \(dimension)",
            ""
        ]
        lines.reserveCapacity(dimension * dimension * dimension + 8)
        let denom = Float(max(dimension - 1, 1))
        for b in 0..<dimension {
            for g in 0..<dimension {
                for r in 0..<dimension {
                    let input = SIMD3<Float>(Float(r) / denom, Float(g) / denom, Float(b) / denom)
                    let out = simd_clamp(transform(input), SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
                    lines.append(String(format: "%.6f %.6f %.6f", out.x, out.y, out.z))
                }
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Combina Color Lab + múltiplas LUTs (0%..200%) e exporta arquivo `.cube` real para DaVinci Resolve / Premiere / Câmera.
    public static func createAndExportCustomCube(
        title: String,
        dimension: Int = 33,
        lutStack: [CPLUTAttachment],
        colorLab: CPColorLabParameters,
        library: CPLUTLibrary = .shared
    ) -> String {
        let loadedTables: [(dim: Int, data: [Float], intensity: Float)] = lutStack.compactMap { att in
            guard let loaded = library.loadFloat32RGBTable(for: att.lutID) else { return nil }
            let (d, tbl) = (loaded.dimension, loaded.rgbFloat32)
            return (d, tbl, att.intensity)
        }
        return exportCube(title: title, dimension: dimension) { input in
            var c = input
            // Aplica ajustes globais do Color Lab representáveis em LUT 3D
            if abs(colorLab.exposureEV) > 1e-4 {
                c *= pow(2.0, colorLab.exposureEV)
            }
            if abs(colorLab.contrast) > 1e-4 {
                c = 0.5 + (c - 0.5) * (1.0 + colorLab.contrast * 0.5)
            }
            let luma = 0.2126 * c.x + 0.7152 * c.y + 0.0722 * c.z
            if abs(colorLab.saturation) > 1e-4 {
                c = simd_mix(SIMD3<Float>(repeating: luma), c, SIMD3<Float>(repeating: 1.0 + colorLab.saturation))
            }
            c = simd_clamp(c, SIMD3<Float>(repeating: 0), SIMD3<Float>(repeating: 1))
            for item in loadedTables {
                c = CPLUTLibrary.sampleTrilinear(rgb: c, dimension: item.dim, rgbTable: item.data, intensity: item.intensity)
            }
            return c
        }
    }
}
