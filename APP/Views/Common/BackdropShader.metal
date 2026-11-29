#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

[[ stitchable ]] half4 backdrop(
    float2 position,
    half4 color,
    float2 size,
    float time,
    float3 topColor,
    float3 bottomColor,
    float3 accent,
    float intensity
) {
    float2 p = position / max(size, float2(1.0));
    p.y = 1.0 - p.y;

    float3 base = mix(topColor, bottomColor, smoothstep(0.0, 1.0, p.y));
    float3 result = base;

    float2 glowA = float2(0.24, 0.26);
    float dA = length((p - glowA) * float2(1.0, 1.25));
    result += accent * smoothstep(0.55, 0.0, dA) * 0.10;

    float2 glowB = float2(0.82, 0.58);
    float dB = length((p - glowB) * float2(1.0, 1.2));
    result += float3(0.15, 0.65, 0.95) * smoothstep(0.48, 0.0, dB) * 0.055;

    float2 glowC = float2(0.55, 0.92);
    float dC = length((p - glowC) * float2(1.0, 1.4));
    result += accent * smoothstep(0.45, 0.0, dC) * 0.06;

    for (int i = 0; i < 5; ++i) {
        float fi = float(i);
        float row = 0.14 + fi * 0.17;
        float amp = 0.010 + fi * 0.004;
        float speed = 0.30 + fi * 0.045;
        float y = row
            + sin(p.x * 6.1 + time * speed + fi * 1.7) * amp
            + sin(p.x * 2.2 - time * speed * 0.7 + fi * 0.9) * amp * 0.55;
        float line = smoothstep(0.016, 0.0, abs(p.y - y));
        result += mix(accent, float3(1.0), 0.25) * line * (0.030 + fi * 0.006);
    }

    for (int i = 0; i < 3; ++i) {
        float fi = float(i);
        float progress = fract(time * 0.10 + fi / 3.0);
        float2 center = float2(0.52, 0.64);
        float radius = 0.10 + progress * 0.46;
        float2 q = (p - center) * float2(1.0, 1.6);
        float ring = smoothstep(0.005, 0.0, abs(length(q) - radius));
        result += float3(1.0) * ring * 0.055 * (1.0 - progress);
    }

    result += float3(1.0) * smoothstep(0.45, 0.0, p.y) * 0.018;

    return half4(half3(result * intensity), 1.0h);
}
