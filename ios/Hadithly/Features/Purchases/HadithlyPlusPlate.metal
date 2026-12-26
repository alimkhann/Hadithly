#include <metal_stdlib>
using namespace metal;

// The PNG alpha is geometric height data, not displayed opacity. Alpha
// samples are linear regardless of the source color profile.
[[ stitchable ]] half4 hadithlyPlusMetal(float2 position, half4 source,
    texture2d<half> heightMap, float2 size, float2 light, float reveal) {
    constexpr sampler tex(coord::normalized, address::clamp_to_edge, filter::linear);
    const float2 mapSize = float2(960.0, 480.0);
    float2 uv = clamp(position / max(size, float2(1.0)), 0.0, 1.0);
    float2 q = abs(uv * mapSize - mapSize * 0.5) - (mapSize * 0.5 - 32.0);
    float distance = length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - 24.0;
    float2 p = uv * mapSize;
    distance = max(distance, max(35.0 - length(p - float2(-4.0, 240.0)),
                                35.0 - length(p - float2(964.0, 240.0))));
    float alpha = smoothstep(0.0, 1.0, 0.75 - distance);
    if (alpha <= 0.0) return half4(0.0);
    float2 step = 2.0 / mapSize;
    float h = heightMap.sample(tex, uv).a;
    float dx = (heightMap.sample(tex, uv + float2(step.x, 0.0)).a
               - heightMap.sample(tex, uv - float2(step.x, 0.0)).a) * 0.25;
    float dy = (heightMap.sample(tex, uv + float2(0.0, step.y)).a
               - heightMap.sample(tex, uv - float2(0.0, step.y)).a) * 0.25;
    // Fixed surface and viewing vector; only the light direction is animated.
    float3 normal = normalize(float3(-dx * 54.0, -dy * 54.0, 1.0));
    float2 xy = uv * 2.0 - 1.0;
    float3 L = normalize(float3(light - xy * float2(0.98, 0.72), 0.93));
    float3 H = normalize(L + float3(0.0, 0.0, 1.0));
    float ndh = max(0.0, dot(normal, H));
    float ndl = max(0.0, dot(normal, L));
    float broad = 1.00 * pow(ndh, 12.0);
    float gloss = 3.20 * pow(ndh, 68.0);
    float3 fillL = normalize(float3(-light.x * 0.38 - xy.x * 0.55, -0.65 - xy.y * 0.43, 0.90));
    float3 fillH = normalize(fillL + float3(0.0, 0.0, 1.0));
    float fill = 0.27 * pow(max(0.0, dot(normal, fillH)), 14.0);
    float ambient = 0.045 + 0.060 * max(normal.z, 0.0);
    float shade = 0.70 + 0.30 * sin((xy.x - xy.y * 0.32) * 2.4 + 0.52);
    float occlusion = 1.0 - 0.53 * smoothstep(0.0, 0.095, 0.65 - h);
    float grain = 0.985 + 0.015 * sin(p.y * 2.8 + p.x * 0.09);
    float intensity = (ambient + (broad + gloss) * ndl + fill) * shade * occlusion
        * grain * (0.02 + 0.98 * reveal);
    // Strong studio reflections approach champagne while shadowed gold stays warm.
    float3 tint = mix(float3(1.0, 0.67, 0.24), float3(1.0, 0.82, 0.46), smoothstep(0.8, 2.7, gloss));
    float3 linear = intensity * tint;
    float3 color = pow(max(1.0 - exp(-linear * 0.92), 0.0), float3(1.0 / 2.2));
    return half4(half3(color * alpha), half(alpha));
}
