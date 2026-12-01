#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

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
