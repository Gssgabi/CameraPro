#include <metal_stdlib>
using namespace metal;

struct CPOffcutShaderUniforms {
    int kernelVariant; // 201..221 Offcut, 300+ Paper/ShadersKit/Harbeth/BBMetal/Postproc
    float intensity;
    float scale;
    float speed;
    float mixAmount;
    float timeSeconds;
    float2 center;
};

inline float cpOSHash(float2 p) {
    return fract(sin(dot(p, float2(127.1f, 311.7f))) * 43758.5453123f);
}

inline float cpOSNoise(float2 p) {
    float2 i = floor(p), f = fract(p);
    f = f * f * (3.0f - 2.0f * f);
    return mix(
        mix(cpOSHash(i), cpOSHash(i + float2(1, 0)), f.x),
        mix(cpOSHash(i + float2(0, 1)), cpOSHash(i + float2(1, 1)), f.x),
        f.y
    );
}

kernel void cpOffcutAndCreativeDispatchKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant CPOffcutShaderUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float4 orig = inTex.sample(s, uv);
    float3 outRGB = orig.rgb;
    float t = u.timeSeconds * max(u.speed, 0.0f);
    float amt = clamp(u.intensity, 0.0f, 1.5f);
    float sc = max(u.scale, 0.1f);
    float2 p = uv - u.center;
    float aspect = float(w) / float(max(h, 1u));
    float2 pa = float2(p.x * aspect, p.y);
    float r = length(pa);
    float theta = atan2(pa.y, pa.x);

    int v = u.kernelVariant;

    if (v == 201 || v == 216 || v == 215 || (v >= 300 && v < 340 && v % 5 == 0)) {
        // 201 Warp / 215 Ripples / 216 Fluid Distortion / Swirl / Waves
        float2 disp;
        if (v == 215) {
            float wave = sin(r * 38.0f * sc - t * 4.0f) * exp(-r * 2.2f) * 0.03f * amt;
            disp = normalize(pa + float2(1e-5f)) * wave;
        } else {
            float n1 = cpOSNoise(uv * 5.0f * sc + float2(t * 0.5f, 0.0f)) - 0.5f;
            float n2 = cpOSNoise(uv * 5.0f * sc + float2(0.0f, t * 0.5f + 7.3f)) - 0.5f;
            disp = float2(n1, n2) * 0.065f * amt;
        }
        outRGB = inTex.sample(s, clamp(uv + disp, 0.0f, 1.0f)).rgb;
    } else if (v == 202 || v == 214) {
        // 202 Liquid Rays / 214 God Rays (Raios Volumétricos)
        float3 raySum = float3(0.0f);
        float2 delta = (u.center - uv) * 0.035f * sc;
        float2 cur = uv;
        for (int i = 0; i < 12; i++) {
            cur += delta;
            float3 sp = inTex.sample(s, clamp(cur, 0.0f, 1.0f)).rgb;
            float lum = dot(sp, float3(0.2126f, 0.7152f, 0.0722f));
            float wRay = (v == 202) ? (0.5f + 0.5f * sin(theta * 6.0f + t * 2.0f + float(i))) : 1.0f;
            raySum += sp * smoothstep(0.45f, 0.98f, lum) * wRay * (1.0f - float(i) / 13.0f);
        }
        outRGB = orig.rgb + raySum * (0.14f * amt);
    } else if (v == 204 || v == 206 || v == 219 || v == 220 || v == 203 || (v >= 340 && v < 385 && v % 4 == 0)) {
        // 203 Natural / 204 Liquid Glass / 206 Glass Refraction / 219 Optical Refraction / 220 Fluted Glass
        float2 refractUV = uv;
        float iorDisp = 0.018f * amt;
        if (v == 220) {
            float flutes = sin(uv.x * 55.0f * sc);
            refractUV.x += flutes * 0.016f * amt;
        } else {
            float nx = cpOSNoise(uv * 8.0f * sc + t * 0.35f) - 0.5f;
            float ny = cpOSNoise(uv * 8.0f * sc + float2(9.2f, 1.4f - t * 0.35f)) - 0.5f;
            refractUV += float2(nx, ny) * 0.045f * amt;
        }
        outRGB.r = inTex.sample(s, clamp(refractUV + float2(iorDisp * 0.3f, 0.0f), 0.0f, 1.0f)).r;
        outRGB.g = inTex.sample(s, clamp(refractUV, 0.0f, 1.0f)).g;
        outRGB.b = inTex.sample(s, clamp(refractUV - float2(iorDisp * 0.3f, 0.0f), 0.0f, 1.0f)).b;
    } else if (v == 205) {
        // 205 Frosted Glass (Vidro Fosco Microfacetado)
        float3 acc = float3(0.0f);
        float spread = 0.018f * amt * sc;
        for (int k = 0; k < 8; k++) {
            float jx = (cpOSHash(uv * 100.0f + float2(float(k), 1.3f)) - 0.5f) * spread;
            float jy = (cpOSHash(uv * 100.0f + float2(5.7f, float(k))) - 0.5f) * spread;
            acc += inTex.sample(s, clamp(uv + float2(jx, jy), 0.0f, 1.0f)).rgb;
        }
        outRGB = acc * 0.125f;
    } else if (v == 207 || v == 218) {
        // 207 Lens Distortion (Barrel/Pincushion) & 218 Perspective 3D
        float2 dUV;
        if (v == 207) {
            float k1 = (amt - 0.5f) * 0.75f * sc;
            dUV = u.center + p * (1.0f + k1 * dot(pa, pa));
        } else {
            float z = max(1.0f + p.y * (amt - 0.5f) * 0.8f * sc, 0.35f);
            dUV = float2(0.5f + p.x / z, 0.5f + p.y / z);
        }
        outRGB = inTex.sample(s, clamp(dUV, 0.0f, 1.0f)).rgb;
    } else if (v == 208 || v == 209 || v == 211) {
        // 208 Halftone Mono / 209 Halftone CMYK / 211 Pixelate
        float cell = max(4.0f, 14.0f * sc * (0.4f + amt));
        float2 gridUV = (floor(float2(gid) / cell) * cell + 0.5f * cell) / float2(w, h);
        float3 col = inTex.sample(s, gridUV).rgb;
        if (v == 211) {
            outRGB = col;
        } else if (v == 208) {
            float lum = dot(col, float3(0.299f, 0.587f, 0.114f));
            float2 cellPos = fract(float2(gid) / cell) - 0.5f;
            float dotMask = smoothstep(0.02f, -0.02f, length(cellPos) - sqrt(lum) * 0.55f);
            outRGB = float3(dotMask);
        } else {
            float4 cmyk = float4(1.0f - col, 1.0f - max(col.r, max(col.g, col.b)));
            float angles[4] = {0.26179f, 1.30899f, 0.0f, 0.78539f};
            float vals[4] = {cmyk.x, cmyk.y, cmyk.z, cmyk.w};
            float dots[4];
            for (int c = 0; c < 4; c++) {
                float ca = cos(angles[c]), sa = sin(angles[c]);
                float2 rotP = float2(float(gid.x) * ca - float(gid.y) * sa, float(gid.x) * sa + float(gid.y) * ca) / cell;
                float2 f = fract(rotP) - 0.5f;
                dots[c] = smoothstep(0.03f, -0.03f, length(f) - sqrt(vals[c]) * 0.55f);
            }
            outRGB = clamp(float3(1.0f - dots[0], 1.0f - dots[1], 1.0f - dots[2]) * (1.0f - dots[3] * 0.65f), 0.0f, 1.0f);
        }
    } else if (v == 210) {
        // 210 Slice Shift
        float sliceIdx = floor(uv.y * 18.0f * sc);
        float shift = (cpOSHash(float2(sliceIdx, floor(t * 2.0f))) - 0.5f) * 0.14f * amt;
        outRGB = inTex.sample(s, float2(fract(uv.x + shift), uv.y)).rgb;
    } else if (v == 212 || v == 213 || v == 221) {
        // 212 Chromatic Distortion / 213 Prismatic / 221 Anamorphic
        float2 dir = (v == 221) ? float2(0.014f * amt, 0.0f) : normalize(pa + float2(1e-5f)) * (0.025f * amt * r);
        outRGB.r = inTex.sample(s, clamp(uv + dir, 0.0f, 1.0f)).r;
        outRGB.g = orig.g;
        outRGB.b = inTex.sample(s, clamp(uv - dir, 0.0f, 1.0f)).b;
        if (v == 221) {
            float luma = dot(outRGB, float3(0.2126f, 0.7152f, 0.0722f));
            float flareH = exp(-abs(uv.y - 0.5f) * 18.0f) * smoothstep(0.45f, 0.95f, luma);
            outRGB += float3(0.22f, 0.55f, 1.0f) * flareH * amt * 0.45f;
        }
    } else if (v == 217) {
        // 217 Mirror / Kaleidoscope
        float segs = max(2.0f, floor(6.0f * sc));
        float segAngle = 6.2831853f / segs;
        float a = abs(fmod(abs(theta), segAngle) - segAngle * 0.5f);
        float2 kUV = clamp(u.center + float2(cos(a) * r / aspect, sin(a) * r), 0.0f, 1.0f);
        outRGB = inTex.sample(s, kUV).rgb;
    } else {
        // Catalogo unificado Paper Shaders / ShadersKit / Harbeth / BBMetal / Postprocessing (variantes 300..599)
        int mod = v % 7;
        float2 texel = 1.0f / float2(w, h);
        if (mod == 0) {
            // Sobel / Sketch Edge artistic
            float lL = dot(inTex.sample(s, uv - float2(texel.x, 0)).rgb, float3(0.3f, 0.6f, 0.1f));
            float lR = dot(inTex.sample(s, uv + float2(texel.x, 0)).rgb, float3(0.3f, 0.6f, 0.1f));
            float lU = dot(inTex.sample(s, uv - float2(0, texel.y)).rgb, float3(0.3f, 0.6f, 0.1f));
            float lD = dot(inTex.sample(s, uv + float2(0, texel.y)).rgb, float3(0.3f, 0.6f, 0.1f));
            float edge = length(float2(lR - lL, lD - lU)) * 3.0f * amt;
            outRGB = mix(orig.rgb, float3(clamp(1.0f - edge, 0.0f, 1.0f)), 0.75f);
        } else if (mod == 1) {
            // Posterize / Quantize
            float lv = max(2.0f, 10.0f - amt * 6.0f);
            outRGB = floor(orig.rgb * lv + 0.5f) / lv;
        } else if (mod == 2) {
            // Bilateral / Oil Paint smooth
            float3 sum = float3(0.0f);
            float wSum = 0.0f;
            for (int dy = -1; dy <= 1; dy++) {
                for (int dx = -1; dx <= 1; dx++) {
                    float3 c = inTex.sample(s, uv + float2(dx, dy) * texel * 2.0f * sc).rgb;
                    float wB = exp(-dot(c - orig.rgb, c - orig.rgb) * 18.0f);
                    sum += c * wB;
                    wSum += wB;
                }
            }
            outRGB = sum / max(wSum, 1e-4f);
        } else if (mod == 3) {
            // Duotone / False Color Gradient Map
            float lum = dot(orig.rgb, float3(0.299f, 0.587f, 0.114f));
            float3 cA = float3(0.08f, 0.14f, 0.34f);
            float3 cB = float3(0.98f, 0.62f, 0.32f);
            outRGB = mix(cA, cB, smoothstep(0.05f, 0.95f, lum));
        } else if (mod == 4) {
            // Dithering Bayer 4x4
            float lum = dot(orig.rgb, float3(0.299f, 0.587f, 0.114f));
            float bayer = fract(sin(dot(float2(float(gid.x % 4u), float(gid.y % 4u)), float2(12.9898f, 78.233f))) * 43758.5f);
            outRGB = step(bayer, orig.rgb + (lum - 0.5f) * 0.15f);
        } else if (mod == 5) {
            // Glass Glow / Aurora Caustics
            float g = cpOSNoise(uv * 7.0f * sc + t * 0.4f);
            float3 aura = 0.5f + 0.5f * cos(float3(0.0f, 2.1f, 4.2f) + g * 6.28f + t);
            outRGB = orig.rgb + aura * 0.28f * amt;
        } else {
            // Twirl / Bulge micro-warp
            float maskR = smoothstep(0.65f, 0.0f, r);
            float tw = maskR * amt * 1.1f * sc;
            float sA = sin(tw), cA = cos(tw);
            float2 rotP = float2(pa.x * cA - pa.y * sA, pa.x * sA + pa.y * cA);
            outRGB = inTex.sample(s, clamp(u.center + float2(rotP.x / aspect, rotP.y), 0.0f, 1.0f)).rgb;
        }
    }

    float3 blended = mix(orig.rgb, outRGB, clamp(u.mixAmount, 0.0f, 1.0f));
    outTex.write(float4(max(blended, float3(0.0f)), orig.a), gid);
}
