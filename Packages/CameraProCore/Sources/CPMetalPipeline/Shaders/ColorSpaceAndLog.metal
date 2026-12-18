#include <metal_stdlib>
using namespace metal;

struct CPColorSpaceUniforms {
    int inputProfileCode;
    int workingProfileCode;
    int outputProfileCode;
    int isLogPassthrough;
    float lut1Intensity;
    float lut2Intensity;
    float technicalLUTIntensity;
    int hasLUT1;
    int hasLUT2;
    int hasTechnicalLUT;
    float3x3 gamutMatrix;
};

inline float3 cpDecodeTransfer(float3 c, int code) {
    switch (code) {
        case 0: // Apple Log
        case 1: { // Apple Log 2
            float3 x = code == 1 ? (c - 0.008f) / 0.985f : c;
            float r0 = -0.05641088f, rt = 0.01f, k = 47.28711236f, beta = 0.00964052f, gamma = 0.08550479f, delta = 0.69336945f;
            float pt = k * (rt - r0) * (rt - r0);
            float3 hi = pow(float3(2.0f), (x - delta) / gamma) - beta;
            float3 lo = sqrt(max(x, float3(0.0f)) / k) + r0;
            return select(lo, hi, x >= float3(pt));
        }
        case 2: { // CPLog10
            float cut = 0.008f, a = 0.244f, b = 0.012f, cc = 0.598f, d = 7.85f;
            float vcut = a * log10(cut + b) + cc;
            float3 hi = pow(float3(10.0f), (c - cc) / a) - b;
            float3 lo = (c - (vcut - cut * d)) / d;
            return select(lo, hi, c >= float3(vcut));
        }
        case 3: { // CPLog8
            float3 n = max((c - 0.08f) / 0.84f, float3(0.0f));
            float3 r = pow(n, float3(2.8f));
            return r / max(float3(1.0f) - 0.18f * r, float3(0.05f));
        }
        case 4: { // CPFlat
            float3 v = max((c - 0.045f) / 0.91f, float3(0.0f));
            return select(pow(max((v + 0.099f) / 1.099f, float3(0.0f)), float3(1.0f / 0.45f)), v / 4.5f, v < float3(0.081f));
        }
        case 5: { // Panasonic V-Log
            return select(pow(float3(10.0f), (c - 0.598206f) / 0.241514f) - 0.00873f, (c - 0.125f) / 5.6f, c < float3(0.181f));
        }
        case 6: { // Sony S-Log3
            float cut = 171.2102946929f / 1023.0f;
            float3 hi = pow(float3(10.0f), (c * 1023.0f - 420.0f) / 261.5f) * 0.19f - 0.01f;
            float3 lo = (c * 1023.0f - 95.0f) * 0.01125f / (171.2102946929f - 95.0f);
            return select(lo, hi, c >= float3(cut));
        }
        case 7: { // HLG (ARIB STD-B67)
            float a = 0.17883277f, b = 1.0f - 4.0f * a, cc = 0.5f - a * log(4.0f * a);
            float3 lo = (c * c) / 3.0f;
            float3 hi = (exp((c - cc) / a) + b) / 12.0f;
            return select(hi, lo, c <= float3(0.5f));
        }
        case 8: { // PQ ST.2084
            float m1 = 2610.0f / 16384.0f, m2 = 2523.0f / 4096.0f * 128.0f;
            float c1 = 3424.0f / 4096.0f, c2 = 2413.0f / 4096.0f * 32.0f, c3 = 2392.0f / 4096.0f * 32.0f;
            float3 np = pow(max(c, float3(0.0f)), float3(1.0f / m2));
            return pow(max(np - c1, float3(0.0f)) / max(c2 - c3 * np, float3(1e-6f)), float3(1.0f / m1)) * 100.0f;
        }
        case 9: { // ACEScct
            return select(pow(float3(2.0f), c * 17.52f - 9.72f), (c - 0.072905534f) / 10.54023774f, c <= float3(0.15525114f));
        }
        case 10: { // Linear ACEScg
            return c;
        }
        default: { // Rec.709 / sRGB
            float3 s = max(c, float3(0.0f));
            return select(pow(max((s + 0.099f) / 1.099f, float3(0.0f)), float3(1.0f / 0.45f)), s / 4.5f, s < float3(0.081f));
        }
    }
}

inline float3 cpEncodeTransfer(float3 l, int code) {
    float3 x = max(l, float3(0.0f));
    switch (code) {
        case 0:
        case 1: {
            float r0 = -0.05641088f, rt = 0.01f, k = 47.28711236f, beta = 0.00964052f, gamma = 0.08550479f, delta = 0.69336945f;
            float3 xc = max(l, float3(r0));
            float3 hi = gamma * log2(xc + beta) + delta;
            float3 lo = k * (xc - r0) * (xc - r0);
            float3 out = select(lo, hi, xc >= float3(rt));
            return code == 1 ? out * 0.985f + 0.008f : out;
        }
        case 2: { // CPLog10
            float cut = 0.008f, a = 0.244f, b = 0.012f, cc = 0.598f, d = 7.85f;
            float vcut = a * log10(cut + b) + cc;
            float3 hi = a * log10(x + b) + cc;
            float3 lo = x * d + (vcut - cut * d);
            return clamp(select(lo, hi, x >= float3(cut)), float3(0.0f), float3(1.0f));
        }
        case 3: { // CPLog8
            return clamp(0.08f + 0.84f * pow(x / (1.0f + 0.18f * x), float3(1.0f / 2.8f)), float3(0.0f), float3(1.0f));
        }
        case 4: { // CPFlat
            float3 r7 = select(1.099f * pow(x, float3(0.45f)) - 0.099f, 4.5f * x, x < float3(0.018f));
            return clamp(0.045f + 0.91f * r7, float3(0.0f), float3(1.0f));
        }
        case 7: { // HLG
            float a = 0.17883277f, b = 1.0f - 4.0f * a, cc = 0.5f - a * log(4.0f * a);
            return select(a * log(max(12.0f * x - b, float3(1e-6f))) + cc, sqrt(3.0f * x), x <= float3(1.0f / 12.0f));
        }
        case 9: { // ACEScct
            return select((log2(max(x, float3(1e-6f))) + 9.72f) / 17.52f, 10.54023774f * x + 0.072905534f, x <= float3(0.0078125f));
        }
        case 10: { // Linear ACEScg
            return l;
        }
        default: { // Rec.709
            return clamp(select(1.099f * pow(x, float3(0.45f)) - 0.099f, 4.5f * x, x < float3(0.018f)), float3(0.0f), float3(1.0f));
        }
    }
}

inline float3 cpSample3DLUT(texture3d<float, access::sample> lut, float3 rgb, float intensity) {
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float3 inClamped = clamp(rgb, float3(0.0f), float3(1.0f));
    float dim = float(lut.get_width());
    float3 uvw = (inClamped * (dim - 1.0f) + 0.5f) / dim;
    float3 sampled = lut.sample(s, uvw).rgb;
    float k = clamp(intensity, 0.0f, 2.0f);
    return clamp(inClamped + (sampled - inClamped) * k, float3(0.0f), float3(1.0f));
}

kernel void cpDecodeYCbCrBiplanarToLinear(
    texture2d<float, access::read> yTex [[texture(0)]],
    texture2d<float, access::sample> cbcrTex [[texture(1)]],
    texture2d<float, access::write> outLinear [[texture(2)]],
    constant int &is10BitHLG [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outLinear.get_width() || gid.y >= outLinear.get_height()) return;
    constexpr sampler uvSamp(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(outLinear.get_width(), outLinear.get_height());
    float y = yTex.read(gid).r;
    float2 cbcr = cbcrTex.sample(uvSamp, uv).rg - float2(0.5f);

    float3x3 yuvToRGB = is10BitHLG != 0
        ? float3x3(float3(1.0f, 1.0f, 1.0f), float3(0.0f, -0.16455f, 1.88140f), float3(1.47460f, -0.57135f, 0.0f))
        : float3x3(float3(1.0f, 1.0f, 1.0f), float3(0.0f, -0.18732f, 1.85560f), float3(1.57480f, -0.46812f, 0.0f));

    float yScaled = is10BitHLG != 0 ? clamp((y - 64.0f / 1023.0f) * (1023.0f / 876.0f), 0.0f, 1.0f)
                                    : clamp((y - 16.0f / 255.0f) * (255.0f / 219.0f), 0.0f, 1.0f);
    float3 signal = clamp(yuvToRGB * float3(yScaled, cbcr.x, cbcr.y), float3(0.0f), float3(1.0f));
    float3 lin = cpDecodeTransfer(signal, is10BitHLG != 0 ? 7 : 11);
    outLinear.write(float4(lin, 1.0f), gid);
}

kernel void cpColorSpaceAndLUTPass(
    texture2d<float, access::read> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    texture3d<float, access::sample> techLUT [[texture(2)]],
    texture3d<float, access::sample> lut1 [[texture(3)]],
    texture3d<float, access::sample> lut2 [[texture(4)]],
    constant CPColorSpaceUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outTex.get_width() || gid.y >= outTex.get_height()) return;
    float4 px = inTex.read(gid);
    float3 lin = cpDecodeTransfer(px.rgb, u.inputProfileCode);
    lin = u.gamutMatrix * lin;

    float3 working = cpEncodeTransfer(lin, u.workingProfileCode);
    if (u.hasTechnicalLUT != 0) {
        working = cpSample3DLUT(techLUT, working, u.technicalLUTIntensity);
    }
    if (u.hasLUT1 != 0) {
        working = cpSample3DLUT(lut1, working, u.lut1Intensity);
    }
    if (u.hasLUT2 != 0) {
        working = cpSample3DLUT(lut2, working, u.lut2Intensity);
    }
    outTex.write(float4(working, px.a), gid);
}
