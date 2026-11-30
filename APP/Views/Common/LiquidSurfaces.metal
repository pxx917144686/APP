#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static void waterStop(float u, thread float3 &rgb, thread float &alpha, float4 accent, float4 cyan) {
    float4 c;
    if (u < 0.25) {
        c = mix(float4(accent.rgb, 0.0), float4(accent.rgb, 0.24), u / 0.25);
    } else if (u < 0.50) {
        c = mix(float4(accent.rgb, 0.24), float4(1.0, 1.0, 1.0, 0.20), (u - 0.25) / 0.25);
    } else if (u < 0.75) {
        c = mix(float4(1.0, 1.0, 1.0, 0.20), float4(cyan.rgb, 0.14), (u - 0.50) / 0.25);
    } else {
        c = mix(float4(cyan.rgb, 0.14), float4(accent.rgb, 0.0), (u - 0.75) / 0.25);
    }
    rgb = c.rgb * c.a;
    alpha = c.a;
}

[[ stitchable ]] half4 helixDots(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float count,
    float amplitude,
    float dotSize,
    float4 tint,
    float4 dimTint
) {
    float cell = size.x / max(count, 1.0);
    float index = floor(position.x / max(cell, 1.0));
    float phase = fract(time * 0.22 + index * 0.1);
    float offset = sin(phase * 6.2831853) * amplitude;
    float localX = fmod(position.x, cell) - cell * 0.5;
    float localY = position.y - size.y * 0.5;
    float radius = max(dotSize * 0.5, 0.5);
    float d1 = length(float2(localX, localY - offset));
    float d2 = length(float2(localX, localY + offset));
    float a1 = 1.0 - smoothstep(radius - 0.5, radius + 0.5, d1);
    float a2 = 1.0 - smoothstep(radius - 0.5, radius + 0.5, d2);
    half4 chosen = a1 >= a2 ? half4(tint) : half4(dimTint);
    return half4(chosen.rgb, chosen.a * max(a1, a2));
}

[[ stitchable ]] half4 shimmerSweep(
    float2 position,
    half4 color,
    float2 size,
    float time
) {
    float2 s = max(size, float2(1.0, 1.0));
    float coord = position.x / s.x + position.y / s.y * 0.35;
    float head = fract(time * 0.55) * 1.7 - 0.35;
    float d = abs(coord - head);
    float intensity = smoothstep(0.20, 0.0, d) * 0.32;
    return half4(color.rgb + half3(intensity), color.a);
}

[[ stitchable ]] half4 liquidWater(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float opacity,
    float4 accentColor,
    float4 cyanColor
) {
    float2 s = max(size, float2(1.0, 1.0));
    float2 p = position;
    float u01 = clamp(p.x / s.x, 0.0, 1.0);

    float3 gRGB = float3(0.0);
    float gA = 0.0;
    waterStop(u01, gRGB, gA, accentColor, cyanColor);

    float3 rgb = float3(0.0);
    float alpha = 0.0;

    for (int i = 0; i < 5; i++) {
        float fi = float(i);
        float base = s.y * (0.14 + fi * 0.17);
        float amp = 10.0 + fi * 4.0;
        float speed = 0.30 + fi * 0.045;

        float y = base
            + sin(u01 * 6.1 + time * speed + fi * 1.7) * amp
            + sin(u01 * 2.2 - time * speed * 0.7 + fi * 0.9) * amp * 0.55;

        float d = abs(p.y - y);
        float w = 1.4 + fi * 0.45;
        float halo = w * 4.5;
        float mid = w * 2.0;
        float core = w * 0.5;

        float coverage = 0.10 * exp(-(d * d) / (2.0 * halo * halo))
            + 0.18 * exp(-(d * d) / (2.0 * mid * mid))
            + 1.00 * exp(-(d * d) / (2.0 * core * core));
        coverage = saturate(coverage);

        rgb += gRGB * coverage;
        alpha += gA * coverage;
    }

    rgb *= opacity;
    alpha = saturate(alpha * opacity);
    rgb = min(rgb, float3(alpha));
    return half4(half3(rgb), half(alpha));
}

[[ stitchable ]] half4 hdrHighlight(
    float2 position,
    half4 color,
    float headroom,
    float intensity
) {
    float3 rgb = float3(color.rgb);
    float luminance = dot(rgb, float3(0.2126, 0.7152, 0.0722));
    float mask = smoothstep(0.52, 0.96, luminance);
    float3 boosted = rgb * headroom;
    return half4(half3(mix(rgb, boosted, mask * intensity)), color.a);
}
