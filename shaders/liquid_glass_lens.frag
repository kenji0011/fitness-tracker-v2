#version 460 core
#include <flutter/runtime_effect.glsl>

// Flutter Impeller ImageFilter.shader combining Tempo's BitChord / Kyant0
// 7-band chromatic dispersion dome lens with ported Apache 2.0 optical shader
// techniques from NiladriHazra/LiquidDroid (`library/glass/src/lens.wgsl`):
//
// - Numerically stable factored circular dome sag (`rolloff = v^2 / (1 + sqrt(1 - v^2))`)
//   for crisp precision near the flat optical center on mobile FP16/mediump GPUs.
// - Optional G2-continuous squircle corner SDF (`u_continuous`) with exact analytical
//   Lp-norm gradient matching corner bounds cleanly for large floating glass panes.
// - Single-pass cubic smooth-min (`k * h^3 / 6`) liquid-fused metaball action groups
//   (`u_groupCount = 2..5`) with C1-continuous normal bridging and per-circle caustics.
// - Full 7-band physical prism chromatic dispersion (Red..Purple) weighted by corner
//   quadrant so curved rims split into subtle rainbow caustics.
// - Dark Mode luminance/chroma split tone-mapping (`u_toneGrade`) compressing harsh
//   highlights behind dark glass without draining color saturation.
// - Transmitted-color dual-lobe specular `edge_gloss` + 45-degree directional rim.
// - In-shader touch-coupled pressure refraction boost + color-dodge light wave
//   (`u_contactX/Y/Intensity/Expansion`, branched out completely at rest).
//
// Uniform layout (24 floats):
// - 0, 1:  u_size             (auto-populated by Impeller: backdrop size in physical px)
// - 2..6:  u_centerX, u_centerY, u_halfW, u_halfH, u_radius (physical px)
// - 7:     u_refractHeight    (dp * dpr)
// - 8:     u_refractAmount    (dp * dpr)
// - 9:     u_depthEffect      (0.0..1.0 subtle 3D radial dome curvature)
// - 10:    u_aberration       (0.0..1.5 7-band chromatic dispersion intensity)
// - 11:    u_rimAlpha         (0.0..1.0 specular rim opacity)
// - 12:    u_shadowAlpha      (0.0..1.0 contact shadow opacity)
// - 13:    u_isDark           (0.0 = Light Mode, 1.0 = Dark Mode)
// - 14:    u_material         (0.0..1.0 glass clarity & vibrancy)
// - 15:    u_toneGrade        (0.0..1.0 Dark Mode luminance/chroma split grading)
// - 16:    u_continuous       (0.0 = circular RRect/capsule, 1.0 = G2 squircle corners)
// - 17:    u_contactX         (touch light center X in physical px)
// - 18:    u_contactY         (touch light center Y in physical px)
// - 19:    u_contactIntensity (0.0..1.0 critically damped contact light intensity)
// - 20:    u_contactExpansion (0.0..1.0 expanding release wave factor)
// - 21:    u_groupCount       (0.0 = single pane, 2.0..5.0 = fused circular action group)
// - 22:    u_groupPitch       (center-to-center pitch in physical px for group mode)
// - 23:    u_dpr              (devicePixelRatio for exact logical-dp optical distances)
// - 24:    u_groupFuse        (0.0 = independent circles at rest, 1.0 = full metaball bridge)
uniform vec2 u_size;
uniform float u_centerX;
uniform float u_centerY;
uniform float u_halfW;
uniform float u_halfH;
uniform float u_radius;
uniform float u_refractHeight;
uniform float u_refractAmount;
uniform float u_depthEffect;
uniform float u_aberration;
uniform float u_rimAlpha;
uniform float u_shadowAlpha;
uniform float u_isDark;
uniform float u_material;
uniform float u_toneGrade;
uniform float u_continuous;
uniform float u_contactX;
uniform float u_contactY;
uniform float u_contactIntensity;
uniform float u_contactExpansion;
uniform float u_groupCount;
uniform float u_groupPitch;
uniform float u_dpr;
uniform float u_groupFuse;

uniform sampler2D u_texture_input;

out vec4 frag_color;

const float kSquircleExpand = 1.28;
const float kSquirclePower = 2.668;

float sdRoundedRect(vec2 p, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(p) - (halfSize - vec2(radius));
    float outside = length(max(cornerCoord, vec2(0.0))) - radius;
    float inside = min(max(cornerCoord.x, cornerCoord.y), 0.0);
    return outside + inside;
}

vec2 gradSdRoundedRect(vec2 p, vec2 halfSize, float radius) {
    vec2 cornerCoord = abs(p) - (halfSize - vec2(radius));
    if (cornerCoord.x >= 0.0 || cornerCoord.y >= 0.0) {
        vec2 clamped = max(cornerCoord, vec2(0.0));
        float len = length(clamped);
        vec2 dir = (len > 0.0001) ? (clamped / len) : vec2(0.70710678, 0.70710678);
        return sign(p) * dir;
    } else {
        float gradX = step(cornerCoord.y, cornerCoord.x);
        return sign(p) * vec2(gradX, 1.0 - gradX);
    }
}

// G2-smooth continuous squircle corner SDF calibrated so its 45-degree corner
// inset matches a circular radius-`radius` RRect (zero clip mismatch on cards).
float sdContinuousRoundedRect(vec2 p, vec2 halfSize, float radius) {
    float effR = min(radius * kSquircleExpand, min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - (halfSize - vec2(effR));
    if (q.x > 0.0 && q.y > 0.0 && effR > 0.5) {
        vec2 u = q / effR;
        float lp = pow(
            pow(max(u.x, 1e-5), kSquirclePower) +
            pow(max(u.y, 1e-5), kSquirclePower),
            1.0 / kSquirclePower
        );
        return effR * (lp - 1.0);
    }
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - effR;
}

vec2 gradSdContinuousRoundedRect(vec2 p, vec2 halfSize, float radius) {
    float effR = min(radius * kSquircleExpand, min(halfSize.x, halfSize.y));
    vec2 q = abs(p) - (halfSize - vec2(effR));
    if (q.x > 0.0 && q.y > 0.0 && effR > 0.5) {
        vec2 u = q / effR;
        vec2 g = vec2(
            pow(max(u.x, 1e-5), kSquirclePower - 1.0),
            pow(max(u.y, 1e-5), kSquirclePower - 1.0)
        );
        float len = length(g);
        vec2 dir = (len > 0.0001) ? (g / len) : vec2(0.70710678, 0.70710678);
        return sign(p) * dir;
    }
    return gradSdRoundedRect(p, halfSize, effR);
}

// LiquidDroid (`lens.wgsl`) cubic smooth-min metaball SDF for 2..5 circular buttons.
// Returns `vec3(sd, normal.x, normal.y)` and outputs nearest-circle local coordinates
// via `nearestLocal` so per-circle prism dispersion stays crisp on every button.
vec3 evalMetaballGroup(
    vec2 p,
    vec2 halfSize,
    float radius,
    float count,
    float pitch,
    float fuse,
    out vec2 nearestLocal
) {
    float span = max(halfSize.x - radius, 0.0);
    float x = p.x + span;
    float first = clamp(floor(x / max(pitch, 1.0)), 0.0, count - 2.0);
    vec2 l = vec2(x - first * pitch, p.y);
    vec2 r = l - vec2(pitch, 0.0);
    float a = length(l);
    float b = length(r);
    nearestLocal = (a < b) ? l : r;

    float fade = 1.0 - smoothstep(2.0 * radius, 2.58 * radius, pitch);
    float k = min(radius * 1.24, 0.87 * (length(vec2(pitch, radius)) - radius)) * fade * clamp(fuse, 0.0, 1.0);
    float h = (k > 0.0001) ? (max(k - abs(a - b), 0.0) / k) : 0.0;
    float weight = (a < b) ? (0.5 * h * h) : (1.0 - 0.5 * h * h);

    float sminDist = min(a, b) - (k / 6.0) * h * h * h;
    vec2 merged = mix(l / max(a, 0.001), r / max(b, 0.001), weight);
    float mLen = length(merged);
    float sd = (sminDist - radius) / max(mLen, 0.35);
    vec2 normal = (mLen > 0.001)
        ? (merged / mLen)
        : vec2(0.0, p.y >= 0.0 ? 1.0 : -1.0);
    return vec3(sd, normal);
}

// Factored circular dome sag from LiquidDroid (`lens.wgsl` `rolloff`):
// algebraically equal to `1 - sqrt(1 - v^2)` with no cancellation near `v = 0`.
float rolloff(float distFromEdge, float height) {
    float v = 1.0 - clamp(distFromEdge / max(0.0001, height), 0.0, 1.0);
    return (v * v) / (1.0 + sqrt(max(0.0, 1.0 - v * v)));
}

// Dual-lobe specular gloss from LiquidDroid (`lens.wgsl` `edge_gloss`):
// tight 1 dp key catch-light + wide faint diffuse interior falloff up to 8 dp.
float edgeGloss(float depthDp, float directional, float pixelDp) {
    if (depthDp >= 8.0) return 0.0;
    float fall = clamp(0.5 + (1.0 - depthDp) / max(pixelDp, 0.05), 0.0, 1.0);
    float direct = (depthDp < 1.0) ? (fall * (1.0 - 0.75 * max(0.0, depthDp))) : 0.0;
    float key = direct * clamp((directional - 0.173648) / 0.826352, 0.0, 1.0);
    float diffuse = clamp((directional - 0.615661) / 0.384339, 0.0, 1.0) *
                    clamp(1.0 - depthDp * 0.125, 0.0, 1.0);
    return min(1.0, key + diffuse / (1.0 + 11.333333 * (1.0 - diffuse)));
}

vec2 toTexUv(vec2 px) {
    vec2 uv = clamp(px / max(u_size, vec2(1.0)), vec2(0.001), vec2(0.999));
#ifdef IMPELLER_TARGET_OPENGLES
    uv.y = 1.0 - uv.y;
#endif
    return uv;
}

vec3 sampleRgb(vec2 px) {
    vec4 s = texture(u_texture_input, toTexUv(px));
    return s.a > 0.001 ? (s.rgb / s.a) : s.rgb;
}

void main() {
    vec2 coord = FlutterFragCoord().xy;
    vec4 baseSample = texture(u_texture_input, toTexUv(coord));

    if (u_halfW <= 0.5 || u_halfH <= 0.5 ||
        (u_refractHeight <= 0.05 && u_rimAlpha <= 0.004 && u_shadowAlpha <= 0.004)) {
        frag_color = baseSample;
        return;
    }

    float dpr = max(u_dpr, 1.0);
    vec2 halfSize = vec2(u_halfW, u_halfH);
    float minHalf = min(halfSize.x, halfSize.y);
    float radius = min(u_radius, minHalf);
    vec2 p = coord - vec2(u_centerX, u_centerY);

    bool isGroup = u_groupCount >= 1.5;
    float groupCount = isGroup ? clamp(floor(u_groupCount + 0.5), 2.0, 5.0) : 0.0;
    float groupPitch = isGroup
        ? ((u_groupPitch > 0.5)
            ? u_groupPitch
            : max(1.0, max(halfSize.x - radius, 0.0) * 2.0 / max(groupCount - 1.0, 1.0)))
        : 0.0;
    // Capsules keep exact circular ends; only broader rounded panes use G2 squircle corners.
    bool useContinuous = !isGroup && u_continuous > 0.5 && radius > 0.5 &&
                         radius * kSquircleExpand < minHalf * 0.99;

    float sd;
    vec2 rawGrad;
    vec2 dispLocal = p;
    vec2 dispHalf = halfSize;

    if (isGroup) {
        vec3 grp = evalMetaballGroup(p, halfSize, radius, groupCount, groupPitch, u_groupFuse, dispLocal);
        sd = grp.x;
        rawGrad = grp.yz;
        dispHalf = vec2(max(radius, 1.0));
    } else if (useContinuous) {
        sd = sdContinuousRoundedRect(p, halfSize, radius);
        float gradRadius = min(radius * 1.35, minHalf);
        rawGrad = gradSdContinuousRoundedRect(p, halfSize, gradRadius);
    } else {
        sd = sdRoundedRect(p, halfSize, radius);
        float gradRadius = min(radius * 1.5, minHalf);
        rawGrad = gradSdRoundedRect(p, halfSize, gradRadius);
    }

    // Contact shadow margin scaled gracefully for pills, sliders, and lifted cards
    float shadowSpread = min(max(halfSize.y * 0.42, 12.0), max(u_refractHeight * 1.65, 16.0));
    float shadowOffsetY = min(max(halfSize.y * 0.07, 2.0), max(u_refractHeight * 0.30, 3.0));
    if (sd > shadowSpread + shadowOffsetY + 2.0) {
        frag_color = baseSample;
        return;
    }

    // Crisp 1.4px anti-aliased edge coverage
    float cov = clamp(0.5 - sd / 1.4, 0.0, 1.0);

    // Soft contact shadow directly under the lifted crystal lens
    vec4 shadowedBase = baseSample;
    if (cov < 0.999 && u_shadowAlpha > 0.004) {
        float sdShadow;
        vec2 sp = p - vec2(0.0, shadowOffsetY);
        if (isGroup) {
            vec2 unusedLocal;
            sdShadow = evalMetaballGroup(sp, halfSize, radius, groupCount, groupPitch, u_groupFuse, unusedLocal).x;
        } else if (useContinuous) {
            sdShadow = sdContinuousRoundedRect(sp, halfSize, radius);
        } else {
            sdShadow = sdRoundedRect(sp, halfSize, radius);
        }
        float shadowMask = 1.0 - smoothstep(-2.0, shadowSpread, sdShadow);
        float alpha = (u_isDark > 0.5 ? 0.34 : 0.115) * u_shadowAlpha;
        shadowedBase = vec4(baseSample.rgb * (1.0 - shadowMask * alpha), baseSample.a);
    }

    if (cov <= 0.004) {
        frag_color = shadowedBase;
        return;
    }

    // Combine analytical SDF normal with subtle radial 3D dome curvature
    float cLen = length(dispLocal);
    vec2 radial = (cLen > 0.001) ? (dispLocal / cLen) : vec2(0.0);
    vec2 combinedGrad = rawGrad + u_depthEffect * radial;
    float gLen = length(combinedGrad);
    vec2 grad = (gLen > 0.0001) ? (combinedGrad / gLen) : vec2(0.0, -1.0);

    // In-shader touch-coupled pressure spotlight & wave (LiquidDroid `lens.wgsl`)
    float spot = 0.0;
    float front = 0.0;
    if (u_contactIntensity > 0.001) {
        vec2 delta = vec2(u_contactX, u_contactY) - coord;
        float reach = max(1.0, min(1.5 * minHalf, 80.0 * dpr) * (1.0 + 3.0 * clamp(u_contactExpansion, 0.0, 1.0)));
        float d2 = dot(delta, delta) / (reach * reach);
        float weight = exp2(-0.564 * d2) * (1.0 - smoothstep(3.5, 5.0, d2));
        spot = clamp(u_contactIntensity, 0.0, 1.0) * weight;
        front = spot * clamp(0.5 - dot(rawGrad, delta) / reach, 0.0, 1.0);
    }

    // Inside the flat optical center (-sd >= u_refractHeight), pass sharp pixels;
    // within the curved optical rim (-sd < u_refractHeight), apply factored dome
    // refraction + touch-coupled pressure lift + 7-band full-spectrum dispersion!
    vec3 col;
    float clampedSd = min(sd, 0.0);
    float distInside = -clampedSd;
    float rimT = (u_refractHeight > 0.5)
        ? clamp(1.0 - distInside / u_refractHeight, 0.0, 1.0)
        : 0.0;

    if (u_refractHeight > 0.5 && u_refractAmount > 0.1 && distInside < u_refractHeight) {
        // Negative displacement pulls outer pixels inward, magnifying/bending around the rim
        float sag = rolloff(distInside, u_refractHeight);
        float d = sag * (-u_refractAmount) * (1.0 + front * 0.17);
        vec2 refractedCoord = coord + d * grad;

        if (u_aberration > 0.01) {
            float dispIntensity = u_aberration *
                ((dispLocal.x * dispLocal.y) / max(dispHalf.x * dispHalf.y, 1.0));
            vec2 dispCoord = d * grad * dispIntensity;

            vec3 cRed    = sampleRgb(refractedCoord + dispCoord);
            vec3 cOrange = sampleRgb(refractedCoord + dispCoord * (2.0 / 3.0));
            vec3 cYellow = sampleRgb(refractedCoord + dispCoord * (1.0 / 3.0));
            vec3 cGreen  = sampleRgb(refractedCoord);
            vec3 cCyan   = sampleRgb(refractedCoord - dispCoord * (1.0 / 3.0));
            vec3 cBlue   = sampleRgb(refractedCoord - dispCoord * (2.0 / 3.0));
            vec3 cPurple = sampleRgb(refractedCoord - dispCoord);

            col = vec3(
                (cRed.r + cOrange.r + cYellow.r) / 3.5 + cPurple.r / 7.0,
                cOrange.g / 7.0 + (cYellow.g + cGreen.g + cCyan.g) / 3.5,
                (cCyan.b + cBlue.b + cPurple.b) / 3.0
            );
        } else {
            col = sampleRgb(refractedCoord);
        }
    } else {
        col = baseSample.a > 0.001 ? (baseSample.rgb / baseSample.a) : baseSample.rgb;
    }

    // Gentle optical glass vibrancy + LiquidDroid Dark Mode luminance/chroma split grading
    float lum = dot(col, vec3(0.2126, 0.7152, 0.0722));
    vec3 chroma = col - vec3(lum);
    float satNow = max(col.r, max(col.g, col.b)) - min(col.r, min(col.g, col.b));
    float satRoom = 1.0 - smoothstep(0.20, 0.85, satNow);
    float hlGuard = 1.0 - smoothstep(0.78, 0.98, lum);
    float satFactor = 1.0 + 0.22 * u_material * mix(0.25, 1.0, satRoom * hlGuard);
    col = clamp(vec3(lum) + chroma * satFactor, 0.0, 1.0);

    if (u_isDark > 0.5 && u_toneGrade > 0.005) {
        // Compress bright highlights behind dark glass while boosting chroma so
        // dark glass stays rich and readable over bright photos/charts.
        float compact = step(minHalf, 64.0 * dpr);
        float reduction = lum * mix(0.46, 0.30, compact);
        float gain = 1.0 - reduction;
        float darkSat = gain * (1.28 + 0.36 * reduction);
        vec3 gradedDark = clamp(vec3(0.06 + lum * gain) + chroma * darkSat, 0.0, 1.0);
        col = mix(col, gradedDark, clamp(u_toneGrade * u_material, 0.0, 1.0));
    }

    // Transmitted-color dual-lobe specular rim combining BitChord 45-degree
    // Highlight.Default with LiquidDroid's crisp `edge_gloss` interior falloff.
    float rimSpec = 0.0;
    if (u_rimAlpha > 0.004) {
        float depthDp = distInside / dpr;
        float pixelDp = 1.0 / dpr;
        vec2 hlDir = vec2(0.70710678, 0.70710678);
        float diagDir = abs(dot(rawGrad, hlDir));
        float combinedDir = max(diagDir, abs(rawGrad.y) * 0.78);

        float gloss = edgeGloss(depthDp, combinedDir, pixelDp);
        float hair = clamp(1.0 - abs(sd + 1.1) / 2.2, 0.0, 1.0);
        float hlIntensity = pow(diagDir, 1.15);
        float innerGlow = clamp((distInside - 0.5) / 2.5, 0.0, 1.0) *
                          pow(clamp(1.0 - (distInside - 1.5) / max(u_refractHeight * 0.48, 3.0), 0.0, 1.0), 1.6);

        float specGain = (u_isDark > 0.5 ? 0.86 : 0.78) * u_rimAlpha;
        rimSpec = clamp(
            (max(hair * (0.24 + 0.76 * hlIntensity), gloss * 0.72) +
             innerGlow * 0.14 * hlIntensity) * specGain,
            0.0,
            1.0
        );

        // Brighten transmitted glass color multiplicatively before subtle additive catch-light
        vec3 exposed = col * mix(0.96, 1.24, u_material) + vec3(mix(0.14, 0.22, 1.0 - u_isDark));
        col = mix(col, exposed, rimSpec * 0.78) + vec3(rimSpec * 0.26);

        // Subtle outer hairline contour in Light Mode keeps clear glass crisp over white cards
        float brightBg = smoothstep(0.68, 0.96, lum) * (1.0 - u_isDark);
        float contour = hair * (0.115 * brightBg + (u_isDark > 0.5 ? 0.0 : 0.035)) * u_rimAlpha;
        col *= (1.0 - contour);
    }

    // Touch-coupled optical color-dodge light (LiquidDroid `lens.wgsl` lines 297-303)
    if (spot > 0.001) {
        float rimT2 = rimT * rimT;
        float lit = clamp(spot * 0.14 + front * (0.29 * rimT2 * rimT2 + 0.23 * rimSpec), 0.0, 1.0);
        if (lit > 0.0) {
            float postLum = dot(col, vec3(0.2126, 0.7152, 0.0722));
            vec3 sat = col - vec3(postLum);
            float height = mix(0.40, 0.72, u_isDark);
            float gain = 1.0 / (1.0 - height);
            vec3 dodge = clamp((col + 0.45 * sat) * gain, vec3(0.0), vec3(1.18));
            col = mix(col, dodge, lit) + 0.035 * spot * (sat + vec3(0.5));
        }
    }

    col = clamp(col, 0.0, 1.0);
    frag_color = mix(shadowedBase, vec4(col, 1.0), cov);
}
