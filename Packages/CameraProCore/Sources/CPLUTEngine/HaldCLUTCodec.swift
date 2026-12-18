import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import simd

/// Importador e exportador HaldCLUT em PNG e TIFF de 8 e 16 bits (Seção 9).
public enum HaldCLUTCodec {
    public static func encodeHaldCLUTImage(
        level: Int = 8,
        bitDepth16: Bool = true,
        transform: (SIMD3<Float>) -> SIMD3<Float>
    ) throws -> CGImage {
        let cubeDim = level * level // level 8 -> 64^3 -> imagem 512x512
        let width = level * level * level // 512
        let height = width

        if bitDepth16 {
            var pixels = [UInt16](repeating: 65535, count: width * height * 4)
            let denom = Float(cubeDim - 1)
            for b in 0..<cubeDim {
                for g in 0..<cubeDim {
                    for r in 0..<cubeDim {
                        let linearIdx = (b * cubeDim + g) * cubeDim + r
                        let out = simd_clamp(
                            transform(SIMD3<Float>(Float(r) / denom, Float(g) / denom, Float(b) / denom)),
                            SIMD3<Float>(repeating: 0),
                            SIMD3<Float>(repeating: 1)
                        )
                        pixels[linearIdx * 4 + 0] = UInt16((out.x * 65535.0).rounded())
                        pixels[linearIdx * 4 + 1] = UInt16((out.y * 65535.0).rounded())
                        pixels[linearIdx * 4 + 2] = UInt16((out.z * 65535.0).rounded())
                        pixels[linearIdx * 4 + 3] = 65535
                    }
                }
            }
            let data = pixels.withUnsafeBytes { Data($0) }
            guard let provider = CGDataProvider(data: data as CFData),
                  let cs = CGColorSpace(name: CGColorSpace.sRGB),
                  let img = CGImage(
                    width: width,
                    height: height,
                    bitsPerComponent: 16,
                    bitsPerPixel: 64,
                    bytesPerRow: width * 8,
                    space: cs,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue | CGBitmapInfo.byteOrder16Little.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: false,
                    intent: .defaultIntent
                  ) else {
                throw CPLUTError.invalidHaldCLUTImage
            }
            return img
        } else {
            var pixels = [UInt8](repeating: 255, count: width * height * 4)
            let denom = Float(cubeDim - 1)
            for b in 0..<cubeDim {
                for g in 0..<cubeDim {
                    for r in 0..<cubeDim {
                        let linearIdx = (b * cubeDim + g) * cubeDim + r
                        let out = simd_clamp(
                            transform(SIMD3<Float>(Float(r) / denom, Float(g) / denom, Float(b) / denom)),
                            SIMD3<Float>(repeating: 0),
                            SIMD3<Float>(repeating: 1)
                        )
                        pixels[linearIdx * 4 + 0] = UInt8((out.x * 255.0).rounded())
                        pixels[linearIdx * 4 + 1] = UInt8((out.y * 255.0).rounded())
                        pixels[linearIdx * 4 + 2] = UInt8((out.z * 255.0).rounded())
                        pixels[linearIdx * 4 + 3] = 255
                    }
                }
            }
            let data = pixels.withUnsafeBytes { Data($0) }
            guard let provider = CGDataProvider(data: data as CFData),
                  let cs = CGColorSpace(name: CGColorSpace.sRGB),
                  let img = CGImage(
                    width: width,
                    height: height,
                    bitsPerComponent: 8,
                    bitsPerPixel: 32,
                    bytesPerRow: width * 4,
                    space: cs,
                    bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                    provider: provider,
                    decode: nil,
                    shouldInterpolate: false,
                    intent: .defaultIntent
                  ) else {
                throw CPLUTError.invalidHaldCLUTImage
            }
            return img
        }
    }

    public static func encodePNGData(image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw CPLUTError.invalidHaldCLUTImage
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw CPLUTError.invalidHaldCLUTImage
        }
        return data as Data
    }

    public static func encodeTIFFData(image: CGImage) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.tiff.identifier as CFString, 1, nil) else {
            throw CPLUTError.invalidHaldCLUTImage
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else {
            throw CPLUTError.invalidHaldCLUTImage
        }
        return data as Data
    }

    public static func decodeHaldCLUT(data: Data, targetDimension: Int = 33) throws -> ParsedCubeLUT {
        guard let src = CGImageSourceCreateWithData(data as CFData, nil),
              let cg = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            throw CPLUTError.invalidHaldCLUTImage
        }
        let w = cg.width
        let h = cg.height
        guard w == h, w > 0 else { throw CPLUTError.invalidHaldCLUTImage }
        let totalPixels = w * h
        let cubeDim = Int(round(cbrt(Double(totalPixels))))
        guard cubeDim * cubeDim * cubeDim == totalPixels, cubeDim >= 8 else {
            throw CPLUTError.invalidHaldCLUTImage
        }

        // Renderiza em RGBA 16-bit/componente ou Float32 via CGContext sem perda de precisão
        var floats = [Float](repeating: 0, count: totalPixels * 4)
        guard let cs = CGColorSpace(name: CGColorSpace.sRGB),
              let ctx = CGContext(
                data: &floats,
                width: w,
                height: h,
                bitsPerComponent: 32,
                bytesPerRow: w * 16,
                space: cs,
                bitmapInfo: CGBitmapInfo.floatComponents.rawValue | CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
              ) else {
            throw CPLUTError.invalidHaldCLUTImage
        }
        ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w, height: h))

        var srcRGB = [Float](repeating: 0, count: totalPixels * 3)
        for i in 0..<totalPixels {
            srcRGB[i * 3 + 0] = floats[i * 4 + 0]
            srcRGB[i * 3 + 1] = floats[i * 4 + 1]
            srcRGB[i * 3 + 2] = floats[i * 4 + 2]
        }

        if cubeDim == targetDimension {
            return ParsedCubeLUT(title: "HaldCLUT \(cubeDim)³", dimension: cubeDim, rgbFloat32: srcRGB)
        }

        var resampled = [Float]()
        resampled.reserveCapacity(targetDimension * targetDimension * targetDimension * 3)
        let denom = Float(targetDimension - 1)
        for b in 0..<targetDimension {
            for g in 0..<targetDimension {
                for r in 0..<targetDimension {
                    let pt = SIMD3<Float>(Float(r) / denom, Float(g) / denom, Float(b) / denom)
                    let s = CPLUTLibrary.sampleTrilinear(rgb: pt, dimension: cubeDim, rgbTable: srcRGB, intensity: 1.0)
                    resampled.append(contentsOf: [s.x, s.y, s.z])
                }
            }
        }
        return ParsedCubeLUT(title: "HaldCLUT (\(cubeDim)³ → \(targetDimension)³)", dimension: targetDimension, rgbFloat32: resampled)
    }
}
