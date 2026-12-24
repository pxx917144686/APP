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

[[ stitchable ]] float2 lensBulge(
    float2 position,
    float2 size,
    float cornerRadius,
    float rim,
    float strength
) {
    if (size.x < 1.0 || size.y < 1.0) {
        return position;
    }
    float r = max(cornerRadius, 0.0);
    float2 halfSize = size * 0.5;
    float2 rel = position - halfSize;
    float2 absRel = abs(rel);

    float2 cornerCenter = max(halfSize - r, float2(0.0));
    float2 d = absRel - cornerCenter;
    float sd = length(max(d, float2(0.0))) + min(max(d.x, d.y), 0.0) - r;

    float2 n;
    if (d.x > 0.0 && d.y > 0.0) {
        n = (length(d) > 1e-4 ? normalize(d) : float2(0.7071)) * sign(rel);
    } else if (d.x > d.y) {
        n = float2(sign(rel.x), 0.0);
    } else {
        n = float2(0.0, sign(rel.y));
    }

    float band = max(rim, 0.5);
    float t = 1.0 - smoothstep(0.0, band, -sd);
    return position + n * (t * strength);
}

