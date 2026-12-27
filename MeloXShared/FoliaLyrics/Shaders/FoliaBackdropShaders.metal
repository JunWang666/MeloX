#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>

using namespace metal;

static inline float2 foliaRotate(float2 p, float angle) {
    float c = cos(angle);
    float s = sin(angle);
    return float2(p.x * c - p.y * s, p.x * s + p.y * c);
}

static inline float3 foliaSrgbToLinear(float3 c) {
    return pow(max(c, float3(0.0)), float3(2.2));
}

static inline float3 foliaLinearToSrgb(float3 c) {
    return pow(clamp(c, float3(0.0), float3(1.0)), float3(1.0 / 2.2));
}

static inline float3 foliaSoftScreen(float3 base, float3 add) {
    return 1.0 - (1.0 - base) * (1.0 - clamp(add, float3(0.0), float3(0.92)));
}

/// Folia "Latent" (隐现) backdrop: clean linear-light silk color blooms drifting
/// over deep velvety negative space with zero upscaled grain or muddy averaging.
[[ stitchable ]] half4 foliaLatentBackdrop(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float audioEnergy,
    float beatPulse,
    float4 c0,
    float4 c1,
    float4 c2,
    float4 c3,
    float4 c4,
    float4 c5
) {
    float2 safeSize = max(size, float2(1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;

    float2 p = uv - 0.5;
    p.x *= aspect;

    // Gentle low-frequency silk domain drift modulated softly by audio energy.
    float t = time * 0.16;
    float energy = clamp(audioEnergy, 0.0, 1.0);
    float pulse = clamp(beatPulse, 0.0, 1.0);
    float warpAmp = 0.13 + energy * 0.05 + pulse * 0.03;

    float2 q = p;
    q += warpAmp * float2(
        sin(q.y * 1.85 + t * 0.95) + 0.35 * cos(q.x * 2.2 - t * 0.61),
        cos(q.x * 1.75 - t * 0.78) + 0.35 * sin(q.y * 2.1 + t * 0.53)
    );
    q = foliaRotate(q, 0.14 * sin(t * 0.31));

    // Convert curated tonal roles into linear light so blending never turns gray/muddy.
    float3 l0 = foliaSrgbToLinear(c0.rgb); // Primary bloom
    float3 l1 = foliaSrgbToLinear(c1.rgb); // Secondary bloom
    float3 l2 = foliaSrgbToLinear(c2.rgb); // Airy highlight veil
    float3 l3 = foliaSrgbToLinear(c3.rgb); // Deep velvet base 1
    float3 l4 = foliaSrgbToLinear(c4.rgb); // Deep velvet base 2
    float3 l5 = foliaSrgbToLinear(c5.rgb); // Luminous ribbon accent

    // Clean deep velvety gradient field.
    float baseMix = smoothstep(0.0, 1.0, clamp(0.5 + 0.42 * q.x - 0.38 * q.y, 0.0, 1.0));
    float3 lin = mix(l3, l4, baseMix);

    // Three well-separated broad color pools composited in linear light via soft-screen.
    float2 a0 = float2(cos(t * 0.57 + 0.4) * 0.46 * aspect, sin(t * 0.43 + 0.2) * 0.34);
    float2 a1 = float2(sin(t * 0.49 + 2.3) * 0.48 * aspect, cos(t * 0.39 + 1.4) * 0.36);
    float2 a2 = float2(cos(t * 0.36 + 4.2) * 0.40 * aspect, sin(t * 0.51 + 3.5) * 0.32);

    float falloff = 1.85 - pulse * 0.16;
    float w0 = exp(-dot(q - a0, q - a0) * falloff);
    float w1 = exp(-dot(q - a1, q - a1) * (falloff * 1.06));
    float w2 = exp(-dot(q - a2, q - a2) * (falloff * 1.18));

    lin = foliaSoftScreen(lin, l0 * w0 * (0.62 + energy * 0.14 + pulse * 0.08));
    lin = foliaSoftScreen(lin, l1 * w1 * (0.52 + energy * 0.12));
    lin = foliaSoftScreen(lin, l2 * w2 * (0.36 + energy * 0.10 + pulse * 0.06));

    // Delicate diagonal silk sheen ribbon.
    float wave = sin(q.x * 1.9 + q.y * 1.35 - t * 0.65) * 0.5 + 0.5;
    float ribbon = wave * wave * wave;
    lin = foliaSoftScreen(lin, l5 * ribbon * (0.14 + energy * 0.09 + pulse * 0.07));

    // Gentle clean edge falloff without heavy dark vignette rings.
    float dist = length(uv - 0.5);
    float edge = smoothstep(1.08, 0.24, dist);
    lin *= mix(0.70, 1.02 + pulse * 0.04, edge);

    float3 col = foliaLinearToSrgb(lin);
    return half4(half3(col), half(1.0));
}

/// Folia "Fluid" (流光) backdrop: clean drifting aurora pools over deep tinted dark field.
[[ stitchable ]] half4 foliaFluidBackdrop(
    float2 position,
    half4 currentColor,
    float2 size,
    float time,
    float audioEnergy,
    float4 bg,
    float4 c0,
    float4 c1,
    float4 c2,
    float4 c3
) {
    float2 safeSize = max(size, float2(1.0));
    float2 uv = position / safeSize;
    float aspect = safeSize.x / safeSize.y;
    float2 p = uv - 0.5;
    p.x *= aspect;

    float t = time * 0.19;
    float energy = clamp(audioEnergy, 0.0, 1.0);
    float scale = 1.0 + energy * 0.14;

    float2 o0 = float2(cos(t * 0.68) * 0.42 * aspect, sin(t * 0.52) * 0.30);
    float2 o1 = float2(sin(t * 0.58 + 2.1) * 0.46 * aspect, cos(t * 0.47 + 1.0) * 0.34);
    float2 o2 = float2(cos(t * 0.44 + 4.2) * 0.38 * aspect, sin(t * 0.62 + 3.0) * 0.36);
    float2 o3 = float2(sin(t * 0.38 + 5.1) * 0.48 * aspect, cos(t * 0.51 + 4.3) * 0.28);

    float3 linBg = foliaSrgbToLinear(bg.rgb);
    float3 lin = linBg * mix(0.58, 0.85, clamp(0.5 - 0.4 * uv.y + 0.25 * uv.x, 0.0, 1.0));

    float r0 = exp(-dot(p - o0, p - o0) * (2.35 / scale));
    float r1 = exp(-dot(p - o1, p - o1) * (2.65 / scale));
    float r2 = exp(-dot(p - o2, p - o2) * (2.95 / scale));
    float r3 = exp(-dot(p - o3, p - o3) * (3.15 / scale));

    lin = foliaSoftScreen(lin, foliaSrgbToLinear(c0.rgb) * r0 * (0.56 + energy * 0.14));
    lin = foliaSoftScreen(lin, foliaSrgbToLinear(c1.rgb) * r1 * (0.48 + energy * 0.12));
    lin = foliaSoftScreen(lin, foliaSrgbToLinear(c2.rgb) * r2 * (0.40 + energy * 0.10));
    lin = foliaSoftScreen(lin, foliaSrgbToLinear(c3.rgb) * r3 * (0.34 + energy * 0.09));

    // Gentle edge falloff.
    float dist = length(uv - 0.5);
    lin *= mix(0.74, 1.0, smoothstep(1.05, 0.25, dist));

    float3 col = foliaLinearToSrgb(lin);
    return half4(half3(col), half(1.0));
}
