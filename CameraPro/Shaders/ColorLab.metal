#include <metal_stdlib>
using namespace metal;

struct CPColorLabUniforms {
    float exposureEV;
    float contrast;
    float saturation;
    float vibrance;
    float temperatureKelvin;
    float tint;
    float shadows;
    float highlights;
    float whites;
    float blacks;
    float3 liftRGB;
    float3 gammaRGB;
    float3 gainRGB;
    float3 offsetRGB;
    float splitShadowHue;
    float splitShadowSat;
    float splitHighlightHue;
    float splitHighlightSat;
    float splitBalance;
    float skinWarmth;
    float sharpness;
    float clarity;
    float textureAmount;
    float dehaze;
    float3 blackPedestal;
    float3 channelMixR;
    float3 channelMixG;
    float3 channelMixB;
    float beforeAfterSplitX; // 0 = disabled, 0..1 = split wipe position
    int useACESODT;
    float hslHue[8];
    float hslSat[8];
    float hslLum[8];
};

inline float3 cpRGBtoHSV(float3 c) {
    float4 K = float4(0.0f, -1.0f / 3.0f, 2.0f / 3.0f, -1.0f);
    float4 p = mix(float4(c.bg, K.wz), float4(c.gb, K.xy), step(c.b, c.g));
    float4 q = mix(float4(p.xyw, c.r), float4(c.r, p.yzx), step(p.x, c.r));
    float d = q.x - min(q.w, q.y);
    float e = 1.0e-6f;
    return float3(abs(q.z + (q.w - q.y) / (6.0f * d + e)), d / (q.x + e), q.x);
}

inline float3 cpHSVtoRGB(float3 c) {
    float4 K = float4(1.0f, 2.0f / 3.0f, 1.0f / 3.0f, 3.0f);
    float3 p = abs(fract(c.xxx + K.xyz) * 6.0f - K.www);
    return c.z * mix(K.xxx, clamp(p - K.xxx, 0.0f, 1.0f), c.y);
}

inline float3 cpACESFilmicODT(float3 x) {
    float3 a = x * (x + 0.0245786f) - 0.000090537f;
    float3 b = x * (0.983729f * x + 0.4329510f) + 0.238081f;
    return clamp(a / max(b, float3(1e-5f)), float3(0.0f), float3(1.0f));
}

kernel void cpColorLabGradeKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    texture2d<float, access::sample> curvesLUT [[texture(2)]],
    constant CPColorLabUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;

    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float4 src = inTex.sample(s, uv);
    if (u.beforeAfterSplitX > 0.001f && uv.x < u.beforeAfterSplitX) {
        outTex.write(src, gid);
        return;
    }

    float3 rgb = max(src.rgb - u.blackPedestal, float3(0.0f));

    // 1. Exposição linear + Kelvin/Tint balance
    rgb *= exp2(u.exposureEV);
    float tempNorm = clamp((u.temperatureKelvin - 5600.0f) / 4000.0f, -1.0f, 1.0f);
    float tintNorm = clamp(u.tint / 150.0f, -1.0f, 1.0f);
    rgb.r *= 1.0f + tempNorm * 0.24f + tintNorm * 0.10f;
    rgb.g *= 1.0f - tintNorm * 0.22f;
    rgb.b *= 1.0f - tempNorm * 0.24f + tintNorm * 0.10f;

    // 2. Lift / Gamma / Gain / Offset (Color Wheels)
    rgb = max(rgb + u.offsetRGB * 0.25f + u.liftRGB * 0.25f * (1.0f - clamp(rgb, 0.0f, 1.0f)), float3(0.0f));
    rgb *= max(float3(1.0f) + u.gainRGB * 0.5f, float3(0.05f));
    float3 gammaExp = clamp(float3(1.0f) / max(float3(1.0f) + u.gammaRGB * 0.5f, float3(0.25f)), 0.35f, 2.5f);
    rgb = pow(max(rgb, float3(0.0f)), gammaExp);

    // 3. Zonas tonais: Shadows, Highlights, Whites, Blacks, Contraste
    float luma = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    float shMask = pow(clamp(1.0f - luma * 2.0f, 0.0f, 1.0f), 2.0f);
    float hiMask = pow(clamp((luma - 0.4f) * 1.66f, 0.0f, 1.0f), 2.0f);
    float blMask = pow(1.0f - clamp(luma, 0.0f, 1.0f), 3.0f);
    float whMask = pow(clamp(luma, 0.0f, 1.0f), 3.0f);
    rgb += u.shadows * 0.35f * shMask + u.highlights * 0.35f * hiMask + u.blacks * 0.2f * blMask + u.whites * 0.25f * whMask;
    rgb = max(0.5f + (rgb - 0.5f) * (1.0f + u.contrast * 0.55f), float3(0.0f));

    // 4. Spatial Clarity / Texture / Sharpness / Dehaze via multi-scale neighborhood
    float2 px = 1.0f / float2(w, h);
    float3 n1 = inTex.sample(s, uv + float2(px.x, 0)).rgb;
    float3 n2 = inTex.sample(s, uv - float2(px.x, 0)).rgb;
    float3 n3 = inTex.sample(s, uv + float2(0, px.y)).rgb;
    float3 n4 = inTex.sample(s, uv - float2(0, px.y)).rgb;
    float3 blur1 = 0.25f * (n1 + n2 + n3 + n4);
    float3 highFreq = src.rgb - blur1;

    float3 mid1 = inTex.sample(s, uv + float2(px.x * 6.0f, 0)).rgb;
    float3 mid2 = inTex.sample(s, uv - float2(px.x * 6.0f, 0)).rgb;
    float3 mid3 = inTex.sample(s, uv + float2(0, px.y * 6.0f)).rgb;
    float3 mid4 = inTex.sample(s, uv - float2(0, px.y * 6.0f)).rgb;
    float3 midBlur = 0.25f * (mid1 + mid2 + mid3 + mid4);
    float3 midBand = src.rgb - midBlur;

    rgb += highFreq * (u.sharpness * 0.65f + u.textureAmount * 0.45f);
    rgb += midBand * (u.clarity * 0.35f);

    if (abs(u.dehaze) > 0.001f) {
        float darkChan = min(min(rgb.r, rgb.g), rgb.b);
        float trans = clamp(1.0f - u.dehaze * 0.65f * darkChan, 0.25f, 1.5f);
        rgb = (rgb - 0.92f * (1.0f - trans) * u.dehaze * 0.2f) / trans;
    }

    // 5. Channel Mixer
    rgb = float3(dot(rgb, u.channelMixR), dot(rgb, u.channelMixG), dot(rgb, u.channelMixB));

    // 6. RGB & Luminance 1D Curve Texture lookup
    float3 clamped01 = clamp(rgb, float3(0.0f), float3(1.0f));
    if (curvesLUT.get_width() > 2) {
        float cR = curvesLUT.sample(s, float2(clamped01.r, 0.5f)).r;
        float cG = curvesLUT.sample(s, float2(clamped01.g, 0.5f)).g;
        float cB = curvesLUT.sample(s, float2(clamped01.b, 0.5f)).b;
        rgb = float3(cR, cG, cB);
    }

    // 7. 8-Band HSL, Skin-Tone Protection & Vibrance/Saturation
    float3 hsv = cpRGBtoHSV(clamp(rgb, float3(0.0f), float3(1.0f)));
    float hueDeg = hsv.x * 360.0f;
    float centers[8] = {0.0f, 30.0f, 60.0f, 120.0f, 180.0f, 240.0f, 280.0f, 320.0f};
    float dh = 0.0f, ds = 0.0f, dl = 0.0f;
    for (int i = 0; i < 8; i++) {
        float d = abs(fmod(hueDeg - centers[i] + 540.0f, 360.0f) - 180.0f);
        float wBand = clamp(1.0f - d / 42.0f, 0.0f, 1.0f) * hsv.y;
        dh += wBand * u.hslHue[i] * 0.08f;
        ds += wBand * u.hslSat[i] * 0.65f;
        dl += wBand * u.hslLum[i] * 0.25f;
    }
    // Proteção de pele (~18..42 graus)
    float skinMask = clamp(1.0f - abs(fmod(hueDeg - 28.0f + 540.0f, 360.0f) - 180.0f) / 26.0f, 0.0f, 1.0f) * smoothstep(0.05f, 0.25f, hsv.y);
    hsv.x = fract(hsv.x + dh + skinMask * u.skinWarmth * 0.02f);
    float vibBoost = u.vibrance * (1.0f - hsv.y) * (1.0f - 0.5f * skinMask) * 0.65f;
    hsv.y = clamp(hsv.y * (1.0f + u.saturation + ds + vibBoost), 0.0f, 1.0f);
    hsv.z = clamp(hsv.z + dl, 0.0f, 1.0f);
    rgb = cpHSVtoRGB(hsv);

    // 8. Split Toning
    float luma2 = dot(rgb, float3(0.2126f, 0.7152f, 0.0722f));
    float bal = clamp(0.5f + u.splitBalance * 0.35f, 0.1f, 0.9f);
    if (u.splitShadowSat > 0.001f) {
        float3 st = cpHSVtoRGB(float3(fract(u.splitShadowHue), u.splitShadowSat, 0.5f));
        rgb += (st - 0.5f) * 0.3f * clamp(1.0f - luma2 / bal, 0.0f, 1.0f);
    }
    if (u.splitHighlightSat > 0.001f) {
        float3 ht = cpHSVtoRGB(float3(fract(u.splitHighlightHue), u.splitHighlightSat, 0.5f));
        rgb += (ht - 0.5f) * 0.3f * clamp((luma2 - bal) / (1.0f - bal), 0.0f, 1.0f);
    }

    if (u.useACESODT != 0) {
        rgb = cpACESFilmicODT(rgb);
    }

    outTex.write(float4(max(rgb, float3(0.0f)), src.a), gid);
}
