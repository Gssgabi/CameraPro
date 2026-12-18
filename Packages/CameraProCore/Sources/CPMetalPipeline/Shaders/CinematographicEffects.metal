#include <metal_stdlib>
using namespace metal;

struct CPCineHalationUniforms {
    float intensity;
    float colorHue;
    float radius;
    float dispersion;
    float threshold;
    float softness;
    float mixAmount;
    int enabled;
};

struct CPCineFilmUniforms {
    float bloomIntensity;
    float glowIntensity;
    float deepGlowIntensity;
    float blackMist;
    float diffusion;
    float softFocus;
    float grainIntensity;
    float grainSize;
    float grainLumaResp;
    float grainChroma;
    float filmFade;
    float filmDust;
    float filmScratches;
    float filmBurn;
    float lightLeaks;
    float gateWeave;
    float filmFlicker;
    float vignetteAmount;
    float vignetteMidpoint;
    float chromaticAberration;
    float lensFlare;
    float motionBlur;
    float lensBlur;
    float tonalCompression;
    float vhsAnalog;
    float timeSeconds;
    uint frameIndex;
};

inline float cpHash12(float2 p) {
    float3 p3 = fract(float3(p.xyx) * 0.1031f);
    p3 += dot(p3, p3.yzx + 33.33f);
    return fract((p3.x + p3.y) * p3.z);
}

inline float cpNoise2(float2 p) {
    float2 i = floor(p);
    float2 f = fract(p);
    f = f * f * (3.0f - 2.0f * f);
    float a = cpHash12(i);
    float b = cpHash12(i + float2(1, 0));
    float c = cpHash12(i + float2(0, 1));
    float d = cpHash12(i + float2(1, 1));
    return mix(mix(a, b, f.x), mix(c, d, f.x), f.y);
}

kernel void cpPhysicalHalationKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant CPCineHalationUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float4 base = inTex.sample(s, uv);
    if (u.enabled == 0 || u.intensity <= 0.001f) {
        outTex.write(base, gid);
        return;
    }

    float2 texel = 1.0f / float2(w, h);
    float rPx = clamp(u.radius, 0.5f, 32.0f);
    float3 scatter = float3(0.0f);
    float totalW = 0.0f;

    // Amostragem multi-anel exponencial simulando retroespalhamento na base da película
    for (int ring = 1; ring <= 4; ring++) {
        float dist = rPx * float(ring) * (0.4f + u.dispersion * 0.85f);
        float wRing = exp(-float(ring) * (1.25f - u.softness * 0.75f));
        for (int k = 0; k < 6; k++) {
            float ang = float(k) * 1.0471975f + float(ring) * 0.35f;
            float2 off = float2(cos(ang), sin(ang)) * dist * texel;
            float3 samp = inTex.sample(s, uv + off).rgb;
            float luma = dot(samp, float3(0.2126f, 0.7152f, 0.0722f));
            float mask = smoothstep(u.threshold - 0.15f * u.softness, u.threshold + 0.12f, luma);
            scatter += samp * mask * wRing;
            totalW += wRing;
        }
    }
    scatter /= max(totalW, 1.0f);

    // Cor física da halação (vermelho-laranja ajustável por colorHue)
    float hue = clamp(u.colorHue, 0.0f, 0.14f);
    float3 halationTint = float3(1.0f, clamp(0.18f + hue * 4.5f, 0.05f, 0.85f), clamp(0.04f + hue * 1.2f, 0.01f, 0.35f));
    float3 glowCol = scatter * halationTint * u.intensity * 1.85f;
    float3 screenAdded = 1.0f - (1.0f - clamp(base.rgb, 0.0f, 1.0f)) * (1.0f - clamp(glowCol, 0.0f, 0.95f));
    float3 finalRGB = mix(base.rgb, max(base.rgb + glowCol * 0.4f, screenAdded), clamp(u.mixAmount, 0.0f, 1.0f));
    outTex.write(float4(finalRGB, base.a), gid);
}

kernel void cpCinematographicEffectsKernel(
    texture2d<float, access::sample> inTex [[texture(0)]],
    texture2d<float, access::write> outTex [[texture(1)]],
    constant CPCineFilmUniforms &u [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    uint w = outTex.get_width(), h = outTex.get_height();
    if (gid.x >= w || gid.y >= h) return;
    constexpr sampler s(coord::normalized, address::clamp_to_edge, filter::linear);
    float2 uv = (float2(gid) + 0.5f) / float2(w, h);
    float2 texel = 1.0f / float2(w, h);

    // Gate Weave (oscilação mecânica sutil da janela do filme)
    float2 weaveUV = uv;
    if (u.gateWeave > 0.001f) {
        float wx = (cpNoise2(float2(u.timeSeconds * 7.3f, 1.0f)) - 0.5f) * 0.006f * u.gateWeave;
        float wy = (cpNoise2(float2(u.timeSeconds * 9.1f, 5.0f)) - 0.5f) * 0.006f * u.gateWeave;
        weaveUV = clamp(uv + float2(wx, wy), float2(0.0f), float2(1.0f));
    }

    // Aberração Cromática Lateral
    float4 base = inTex.sample(s, weaveUV);
    float3 rgb = base.rgb;
    if (u.chromaticAberration > 0.001f) {
        float2 dir = (weaveUV - 0.5f) * 0.015f * u.chromaticAberration;
        rgb.r = inTex.sample(s, weaveUV + dir).r;
        rgb.b = inTex.sample(s, weaveUV - dir).b;
    }

    // Motion Blur direcional / Lens Blur / Bloom / Glow / Black Mist / Diffusion / Soft Focus
    float totalGlow = u.bloomIntensity + u.glowIntensity + u.deepGlowIntensity + u.blackMist + u.diffusion + u.softFocus;
    if (totalGlow > 0.002f || u.motionBlur > 0.002f || u.lensBlur > 0.002f) {
        float3 accum = float3(0.0f);
        float blurRad = 2.0f + u.deepGlowIntensity * 14.0f + u.blackMist * 9.0f + u.softFocus * 7.0f + u.lensBlur * 11.0f + u.motionBlur * 10.0f;
        for (int i = 0; i < 8; i++) {
            float ang = float(i) * 0.785398f;
            float2 d = u.motionBlur > 0.02f ? float2(float(i - 4) * 0.35f, 0.0f) * blurRad * texel : float2(cos(ang), sin(ang)) * blurRad * texel;
            accum += inTex.sample(s, clamp(weaveUV + d, 0.0f, 1.0f)).rgb;
        }
        accum *= 0.125f;

        float lumaA = dot(accum, float3(0.2126f, 0.7152f, 0.0722f));
        float hiBloom = smoothstep(0.55f, 0.98f, lumaA);
        rgb += accum * hiBloom * (u.bloomIntensity * 0.65f + u.glowIntensity * 0.55f + u.deepGlowIntensity * 0.85f);

        if (u.blackMist > 0.001f || u.diffusion > 0.001f) {
            float mistStrength = clamp(u.blackMist * 0.45f + u.diffusion * 0.4f, 0.0f, 0.7f);
            rgb = mix(rgb, max(rgb, accum * 1.05f), mistStrength * smoothstep(0.25f, 0.95f, lumaA));
        }
        if (u.softFocus > 0.001f) {
            rgb = mix(rgb, accum, clamp(u.softFocus * 0.55f, 0.0f, 0.65f));
        }
        if (u.lensBlur > 0.001f) {
            float edgeBlur = smoothstep(0.25f, 0.85f, length(weaveUV - 0.5f) * 1.4f);
            rgb = mix(rgb, accum, clamp(u.lensBlur * edgeBlur, 0.0f, 0.9f));
        }
        if (u.motionBlur > 0.001f) {
            rgb = mix(rgb, accum, clamp(u.motionBlur * 0.6f, 0.0f, 0.75f));
        }
    }

    // Lens Flare anamórfico & poligonal
    if (u.lensFlare > 0.001f) {
        float streak = exp(-abs(weaveUV.y - 0.5f) * 16.0f) * exp(-abs(weaveUV.x - 0.5f) * 2.5f);
        float ghost = smoothstep(0.18f, 0.0f, length((1.0f - weaveUV) - float2(0.35f, 0.4f)));
        rgb += float3(0.28f, 0.55f, 1.0f) * streak * u.lensFlare * 0.45f + float3(0.95f, 0.65f, 0.35f) * ghost * u.lensFlare * 0.25f;
    }

    // Light Leaks & Film Burn
    if (u.lightLeaks > 0.001f) {
        float leak = exp(-length(weaveUV - float2(0.08f, 0.22f)) * 3.5f);
        rgb += float3(1.0f, 0.38f, 0.12f) * leak * u.lightLeaks * 0.75f;
    }
    if (u.filmBurn > 0.001f) {
        float b = smoothstep(0.55f, 0.0f, length(weaveUV - float2(0.9f, 0.85f)) + cpNoise2(weaveUV * 6.0f) * 0.25f);
        rgb += float3(1.0f, 0.5f, 0.15f) * b * u.filmBurn;
    }

    // Tonal Compression & Film Fade
    if (u.tonalCompression > 0.001f) {
        rgb = mix(rgb, rgb / (1.0f + rgb * 0.45f) * 1.25f, clamp(u.tonalCompression, 0.0f, 1.0f));
    }
    if (u.filmFade > 0.001f) {
        float lift = u.filmFade * 0.09f;
        rgb = rgb * (1.0f - lift) + float3(lift, lift * 0.98f, lift * 1.04f);
    }

    // Film Flicker
    if (u.filmFlicker > 0.001f) {
        float fl = 1.0f + (cpHash12(float2(float(u.frameIndex), 17.0f)) - 0.5f) * 0.14f * u.filmFlicker;
        rgb *= fl;
    }

    // Film Dust & Scratches
    if (u.filmDust > 0.001f) {
        float speck = step(1.0f - u.filmDust * 0.004f, cpHash12(floor(weaveUV * 240.0f) + float2(float(u.frameIndex))));
        rgb = mix(rgb, float3(0.95f), speck * 0.55f);
    }
    if (u.filmScratches > 0.001f) {
        float sx = abs(weaveUV.x - fract(cpHash12(float2(float(u.frameIndex / 3u), 2.0f))));
        float line = smoothstep(0.002f, 0.0f, sx) * step(0.45f, cpNoise2(weaveUV * 25.0f));
        rgb = mix(rgb, float3(0.88f), line * u.filmScratches * 0.65f);
    }

    // VHS / CRT Analógico
    if (u.vhsAnalog > 0.001f) {
        float scan = 0.90f + 0.10f * sin(weaveUV.y * float(h) * 1.5f);
        rgb *= mix(1.0f, scan, u.vhsAnalog);
    }

    // Vinheta natural cos⁴θ
    if (abs(u.vignetteAmount) > 0.001f) {
        float d = length(weaveUV - 0.5f) * 1.414f;
        float vMask = smoothstep(u.vignetteMidpoint * 0.7f, 1.35f, d);
        rgb *= clamp(1.0f - u.vignetteAmount * vMask, 0.15f, 1.4f);
    }

    // Grão orgânico com resposta por luminância e variação temporal
    if (u.grainIntensity > 0.001f) {
        float scale = max(u.grainSize, 0.35f);
        float2 gCoord = floor(float2(gid) / scale) + float2(float(u.frameIndex % 1024u) * 13.7f);
        float nL = (cpHash12(gCoord) + cpHash12(gCoord * 1.37f + 7.1f)) - 1.0f;
        float nR = cpHash12(gCoord + 19.3f) - 0.5f;
        float nB = cpHash12(gCoord + 43.1f) - 0.5f;
        float lum = dot(clamp(rgb, 0.0f, 1.0f), float3(0.2126f, 0.7152f, 0.0722f));
        float bell = 1.0f - pow(abs(lum - 0.45f) * 1.8f, 2.0f) * u.grainLumaResp;
        float3 grainVec = float3(nL + nR * u.grainChroma, nL, nL + nB * u.grainChroma);
        rgb += grainVec * (u.grainIntensity * 0.12f * clamp(bell, 0.2f, 1.0f));
    }

    outTex.write(float4(max(rgb, float3(0.0f)), base.a), gid);
}

kernel void cpLightTrailsAccumulateKernel(
    texture2d<float, access::read> currentFrame [[texture(0)]],
    texture2d<float, access::read> prevAccum [[texture(1)]],
    texture2d<float, access::write> outAccum [[texture(2)]],
    constant float &decay [[buffer(0)]],
    uint2 gid [[thread_position_in_grid]]
) {
    if (gid.x >= outAccum.get_width() || gid.y >= outAccum.get_height()) return;
    float4 cur = currentFrame.read(gid);
    float4 prev = prevAccum.read(gid) * clamp(decay, 0.75f, 0.998f);
    outAccum.write(max(cur, prev), gid);
}
