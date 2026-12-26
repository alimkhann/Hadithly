/*
 * Optical shader adapted from MaterialGlass, Copyright (c) 2026 Rikin Marfatia.
 * https://github.com/Rahkeen/MaterialGlass/blob/b7e7b6789a5365057dfdd83413ad056561f81bfe/app/src/main/java/dev/supergooey/materialglass/glass/GlassShader.kt
 * MIT License; see assets/third-party-licenses/MaterialGlass.txt.
 */
package com.hadithly.app.core.theme

import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import androidx.annotation.RequiresApi
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asComposeRenderEffect

@RequiresApi(34)
internal fun materialGlassOnboardingLens(
    frost: RenderEffect,
    pad: Float,
    width: Float,
    height: Float,
    radius: Float,
    bevel: Float,
    extrusion: Float,
    strength: Float,
    aberration: Float,
    tint: Color
): androidx.compose.ui.graphics.RenderEffect {
    val shader = RuntimeShader(MATERIAL_GLASS_ONBOARDING_SHADER)
    shader.setFloatUniform("center", pad + width / 2f, pad + height / 2f)
    shader.setFloatUniform("halfSize", width / 2f, height / 2f)
    shader.setFloatUniform("cornerRadius", radius)
    shader.setFloatUniform("bevelWidth", bevel)
    shader.setFloatUniform("extrusion", extrusion)
    shader.setFloatUniform("strength", strength)
    shader.setFloatUniform("aberration", aberration)
    shader.setFloatUniform("tint", tint.red, tint.green, tint.blue, tint.alpha)
    val refraction = RenderEffect.createRuntimeShaderEffect(shader, "background")
    return RenderEffect.createChainEffect(
        refraction,
        frost
    ).asComposeRenderEffect()
}

private val MATERIAL_GLASS_ONBOARDING_SHADER = """
    uniform shader background;
    uniform float2 center;
    uniform float2 halfSize;
    uniform float cornerRadius;
    uniform float4 tint;
    uniform float extrusion;
    uniform float bevelWidth;
    uniform float strength;
    uniform float aberration;

    const float eps = 2.0;

    float sceneSDF(float2 point) {
        float2 p = point - center;
        float radius = clamp(cornerRadius, 0.0, min(halfSize.x, halfSize.y));
        float2 q = abs(p) - halfSize + radius;
        return -(length(max(q, float2(0.0))) + min(max(q.x, q.y), 0.0) - radius);
    }

    float sceneHeight(float2 point) {
        float d = sceneSDF(point);
        float t = clamp(d / bevelWidth, 0.0, 1.0);
        return extrusion * sqrt(1.0 - (1.0 - t) * (1.0 - t));
    }

    float3 sceneNormal(float2 point) {
        float hL = sceneHeight(point - float2(eps, 0.0));
        float hR = sceneHeight(point + float2(eps, 0.0));
        float hD = sceneHeight(point - float2(0.0, eps));
        float hU = sceneHeight(point + float2(0.0, eps));
        return normalize(float3(hL - hR, hD - hU, 2.0 * eps));
    }

    half4 main(float2 point) {
        float d = sceneSDF(point);
        float mask = smoothstep(-1.0, 1.0, d);
        if (mask <= 0.0) return half4(0.0);

        if (d > bevelWidth + eps) {
            half3 seen = background.eval(point).rgb;
            return half4(mix(seen, half3(tint.rgb), tint.a), 1.0);
        }

        float3 n = sceneNormal(point);
        float3 viewDir = float3(0.0, 0.0, 1.0);
        float eta = 1.0 / 1.5;
        float3 refracted = refract(viewDir, n, eta);
        float2 offset = refracted.xy * strength;
        float2 abOffset = refracted.xy * aberration;
        half r = background.eval(point + offset + abOffset).r;
        half g = background.eval(point + offset).g;
        half b = background.eval(point + offset - abOffset).b;
        half3 refractedColor = half3(r, g, b);
        half3 tintedColor = mix(refractedColor, half3(tint.rgb), tint.a);

        float fresnel = 1.0 - dot(n, viewDir);
        float2 lightDir = float2(0.70710678, 0.70710678);
        float2 rimDir = normalize(n.xy + float2(1e-5, 0.0));
        float directional = pow(abs(dot(rimDir, lightDir)), 4.0);
        float rim = fresnel * (0.15 + 0.85 * directional) * 0.34;
        half3 lit = clamp(tintedColor + half3(rim), 0.0, 1.0);
        return mix(half4(0.0), half4(lit, 1.0), mask);
    }
""".trimIndent()
