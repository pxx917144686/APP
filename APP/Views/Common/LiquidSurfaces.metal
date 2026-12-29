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


#define kGlassExpansion 1.516390f

static inline float glassUnit(float value) {
    return clamp(value, 0.0, 1.0);
}

static inline float3 glassCorner(float2 p, float2 halfSize, float radius) {
    float r = max(radius, 0.001);
    float extent = r * kGlassExpansion;
    float2 circle = clamp((kGlassExpansion - halfSize / r) / (kGlassExpansion - 1.0), 0.0, 1.0);
    float inset = mix(extent, r, max(circle.x, circle.y));
    float2 q = p - halfSize + inset;
    float2 u = max(float2(0.0), (p - halfSize + extent) / extent);
    float along = length(u);
    float high = max(u.x, u.y);
    float t = high > 0.0 ? min(u.x, u.y) / high : 0.0;
    float ease = (((-0.5398552 * t + 1.8142069) * t - 1.9336953) * t + 0.3369532) * t + 0.4460091;
    float smooth_ = along + 1.0 - 1.0 / (1.0 - t * t * glassUnit(along) * ease);
    float round_ = length(max(kGlassExpansion * u - (kGlassExpansion - 1.0), float2(0.0))) / kGlassExpansion
        + 1.0 - 1.0 / kGlassExpansion;
    float2 blended = mix(float2(smooth_), float2(round_), circle);
    float turn = u.y > u.x ? 1.0 : -1.0;
    float contour = mix(blended.x, blended.y, glassUnit(0.5 - turn + turn * t)) - 1.0;
    float2 outside = max(float2(0.0), q);
    float2 normal = dot(outside, outside) > 0.0
        ? normalize(outside)
        : (q.x > q.y ? float2(1.0, 0.0) : float2(0.0, 1.0));
    return float3(min(max(q.x, q.y), 0.0) + extent * contour, normal);
}

static inline float3 glassField(float2 position, float2 size, float cornerRadius) {
    float2 local = position - size * 0.5;
    float2 side = float2(local.x < 0.0 ? -1.0 : 1.0, local.y < 0.0 ? -1.0 : 1.0);
    float3 shape = glassCorner(abs(local), size * 0.5, cornerRadius);
    return float3(shape.x, shape.yz * side);
}

static inline float glassFalloff(float z) {
    z = clamp(z, -2.0, 2.0);
    float s = z * z;
    return glassUnit(0.5 + z * ((((-0.0005269 * s + 0.0076296) * s - 0.0482727) * s + 0.1836938) * s - 0.565899));
}

static inline float glassShine(float value, float amount) {
    float denominator = (1.0 - value) * (1.0 / max(amount, 1e-4) - 2.0) + 1.0;
    return value / max(denominator, 1e-4);
}

static inline float glassLobe(float depth, float height, float cosine, float facing, bool hard, float pixel) {
    float t = glassUnit(depth / height);
    float band = hard ? mix(t < 1.0 ? 1.0 : 0.0, 1.0 - t, 0.75) : 1.0 - t;
    band *= glassUnit(depth / pixel + 0.5) * glassUnit((height - depth) / pixel + 0.5);
    return band * glassUnit((facing - cosine) / max(1.0 - cosine, 1e-4));
}

static inline float glassRim(float distance, float2 normal, float amount, float height,
                             float spread, float offset, float pixel) {
    if (height <= 0.0) {
        return 0.0;
    }
    float shifted = distance + offset;
    float depth = -shifted;
    bool stroke = offset < 0.0 && abs(height + offset) < 0.001;
    float covered = glassUnit(0.5 - distance / pixel);
    float radial = 1.0;
    float inner = 1.0 - covered;
    if (!stroke) {
        float t = 1.0 - glassUnit(depth / height);
        radial = mix(t != 0.0 ? 1.0 : 0.0, t, 0.75);
        inner = glassUnit((shifted + height) / pixel + 0.5);
    }
    float envelope = radial * inner * glassUnit(depth / pixel + 0.5);
    float cosine = cos(spread);
    float2 lobes = clamp((float2(normal.x, -normal.x) - cosine) / max(1.0 - cosine, 1e-4), 0.0, 1.0) * envelope;
    return glassShine(lobes.x, amount) + glassShine(lobes.y, amount);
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
    float3 shape = glassField(position, size, cornerRadius);
    if (shape.x >= 0.0) {
        return position;
    }
    float depth = -shape.x;
    float s = glassUnit(depth / max(rim, 0.5));
    float bend = 1.0 - sqrt((2.0 - s) * s);
    return position + shape.yz * (bend * strength);
}

[[ stitchable ]] half4 glassRecipeSurface(
    float2 position,
    half4 color,
    float2 size,
    float cornerRadius,
    float pixel,
    float4 rimParams,
    float4 highlightParams,
    float4 misc,
    float4 ringParams,
    float4 tintParams
) {
    if (size.x < 1.0 || size.y < 1.0 || color.a <= 0.0) {
        return color;
    }
    float safePixel = max(pixel, 0.0001);
    float3 shape = glassField(position, size, cornerRadius);
    float distance = shape.x;
    float2 normal = shape.yz;
    float covered = glassUnit(0.5 - distance / safePixel);
    if (covered <= 0.0) {
        return color;
    }

    float3 rgb = float3(color.rgb);
    float intensity = clamp(misc.z, 0.0, 1.5);

    float ringOpacity = ringParams.x;
    if (ringOpacity > 0.0) {
        float ringBlur = max(ringParams.z, 0.001);
        float shifted = glassField(position - float2(0.0, ringParams.w), size, cornerRadius).x;
        float d = shifted / ringBlur;
        float band = glassUnit(
            glassFalloff(d * 0.70710678) -
            glassFalloff((d + ringParams.y / ringBlur) * 0.70710678)
        );
        rgb *= 1.0 - ringOpacity * band * covered;
    }

    float rimHeight = rimParams.y;
    if (rimHeight > 0.0) {
        float hairline = glassUnit(
            glassRim(distance, normal, rimParams.x, rimHeight, rimParams.z, rimParams.w, safePixel)
        );
        float bias = misc.y;
        rgb = rgb * (1.0 + bias * hairline * (3.0 - 2.0 * rgb));
        rgb = rgb + (float3(1.0) - rgb) * (hairline * 0.55 * intensity);
    }

    float hiAmount = highlightParams.x;
    if (hiAmount > 0.0 && distance < safePixel) {
        float cosine = cos(highlightParams.y);
        float soft = cos(highlightParams.y * 0.65);
        float light = 0.0;
        for (float up = -1.0; up < 2.0; up += 2.0) {
            light += glassShine(glassLobe(-distance, 1.0, cosine, normal.y * up, true, safePixel), 0.5);
            light += glassShine(glassLobe(-distance, 8.0, soft, normal.y * up, false, safePixel), 0.5 * 0.15);
        }
        light = glassUnit(light * hiAmount * intensity);
        float luma = dot(rgb, float3(0.2126, 0.7152, 0.0722));
        float3 vivid = highlightParams.z * (rgb - luma) + highlightParams.w * luma + float3(misc.x);
        rgb = mix(rgb, clamp(vivid, 0.0, 1.0), light);
    }

    float tintAmount = tintParams.x;
    if (tintAmount > 0.0) {
        rgb = mix(rgb, tintParams.yzw, glassUnit(tintAmount));
    }

    return half4(half3(clamp(rgb, 0.0, 1.0)), color.a);
}
