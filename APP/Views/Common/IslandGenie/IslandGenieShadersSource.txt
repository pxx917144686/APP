#include <metal_stdlib>
using namespace metal;

struct IslandGenieUniforms {
    float4 frame;
    float4 base;
    float4 content;
    float4 funnel;
    float4 island;
    float4 effect;
    float4 shade;
    float4 texture;
    float4 aura;
    float4 ripple;
    float4 wave;
    float4 light;
    float4 shadow;
};

struct IslandGenieVertexOut {
    float4 position [[position]];
    float2 point;
};

struct IslandGenieFunnelRow {
    float center;
    float halfWidth;
    float slope;
};

struct IslandGenieRippleWave {
    float2 position;
    float amount;
};

struct IslandGenieAura {
    float3 glow;
    float glowAlpha;
    float3 rim;
};

static inline float islandGenieRoundedBox(float2 p, float2 halfSize, float radius) {
    float2 q = abs(p) - halfSize + radius;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius;
}

static inline float islandGenieGaussianEdge(float d, float sigma) {
    return 1.0 / (1.0 + exp(min(1.702 * d / max(sigma, 0.001), 80.0)));
}

static inline float islandGenieSmoothUnion(float a, float b, float k) {
    if (k <= 0.0001) {
        return min(a, b);
    }
    float h = max(k - abs(a - b), 0.0) / k;
    return min(a, b) - h * h * h * k * (1.0 / 6.0);
}

static inline IslandGenieFunnelRow islandGenieFunnelRow(float y, float side, constant IslandGenieUniforms &u) {
    float span = max(u.funnel.w, 1.0);
    float s = clamp((y - u.funnel.x) / span, 0.0, 1.0);
    float profile = s * s * (3.0 - 2.0 * s);
    float pinch = (1.0 - profile) * u.funnel.z;
    float dPinch = -6.0 * s * (1.0 - s) / span * u.funnel.z;
    IslandGenieFunnelRow row;
    row.halfWidth = max(mix(u.base.z, u.funnel.y, pinch), 0.5);
    row.center = mix(u.base.x, u.island.x, pinch);
    row.slope = (u.island.x - u.base.x) * dPinch + side * (u.funnel.y - u.base.z) * dPinch;
    return row;
}

static inline IslandGenieFunnelRow islandGenieFunnelRowAt(float2 p, constant IslandGenieUniforms &u) {
    float side = p.x >= mix(u.base.x, u.island.x, u.funnel.z * 0.5) ? 1.0 : -1.0;
    IslandGenieFunnelRow row = islandGenieFunnelRow(p.y, side, u);
    side = p.x >= row.center ? 1.0 : -1.0;
    return islandGenieFunnelRow(p.y, side, u);
}

static inline float islandGenieCardDistance(float2 p, IslandGenieFunnelRow row, constant IslandGenieUniforms &u) {
    float visibleTop = max(u.content.x, u.content.w);
    float bottom = u.content.y;
    float visibleSpan = bottom - visibleTop;
    float dx = (abs(p.x - row.center) - row.halfWidth) * rsqrt(1.0 + row.slope * row.slope);
    float dy = max(visibleTop - p.y, p.y - bottom);
    float radius = max(min(u.base.w, min(row.halfWidth, visibleSpan * 0.5)), 0.0);
    float2 q = float2(dx, dy) + radius;
    return visibleSpan > 0.5 ? length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - radius : 100000.0;
}

static inline float islandGenieUnstretch(float h, float a) {
    if (a < 0.001) {
        return h;
    }
    float b = 1.0 + a;
    return (b - sqrt(max(b * b - 4.0 * a * h, 0.0))) / (2.0 * a);
}

static inline IslandGenieRippleWave islandGenieRippleWave(float2 position, float4 origin, float4 wave) {
    float2 delta = position - origin.xy;
    float dist = length(delta);
    float time = max(origin.z - dist / max(wave.w, 1.0), 0.0);
    float amount = sin(wave.y * time) * exp(-wave.z * time) * origin.w;
    float2 n = dist > 0.001 ? delta / dist : float2(0.0);
    IslandGenieRippleWave result;
    result.position = position + n * wave.x * amount;
    result.amount = amount;
    return result;
}

static inline float3 islandGenieAuraPalette(float t) {
    const float3 stops[5] = {
        float3(1.00, 0.62, 0.42),
        float3(1.00, 0.42, 0.66),
        float3(0.72, 0.45, 1.00),
        float3(0.33, 0.58, 1.00),
        float3(0.40, 0.88, 1.00)
    };
    float f = fract(t) * 5.0;
    int i = int(floor(f)) % 5;
    float x = fract(f);
    x = x * x * (3.0 - 2.0 * x);
    return mix(stops[i], stops[(i + 1) % 5], x);
}

static inline IslandGenieAura islandGenieAura(float2 pixel, float dIsland, constant IslandGenieUniforms &u) {
    IslandGenieAura aura;
    aura.glow = float3(0.0);
    aura.glowAlpha = 0.0;
    aura.rim = float3(0.0);
    if (u.aura.x <= 0.001) {
        return aura;
    }
    float2 rel = (pixel - u.island.xy) / max(u.island.zw, float2(1.0));
    float angle = atan2(rel.y, rel.x);
    float t = u.aura.y;
    float flow = angle / 6.28318530718 + t * 0.16 + 0.07 * sin(angle * 2.0 - t * 1.6);
    float3 tint = islandGenieAuraPalette(flow);
    float3 accent = u.light.yzw;
    float accentWeight = saturate(dot(accent, accent));
    tint = mix(tint, accent, 0.65 * accentWeight);
    float pulse = 0.72 + 0.28 * sin(angle * 3.0 + t * 2.2);
    float reach = max(u.texture.w, 1.0);
    float outside = max(dIsland, 0.0);
    float limit = 1.0 - smoothstep(36.0, 48.0, outside);
    float core = exp(-pow(outside / (reach * 0.45), 2.0));
    float bloom = exp(-outside / reach) * 0.5;
    aura.glowAlpha = saturate(u.aura.x * (core * 0.8 + bloom) * pulse * limit);
    aura.glow = mix(tint, float3(1.0), core * 0.3) * aura.glowAlpha;
    float rim = smoothstep(-2.0, 0.0, dIsland) * (1.0 - smoothstep(0.0, 1.0, dIsland));
    aura.rim = mix(tint, float3(1.0), 0.3) * rim * u.aura.x * (0.55 + 0.45 * pulse);
    return aura;
}

static inline float4 islandGenieSampleBlurred(texture2d<float> content, sampler linearSampler, float2 uv, float lod, float blur, float2 size) {
    float4 base = content.sample(linearSampler, uv, level(lod));
    if (blur <= 0.05) {
        return base;
    }
    float2 texelStep = exp2(lod) / size;
    float4 blurred = base;
    for (int i = 0; i < 6; i++) {
        float angle = float(i) * 2.39996323 + 0.7;
        float reach = sqrt((float(i) + 0.5) / 6.0) * 1.6;
        blurred += content.sample(linearSampler, uv + float2(cos(angle), sin(angle)) * reach * texelStep, level(lod));
    }
    return mix(base, blurred / 7.0, smoothstep(0.05, 1.0, blur));
}

vertex IslandGenieVertexOut islandGenieVertex(uint vid [[vertex_id]], constant IslandGenieUniforms &u [[buffer(0)]]) {
    float2 uv = float2(float((vid << 1) & 2), float(vid & 2));
    IslandGenieVertexOut out;
    out.position = float4(uv * float2(2.0, -2.0) + float2(-1.0, 1.0), 0.0, 1.0);
    out.point = uv * u.frame.xy;
    return out;
}

fragment float4 islandGenieFragment(
    IslandGenieVertexOut in [[stage_in]],
    constant IslandGenieUniforms &u [[buffer(0)]],
    texture2d<float> content [[texture(0)]],
    sampler linearSampler [[sampler(0)]]
) {
    float2 pixel = in.point;
    float2 p = pixel;
    float rippleLight = 0.0;
    if (u.ripple.w > 0.001) {
        IslandGenieRippleWave wave = islandGenieRippleWave(pixel, u.ripple, u.wave);
        p = wave.position;
        rippleLight = u.light.x * wave.amount;
    }
    float scale = u.frame.z;
    float top = u.content.x;
    float bottom = u.content.y;
    float visibleTop = max(top, u.content.w);
    IslandGenieFunnelRow row = islandGenieFunnelRowAt(p, u);
    float dCard = islandGenieCardDistance(p, row, u);
    float presence = u.shade.w;
    float2 islandHalf = u.island.zw * presence;
    float dIsland = islandGenieRoundedBox(pixel - u.island.xy, islandHalf, islandHalf.y) + (1.0 - presence) * 2.0;
    IslandGenieAura aura = islandGenieAura(pixel, dIsland, u);
    float d = islandGenieSmoothUnion(dIsland, dCard, u.effect.x);
    float coverage = saturate(0.5 - d * scale);
    float cardCover = saturate(0.5 - dCard * scale);
    float islandCover = saturate(0.5 - dIsland * scale);
    float height = max(bottom - top, 0.001);
    float v = islandGenieUnstretch(saturate((p.y - top) / height), u.content.z);
    float2 uv = float2((p.x - row.center) / (2.0 * row.halfWidth) + 0.5, v);
    float2 texel = uv * u.texture.xy;
    float2 gx = dfdx(texel);
    float2 gy = dfdy(texel);
    float baseLod = 0.5 * log2(max(max(dot(gx, gx), dot(gy, gy)), 1.0));
    float2 shadowPoint = p - u.shadow.yz;
    float dShadow = islandGenieCardDistance(shadowPoint, islandGenieFunnelRowAt(shadowPoint, u), u);
    float shadow = u.shade.z * islandGenieGaussianEdge(dShadow, u.shadow.x);
    float opacity = u.aura.z;
    if (coverage <= 0.0) {
        return float4(aura.glow, saturate(shadow + aura.glowAlpha * 0.4)) * opacity;
    }
    float cardWeight = cardCover * (1.0 - islandCover);
    float clipFade = mix(1.0, smoothstep(visibleTop - 2.0, visibleTop + 10.0, p.y), u.funnel.z);
    float3 color = float3(0.0);
    if (cardWeight > 0.0) {
        float proximity = 1.0 - smoothstep(0.0, u.texture.z, dIsland);
        float blur = u.effect.y * proximity * proximity;
        float4 base = islandGenieSampleBlurred(content, linearSampler, uv, baseLod + blur, blur, u.texture.xy);
        float melt = u.effect.z > 0.01 ? mix(1.0, smoothstep(0.0, u.effect.z, dIsland), u.shade.y) : 1.0;
        float light = (1.0 - u.shade.x) * (1.0 - u.effect.w) * melt * u.frame.w;
        color = base.rgb * light * cardWeight;
        color = max(color + rippleLight * cardWeight, float3(0.0));
    }
    color += aura.rim * coverage * (1.0 - cardWeight);
    float outer = 1.0 - coverage;
    color += aura.glow * outer;
    float alpha = coverage + saturate(shadow + aura.glowAlpha * 0.4) * outer;
    color *= mix(1.0, clipFade, cardWeight);
    alpha = mix(alpha, alpha * clipFade, cardWeight);
    return float4(min(color, float3(alpha)), alpha) * opacity;
}
