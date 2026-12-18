#include <metal_stdlib>
using namespace metal;

struct CPMaskParamsUniforms {
    int kind; // 0=radial, 1=linear, 2=color, 3=luma
    int booleanOp; // 0=replace, 1=add, 2=subtract, 3=intersect
    int isInverted;
    float2 center;
    float2 radii;
    float angleRad;
    float feather;
    float intensity;
    float3 targetColor;
    float colorTolerance;
    float lumaMin;
    float lumaMax;
};

struct CPScopeOverlayUniforms {
    int falseColorEnabled;
    int zebrasEnabled;
    float zebraLowIRE;
    float zebraHighIRE;
    int focusPeakingEnabled;
    float peakingThreshold;
    float3 peakingColor;
    int clippingWarningEnabled;
    int gamutWarningEnabled;
    float anamorphicDeSqueeze;
};

kernel void cpMaskGenerateCombineKernel(
    texture2d<float, access::sample> colorTex [[texture(0)]],
    texture2d<float, access::read> prevMask [[texture(1)]],
    texture2d<float, access::write> outMask [[texture(2)]],
    constant CPMaskParamsUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outMask.get_width(), h = outMask.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float3 rgb = colorTex.sample(s, uv).rgb;
    float m = 0.0f;
    float fth = max(u.feather, 0.01f);

    if (u.kind == 0) {
        // Radial elliptical gradient
        float2 d = uv - u.center;
        float ca = cos(-u.angleRad), sa = sin(-u.angleRad);
        float2 rd = float2(d.x * ca - d.y * sa, d.x * sa + d.y * ca) / max(u.radii, float2(0.01f));
        m = 1.0f - smoothstep(1.0f - fth, 1.0f + fth, length(rd));
    } else if (u.kind == 1) {
        // Linear gradient
        float2 d = uv - u.center;
        float proj = d.x * cos(u.angleRad) + d.y * sin(u.angleRad);
        m = smoothstep(-fth, fth, proj);
    } else if (u.kind == 2) {
        // Color-range distance
        float dist = length(rgb - u.targetColor);
        m = 1.0f - smoothstep(u.colorTolerance * 0.5f, u.colorTolerance + fth * 0.3f, dist);
    } else {
        // Luminance range
        float lum = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
        m = smoothstep(u.lumaMin - fth * 0.25f, u.lumaMin + fth * 0.25f, lum)
          * (1.0f - smoothstep(u.lumaMax - fth * 0.25f, u.lumaMax + fth * 0.25f, lum));
    }

    if (u.isInverted != 0) m = 1.0f - m;
    m *= clamp(u.intensity, 0.0f, 1.0f);

    float prev = prevMask.read(gid).r;
    float combined = m;
    if (u.booleanOp == 1) combined = clamp(prev + m, 0.0f, 1.0f);
    else if (u.booleanOp == 2) combined = clamp(prev - m, 0.0f, 1.0f);
    else if (u.booleanOp == 3) combined = min(prev, m);

    outMask.write(float4(combined, combined, combined, 1.0f), gid);
}

kernel void cpMaskCompositeApplyKernel(
    texture2d<float, access::read> baseTex [[texture(0)]],
    texture2d<float, access::read> gradedTex [[texture(1)]],
    texture2d<float, access::sample> maskTex [[texture(2)]],
    texture2d<float, access::write> outTex [[texture(3)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float alpha = clamp(maskTex.sample(s, uv).r, 0.0f, 1.0f);
    float4 b = baseTex.read(gid);
    float4 g = gradedTex.read(gid);
    outTex.write(mix(b, g, alpha), gid);
}

kernel void cpAnalyzeScopesCompute(
    texture2d<float, access::read> inTex [[texture(0)]],
    device atomic_uint *waveformBins [[buffer(0)]],   // 256 x 128 luma bins
    device atomic_uint *paradeBins [[buffer(1)]],     // 3 x 256 x 128 RGB bins
    device atomic_uint *vectorscopeBins [[buffer(2)]],// 128 x 128 CbCr bins
    device atomic_uint *histBins [[buffer(3)]],       // 4 x 256 (R,G,B,Luma)
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = inTex.get_width(), h = inTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    float3 rgb = clamp(inTex.read(gid).rgb, 0.0f, 1.0f);
    float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));

    uint binR = min(uint(rgb.r * 255.0f), 255u);
    uint binG = min(uint(rgb.g * 255.0f), 255u);
    uint binB = min(uint(rgb.b * 255.0f), 255u);
    uint binL = min(uint(luma * 255.0f), 255u);

    atomic_fetch_add_explicit(&histBins[0u * 256u + binR], 1u, memory_order_relaxed);
    atomic_fetch_add_explicit(&histBins[1u * 256u + binG], 1u, memory_order_relaxed);
    atomic_fetch_add_explicit(&histBins[2u * 256u + binB], 1u, memory_order_relaxed);
    atomic_fetch_add_explicit(&histBins[3u * 256u + binL], 1u, memory_order_relaxed);

    uint wx = min((gid.x * 256u) / max(w, 1u), 255u);
    uint wy = min(uint(luma * 127.0f), 127u);
    atomic_fetch_add_explicit(&waveformBins[wy * 256u + wx], 1u, memory_order_relaxed);

    uint pr = min(uint(rgb.r * 127.0f), 127u);
    uint pg = min(uint(rgb.g * 127.0f), 127u);
    uint pb = min(uint(rgb.b * 127.0f), 127u);
    atomic_fetch_add_explicit(&paradeBins[(0u * 128u + pr) * 256u + wx], 1u, memory_order_relaxed);
    atomic_fetch_add_explicit(&paradeBins[(1u * 128u + pg) * 256u + wx], 1u, memory_order_relaxed);
    atomic_fetch_add_explicit(&paradeBins[(2u * 128u + pb) * 256u + wx], 1u, memory_order_relaxed);

    float cb = -0.168736f * rgb.r - 0.331264f * rgb.g + 0.5f * rgb.b + 0.5f;
    float cr = 0.5f * rgb.r - 0.418688f * rgb.g - 0.081312f * rgb.b + 0.5f;
    uint vx = min(uint(clamp(cb, 0.0f, 1.0f) * 127.0f), 127u);
    uint vy = min(uint(clamp(cr, 0.0f, 1.0f) * 127.0f), 127u);
    atomic_fetch_add_explicit(&vectorscopeBins[vy * 128u + vx], 1u, memory_order_relaxed);
}

kernel void cpMonitoringOverlaysKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant CPScopeOverlayUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float4 src = inTex.sample(s, uv);
    float3 rgb = src.rgb;
    float lum = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));

    if (u.falseColorEnabled != 0) {
        if (lum < 0.03f) rgb = float3(0.45f, 0.0f, 0.65f);
        else if (lum < 0.12f) rgb = float3(0.0f, 0.25f, 0.85f);
        else if (lum >= 0.38f && lum <= 0.45f) rgb = float3(0.15f, 0.85f, 0.2f);
        else if (lum >= 0.52f && lum <= 0.58f) rgb = float3(0.95f, 0.55f, 0.68f);
        else if (lum >= 0.90f && lum < 0.97f) rgb = float3(0.95f, 0.85f, 0.1f);
        else if (lum >= 0.97f) rgb = float3(0.98f, 0.08f, 0.08f);
        else rgb = float3(lum);
    }

    if (u.zebrasEnabled != 0) {
        float stripe = fmod(float(gid.x + gid.y), 12.0f);
        if ((lum >= u.zebraHighIRE || lum <= u.zebraLowIRE) && stripe < 4.0f) {
            rgb = lum >= u.zebraHighIRE ? float3(1.0f, 0.25f, 0.15f) : float3(0.2f, 0.65f, 1.0f);
        }
    }

    if (u.focusPeakingEnabled != 0) {
        float2 px = 1.0f / float2(w, h);
        float gx = dot(inTex.sample(s, uv + float2(px.x, 0)).rgb - inTex.sample(s, uv - float2(px.x, 0)).rgb, float3(0.3f, 0.6f, 0.1f));
        float gy = dot(inTex.sample(s, uv + float2(0, px.y)).rgb - inTex.sample(s, uv - float2(0, px.y)).rgb, float3(0.3f, 0.6f, 0.1f));
        if (length(float2(gx, gy)) > u.peakingThreshold) {
            rgb = mix(rgb, u.peakingColor, 0.85f);
        }
    }

    if (u.clippingWarningEnabled != 0 && (rgb.r > 0.995f || rgb.g > 0.995f || rgb.b > 0.995f)) {
        if (((gid.x / 4u + gid.y / 4u) % 2u) == 0u) rgb = float3(1.0f, 0.0f, 0.0f);
    }

    if (u.gamutWarningEnabled != 0 && (rgb.r < -0.001f || rgb.g < -0.001f || rgb.b < -0.001f || max(rgb.r, max(rgb.g, rgb.b)) > 1.005f)) {
        rgb = float3(0.15f, 0.95f, 0.95f);
    }

    outTex.write(float4(rgb, src.a), gid);
}
