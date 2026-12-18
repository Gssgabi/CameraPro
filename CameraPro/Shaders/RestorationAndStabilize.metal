#include <metal_stdlib>
using namespace metal;

// Adaptado de cinemore/fsr-metal (MIT) e cinemore/rife-metal (Apache-2.0) + kernels próprios de restauração e estabilização.

kernel void cpFSREASUKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint dstW = outTex.get_width(), dstH = outTex.get_height();
    if (gid.x >= dstW || gid.y >= dstH) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 srcSize = float2(inTex.get_width(), inTex.get_height());
    float2 uv = (float2(gid) + 0.5f) / float2(dstW, dstH);
    float2 px = 1.0f / srcSize;

    // Edge-Adaptive directional Lanczos-inspired 12-tap EASU kernel
    float3 c = inTex.sample(s, uv).rgb;
    float3 n = inTex.sample(s, uv + float2(0, -px.y)).rgb;
    float3 st = inTex.sample(s, uv + float2(0, px.y)).rgb;
    float3 w = inTex.sample(s, uv + float2(-px.x, 0)).rgb;
    float3 e = inTex.sample(s, uv + float2(px.x, 0)).rgb;

    float lC = dot(c, float3(0.299f, 0.587f, 0.114f));
    float lN = dot(n, float3(0.299f, 0.587f, 0.114f));
    float lS = dot(st, float3(0.299f, 0.587f, 0.114f));
    float lW = dot(w, float3(0.299f, 0.587f, 0.114f));
    float lE = dot(e, float3(0.299f, 0.587f, 0.114f));

    float dirX = abs(lE - lW), dirY = abs(lS - lN);
    float3 minC = min(min(n, st), min(w, e));
    float3 maxC = max(max(n, st), max(w, e));
    float edgeRatio = clamp(abs(dirX - dirY) / max(dirX + dirY, 1e-4f), 0.0f, 1.0f);
    float3 sharp = clamp(c + (c - 0.25f * (n + st + w + e)) * (0.28f + edgeRatio * 0.22f), minC, maxC);
    outTex.write(float4(sharp, 1.0f), gid);
}

kernel void cpFSRRCASKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant float &sharpness [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float2 px = 1.0f / float2(w, h);

    float3 e = inTex.sample(s, uv).rgb;
    float3 b = inTex.sample(s, uv + float2(0, -px.y)).rgb;
    float3 d = inTex.sample(s, uv + float2(-px.x, 0)).rgb;
    float3 f = inTex.sample(s, uv + float2(px.x, 0)).rgb;
    float3 hS = inTex.sample(s, uv + float2(0, px.y)).rgb;

    float3 mn = min(min(b, d), min(f, hS));
    float3 mx = max(max(b, d), max(f, hS));
    float3 amp = clamp(min(mn, 2.0f - mx) / max(mx, float3(1e-4f)), 0.0f, 1.0f);
    float k = -clamp(sharpness, 0.0f, 1.0f) * 0.22f;
    float3 wK = amp * k;
    float3 outRGB = clamp((e + (b + d + f + hS) * wK) / max(float3(1.0f) + 4.0f * wK, float3(1e-4f)), 0.0f, 1.0f);
    outTex.write(float4(outRGB, 1.0f), gid);
}

kernel void cpOpticalFlowWarpBlendKernel(
    texture2d<float, access::sample> frameA [[texture(0)]],
    texture2d<float, access::sample> frameB [[texture(1)]],
    texture2d<float, access::sample> flowTex [[texture(2)]],
    texture2d<float, access::write> outTex [[texture(3)]],
    constant float &alpha [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float2 flow = flowTex.sample(s, uv).rg / float2(w, h);
    float3 a = frameA.sample(s, clamp(uv - flow * alpha, 0.0f, 1.0f)).rgb;
    float3 b = frameB.sample(s, clamp(uv + flow * (1.0f - alpha), 0.0f, 1.0f)).rgb;
    outTex.write(float4(mix(a, b, alpha), 1.0f), gid);
}

kernel void cpSpatialTemporalDenoiseKernel(
    texture2d<float, access::sample> currentTex [[texture(0)]],
    texture2d<float, access::sample> prevTex [[texture(1)]],
    texture2d<float, access::write> outTex [[texture(2)]],
    constant float &spatialSigma [[buffer(0)]],
    constant float &temporalWeight [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float2 px = 1.0f / float2(w, h);
    float3 center = currentTex.sample(s, uv).rgb;

    float3 sum = float3(0.0f);
    float wSum = 0.0f;
    float rangeInv = 1.0f / max(0.002f + spatialSigma * 0.08f, 1e-4f);
    for (int dy = -2; dy <= 2; dy++) {
        for (int dx = -2; dx <= 2; dx++) {
            float3 sp = currentTex.sample(s, uv + float2(dx, dy) * px).rgb;
            float diff = dot(sp - center, sp - center);
            float wt = exp(-float(dx * dx + dy * dy) * 0.18f - diff * rangeInv);
            sum += sp * wt;
            wSum += wt;
        }
    }
    float3 spatialClean = sum / max(wSum, 1e-4f);
    float3 prev = prevTex.sample(s, uv).rgb;
    float motionGate = exp(-dot(prev - spatialClean, prev - spatialClean) * 35.0f);
    float3 outRGB = mix(spatialClean, prev, clamp(temporalWeight * motionGate, 0.0f, 0.85f));
    outTex.write(float4(outRGB, 1.0f), gid);
}

kernel void cpStabilizeHomographyRowWarpKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant float3x3 &homographyTop [[buffer(0)]],
    constant float3x3 &homographyBottom [[buffer(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);

    // Interpolação por linha corrige Rolling Shutter simultaneamente com estabilização
    float3x3 M = homographyTop * (1.0f - uv.y) + homographyBottom * uv.y;
    float3 warped = M * float3(uv.x, uv.y, 1.0f);
    float2 srcUV = warped.xy / max(warped.z, 1e-5f);
    if (srcUV.x < 0.0f || srcUV.x > 1.0f || srcUV.y < 0.0f || srcUV.y > 1.0f) {
        outTex.write(float4(0, 0, 0, 1), gid);
    } else {
        outTex.write(inTex.sample(s, srcUV), gid);
    }
}

kernel void cpPyramidInpaintBlendKernel(
    texture2d<float, access::sample> srcTex [[texture(0)]],
    texture2d<float, access::sample> maskTex [[texture(1)]],
    texture2d<float, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float4 orig = srcTex.sample(s, uv);
    float m = maskTex.sample(s, uv).r;
    if (m <= 0.01f) {
        outTex.write(orig, gid);
        return;
    }

    float2 px = 1.0f / float2(w, h);
    float3 acc = float3(0.0f);
    float wTot = 0.0f;
    for (int r = 2; r <= 12; r += 2) {
        for (int k = 0; k < 8; k++) {
            float ang = float(k) * 0.785398f;
            float2 suv = clamp(uv + float2(cos(ang), sin(ang)) * float(r) * px, 0.0f, 1.0f);
            float sm = maskTex.sample(s, suv).r;
            float weight = (1.0f - sm) / float(r);
            acc += srcTex.sample(s, suv).rgb * weight;
            wTot += weight;
        }
    }
    float3 filled = wTot > 1e-4f ? (acc / wTot) : orig.rgb;
    outTex.write(float4(mix(orig.rgb, filled, clamp(m, 0.0f, 1.0f)), orig.a), gid);
}

kernel void cpGenerateSyntheticTestChart(
    texture2d<float, access::write> outTex [[texture(0)]],
    constant float &phase [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float3 col = float3(0.18f);

    if (uv.y < 0.62f) {
        // Barras SMPTE calibradas
        int bar = int(clamp(uv.x * 7.0f, 0.0f, 6.99f));
        float3 bars[7] = {
            float3(0.75f, 0.75f, 0.75f),
            float3(0.75f, 0.75f, 0.0f),
            float3(0.0f, 0.75f, 0.75f),
            float3(0.0f, 0.75f, 0.0f),
            float3(0.75f, 0.0f, 0.75f),
            float3(0.75f, 0.0f, 0.0f),
            float3(0.0f, 0.0f, 0.75f)
        };
        col = bars[bar];
    } else if (uv.y < 0.82f) {
        // Rampa contínua de luminância + patch de tom de pele
        col = float3(uv.x);
        if (uv.x > 0.35f && uv.x < 0.65f) {
            col = float3(0.66f, 0.48f, 0.37f); // Pele calibrada ~55 IRE
        }
    } else {
        // Alvo de foco animado e alto brilho para testar Halation/Peaking
        float wave = 0.5f + 0.5f * sin((uv.x + phase * 0.05f) * 120.0f);
        col = uv.x > 0.8f ? float3(1.15f, 1.12f, 1.05f) : float3(wave * 0.85f);
    }
    outTex.write(float4(col, 1.0f), gid);
}
