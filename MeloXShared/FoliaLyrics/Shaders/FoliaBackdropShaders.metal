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

static inline float foliaBayer4x4(int x, int y) {
    int idx = (y & 3) * 4 + (x & 3);
    const float table[16] = {
        0.0/16.0,  8.0/16.0,  2.0/16.0, 10.0/16.0,
       12.0/16.0,  4.0/16.0, 14.0/16.0,  6.0/16.0,
        3.0/16.0, 11.0/16.0,  1.0/16.0,  9.0/16.0,
       15.0/16.0,  7.0/16.0, 13.0/16.0,  5.0/16.0
    };
    return table[idx];
}

static inline float foliaLuma(float3 c) {
    return dot(c, float3(0.299, 0.587, 0.114));
}

/// Folia "Nomand" (漫游) optical layer shader:
/// 0 = Fluted Glass (纹理玻璃)
/// 1 = Halftone Dots (半调网点)
/// 2 = Ordered Dithering (像素抖动)
/// 3 = Lens Distortion (镜头畸变)
[[ stitchable ]] half4 foliaNomandLayer(
    float2 position,
    SwiftUI::Layer layer,
    float2 size,
    float time,
    float effectKind,
    float audioEnergy,
    float4 bgColor,
    float4 accentColor,
    float4 primaryColor
) {
    float2 safeSize = max(size, float2(1.0));
    float2 uv = position / safeSize;
    float energy = clamp(audioEnergy, 0.0, 1.0);
    float3 bg = bgColor.rgb;
    float3 accent = accentColor.rgb;
    float3 primary = primaryColor.rgb;

    if (effectKind < 0.5) {
        // Fluted Glass: vertical ribbed prism refraction with subtle chromatic split.
        float ribs = 22.0;
        float fluteX = uv.x * ribs + sin(time * 0.12) * 0.15;
        float phase = fract(fluteX) * 6.2831853 - 3.1415926;
        float refract = sin(phase) * (0.018 + energy * 0.008) * safeSize.x;
        float split = (0.0035 + energy * 0.002) * safeSize.x;

        float2 basePos = float2(clamp(position.x + refract, 0.0, safeSize.x), position.y);
        float blurY = 3.5;
        float3 sC = float3(
            float(layer.sample(float2(clamp(basePos.x + split, 0.0, safeSize.x), basePos.y)).r),
            float(layer.sample(basePos).g),
            float(layer.sample(float2(clamp(basePos.x - split, 0.0, safeSize.x), basePos.y)).b)
        );
        float3 sU = float3(layer.sample(float2(basePos.x, clamp(basePos.y - blurY, 0.0, safeSize.y))).rgb);
        float3 sD = float3(layer.sample(float2(basePos.x, clamp(basePos.y + blurY, 0.0, safeSize.y))).rgb);
        float3 col = sC * 0.56 + (sU + sD) * 0.22;

        float ridge = 1.0 - abs(fract(fluteX) - 0.5) * 2.0;
        float caustic = ridge * ridge * ridge * ridge;
        float shadow = smoothstep(0.0, 0.22, abs(fract(fluteX) - 0.5));
        col *= mix(0.76, 1.06, shadow);
        col += primary * caustic * (0.10 + energy * 0.05);
        return half4(half3(clamp(col, 0.0, 1.0)), half(1.0));
    } else if (effectKind < 1.5) {
        // Halftone Dots: hexagonal grid screen tinted with cover & accent hues.
        float cellSize = max(min(safeSize.x, safeSize.y) / 36.0, 6.0);
        float rowH = cellSize * 0.8660254;
        float row = floor(position.y / rowH);
        float xShift = fmod(abs(row), 2.0) * cellSize * 0.5;
        float2 cellOrigin = float2(floor((position.x - xShift) / cellSize) * cellSize + xShift, row * rowH);
        float2 cellCenter = cellOrigin + float2(cellSize * 0.5, rowH * 0.5);
        float2 clampedCenter = clamp(cellCenter, float2(0.0), safeSize);

        float3 sampled = float3(layer.sample(clampedCenter).rgb);
        float lum = clamp(foliaLuma(sampled) * 1.25 + energy * 0.08, 0.0, 1.0);
        float dist = length(position - cellCenter) / (cellSize * 0.52);
        float radius = clamp(0.18 + lum * 0.78, 0.0, 0.96);
        float dotMask = smoothstep(radius + 0.09, radius - 0.09, dist);

        float3 dotTint = mix(accent, sampled * 1.18, 0.62);
        float3 col = mix(bg * 0.85, dotTint, dotMask);
        return half4(half3(clamp(col, 0.0, 1.0)), half(1.0));
    } else if (effectKind < 2.5) {
        // Ordered Dithering: quantized pixel-art cells mapped across 4 tonal steps.
        float pixelSize = max(floor(min(safeSize.x, safeSize.y) / 96.0), 2.0);
        int gx = int(floor(position.x / pixelSize));
        int gy = int(floor(position.y / pixelSize));
        float2 cellPos = clamp((float2(float(gx), float(gy)) + 0.5) * pixelSize, float2(0.0), safeSize);

        float3 sampled = float3(layer.sample(cellPos).rgb);
        float lum = clamp(foliaLuma(sampled) * 1.15, 0.0, 1.0);
        float bayer = foliaBayer4x4(gx, gy) - 0.5;
        float stepped = clamp(floor((lum + bayer * 0.28) * 4.0) / 3.0, 0.0, 1.0);

        float3 rampA = mix(bg * 0.72, accent, smoothstep(0.0, 0.62, stepped));
        float3 rampB = mix(rampA, primary, smoothstep(0.55, 1.0, stepped));
        float3 col = mix(rampB, sampled, 0.34);
        return half4(half3(clamp(col, 0.0, 1.0)), half(1.0));
    } else {
        // Lens Distortion: radial cushion/barrel warp with smooth chromatic dispersion.
        float2 centered = uv - 0.5;
        float aspect = safeSize.x / safeSize.y;
        float2 p = float2(centered.x * aspect, centered.y);
        float r2 = dot(p, p);
        float bulge = 0.26 + 0.06 * sin(time * 0.35) + energy * 0.09;
        float warp = 1.0 + r2 * bulge;
        float disp = (0.018 + energy * 0.012) * r2;

        float2 uvR = (centered * (warp + disp)) / (1.0 + 0.28 * bulge) + 0.5;
        float2 uvG = (centered * warp) / (1.0 + 0.28 * bulge) + 0.5;
        float2 uvB = (centered * (warp - disp)) / (1.0 + 0.28 * bulge) + 0.5;

        float3 col = float3(
            float(layer.sample(clamp(uvR, float2(0.0), float2(1.0)) * safeSize).r),
            float(layer.sample(clamp(uvG, float2(0.0), float2(1.0)) * safeSize).g),
            float(layer.sample(clamp(uvB, float2(0.0), float2(1.0)) * safeSize).b)
        );

        float vignette = smoothstep(1.02, 0.22, length(p));
        col *= mix(0.66, 1.04, vignette);
        return half4(half3(clamp(col, 0.0, 1.0)), half(1.0));
    }
}
