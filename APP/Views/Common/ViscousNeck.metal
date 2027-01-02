#include <metal_stdlib>
#include <SwiftUI/SwiftUI_Metal.h>
using namespace metal;

static inline float sdEllip(float2 p, float2 r) {
    float k0 = length(p / r);
    float k1 = length(p / (r * r));
    return k0 * (k0 - 1.0) / max(k1, 0.0001);
}

[[ stitchable ]] half4 viscousNeck(
    float2 position,
    half4 color,
    float2 size,
    float2 pillCenter,
    float pillRx,
    float pillRy,
    float2 dropletCenter,
    float dropRx,
    float dropRy,
    float dropAngle,
    float k,
    float4 tint
) {
    float2 p = position.xy;
    float aa = 1.5;

    float dp = sdEllip(p - pillCenter, float2(pillRx, pillRy));
    float2 pd = p - dropletCenter;
    float ca = cos(dropAngle), sa = sin(dropAngle);
    float2 pr = float2(pd.x * ca + pd.y * sa, -pd.x * sa + pd.y * ca);
    float dd = sdEllip(pr, float2(dropRx, dropRy));

    float kk = max(k, 0.001);
    float h = clamp(0.5 + 0.5 * (dd - dp) / kk, 0.0, 1.0);
    float d = mix(dd, dp, h) - kk * h * (1.0 - h);

    float web = (1.0 - smoothstep(-aa, aa, d)) * step(0.5, min(dp, dd));

    if (web <= 0.001) {
        float2 ps = p + float2(0.0, 6.0);
        float dps = sdEllip(ps - pillCenter, float2(pillRx, pillRy));
        float2 pds = ps - dropletCenter;
        float2 prs = float2(pds.x * ca + pds.y * sa, -pds.x * sa + pds.y * ca);
        float dds = sdEllip(prs, float2(dropRx, dropRy));
        float hs = clamp(0.5 + 0.5 * (dds - dps) / kk, 0.0, 1.0);
        float ds = mix(dds, dps, hs) - kk * hs * (1.0 - hs);
        float aas = max(fwidth(ds), 0.8);
        float webs = (1.0 - smoothstep(-aas, aas, ds)) * step(0.5, min(dps, dds));
        return half4(half3(0.45, 0.44, 0.42), half(webs * 0.20));
    }

    float v = clamp(p.y / max(size.y, 1.0), 0.0, 1.0);
    float3 sheenCol;
    float sheenA;
    if (v < 0.38) {
        sheenCol = float3(1.0);
        sheenA = mix(0.34, 0.07, v / 0.38);
    } else if (v < 0.58) {
        sheenCol = float3(1.0);
        sheenA = mix(0.07, 0.0, (v - 0.38) / 0.20);
    } else {
        sheenCol = float3(0.0);
        sheenA = mix(0.0, 0.11, (v - 0.58) / 0.42);
    }
    float3 col = mix(tint.rgb, sheenCol, sheenA);

    float gx = dfdx(d);
    float gy = dfdy(d);
    float gl = length(float2(gx, gy));
    float2 n = gl > 0.0001 ? float2(gx, gy) / gl : float2(0.0, 1.0);
    float rim = exp(-abs(d + 1.1 * aa) / (1.5 * aa)) * step(0.0, n.y);
    col = mix(col, float3(1.0), rim * 0.55);

    return half4(half3(col), half(web * tint.a));
}
