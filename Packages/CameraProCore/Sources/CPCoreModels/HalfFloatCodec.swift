import Foundation

/// Conversão IEEE-754 Float16 <-> Float32 portátil para `arm64` (iPhone / Apple Silicon) e `x86_64` (Simulador).
public enum CPHalfFloatCodec {
    @inline(__always)
    public static func floatToHalf(_ value: Float) -> UInt16 {
        #if arch(arm64)
        return Float16(value).bitPattern
        #else
        let bits = value.bitPattern
        let sign = UInt16((bits >> 16) & 0x8000)
        var exp = Int((bits >> 23) & 0xFF) - 127 + 15
        let mant = bits & 0x007FFFFF
        if exp <= 0 {
            if exp < -10 { return sign }
            let m = (mant | 0x00800000) >> (1 - exp)
            return sign | UInt16((m + 0x00001000) >> 13)
        } else if exp >= 31 {
            if mant != 0 { return sign | 0x7E00 }
            return sign | 0x7C00
        }
        return sign | UInt16(exp << 10) | UInt16((mant + 0x00001000) >> 13)
        #endif
    }

    @inline(__always)
    public static func halfToFloat(_ h: UInt16) -> Float {
        #if arch(arm64)
        return Float(Float16(bitPattern: h))
        #else
        let sign = UInt32(h & 0x8000) << 16
        let exp = UInt32((h >> 10) & 0x1F)
        let mant = UInt32(h & 0x03FF)
        if exp == 0 {
            if mant == 0 { return Float(bitPattern: sign) }
            var m = mant
            var e = UInt32(127 - 15 + 1)
            while (m & 0x0400) == 0 {
                m <<= 1
                e -= 1
            }
            m &= 0x03FF
            return Float(bitPattern: sign | (e << 23) | (m << 13))
        } else if exp == 31 {
            return Float(bitPattern: sign | 0x7F800000 | (mant << 13))
        }
        return Float(bitPattern: sign | ((exp + 127 - 15) << 23) | (mant << 13))
        #endif
    }
}
