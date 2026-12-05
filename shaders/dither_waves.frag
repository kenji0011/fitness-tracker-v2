#version 460 core
#include <flutter/runtime_effect.glsl>

// Impeller-native "Dither Waves" one-shot UI state-change transition shader.
// Inspired by Cristian Javier's multicolored ordered-dither state transitions.
//
// Zero texture samplers (pure procedural < 0.35 ms/frame on Vulkan Impeller),
// exact rounded-rect SDF boundary clipping + synchronized rim glow, 8x8 Bayer
// ordered dither matrix, and Light/Dark Mode luminance calibration.
//
// Uniform layout (19 floats):
// - 0, 1:   u_size       (logical px)
// - 2:      u_progress   (0.0 .. 1.0 wave sweep lifecycle)
// - 3, 4:   u_originX, u_originY (normalized 0..1 sweep origin)
// - 5:      u_radius     (card corner radius in logical px)
// - 6:      u_cellPx     (pixel cell size in logical px)
// - 7..9:   u_colorA     (leading edge RGB, 0..1)
// - 10..12: u_colorB     (hot crest RGB, 0..1)
// - 13..15: u_colorC     (trailing iridescent wake RGB, 0..1)
// - 16:     u_isDark     (0.0 Light Mode, 1.0 Dark Mode)
// - 17:     u_intensity  (0.0 .. 1.0 overall visual strength)
// - 18:     u_mode       (0.0 = rounded card sweep, 1.0 = bottom-to-top screen wipe)
uniform vec2 u_size;
uniform float u_progress;
uniform float u_originX;
uniform float u_originY;
uniform float u_radius;
uniform float u_cellPx;
uniform float u_colorAR;
uniform float u_colorAG;
uniform float u_colorAB;
uniform float u_colorBR;
uniform float u_colorBG;
uniform float u_colorBB;
uniform float u_colorCR;
uniform float u_colorCG;
uniform float u_colorCB;
uniform float u_isDark;
uniform float u_intensity;
uniform float u_mode;

out vec4 frag_color;

float sdRoundedRect(vec2 p, vec2 halfSize, float radius) {
    vec2 q = abs(p) - (halfSize - vec2(radius));
    return length(max(q, vec2(0.0))) + min(max(q.x, q.y), 0.0) - radius;
}

float bayer2(vec2 p) {
    vec2 c = mod(floor(p), 2.0);
    return c.y * 3.0 + c.x * 2.0 - 4.0 * c.x * c.y;
}

float bayer4(vec2 p) {
    return bayer2(p * 0.5) * 0.25 + bayer2(p);
}

float bayer8(vec2 p) {
    return (bayer4(p * 0.5) * 0.25 + bayer2(p)) * 0.25;
}

float hash21(vec2 p) {
    p = fract(p * vec2(123.34, 456.21));
    p += dot(p, p + 45.32);
    return fract(p.x * p.y);
}

void main() {
    if (u_progress <= 0.001 || u_progress >= 0.999 || u_intensity <= 0.004) {
        frag_color = vec4(0.0);
        return;
    }

    vec2 size = max(u_size, vec2(1.0));
    vec2 coord = FlutterFragCoord().xy;

    // Mode 1.0: Full-screen bottom-to-top Dither Wave curtain reveal transition
    // (sweeps from bottom edge y=height up to top edge y=0, matching TempoDitherWipeClipper).
    if (u_mode > 0.5) {
        float t = clamp(u_progress, 0.0, 1.0);
        float cellPx = max(u_cellPx, 2.5);
        vec2 cellId = floor(coord / cellPx);
        vec2 cellCenter = (cellId + 0.5) * cellPx;
        vec2 cellLocal = fract(coord / cellPx);

        float xNorm = clamp(cellCenter.x / size.x, 0.0, 1.0);
        float eased = 1.0 - pow(1.0 - t, 1.85);
        float baseY = mix(size.y * 1.12, -size.y * 0.16, eased);
        float waveAmp = sin(t * 3.14159265);
        float undulation =
            (sin(xNorm * 6.2831853 * 1.35 + t * 5.2) * 18.0 +
             cos(xNorm * 6.2831853 * 2.50 - t * 3.8) * 9.0) * waveAmp;
        float waveY = baseY + undulation;

        // Signed normalized offset relative to rising wave seam:
        // < 0 = above seam (dissolving into countdown overlay), > 0 = trailing wake over live workout
        float signedDy = (cellCenter.y - waveY) / max(size.y, 1.0);

        // Quick reject pixels far from the active wave band
        if (signedDy < -0.26 || signedDy > 0.42) {
            frag_color = vec4(0.0);
            return;
        }

        float leadEnv = exp(-pow(min(signedDy, 0.0) / 0.078, 2.0));
        float trailEnv = exp(-pow(max(signedDy, 0.0) / 0.145, 2.0));
        float waveEnv = signedDy < 0.0 ? leadEnv : trailEnv;

        float lifeEnv = smoothstep(0.0, 0.05, t) * (1.0 - smoothstep(0.86, 1.0, t));
        float density = waveEnv * lifeEnv;

        // Dense seam cover right along signedDy ~= 0 hides the clip boundary inside the dither mosaic
        float seamBoost = exp(-pow(signedDy / 0.026, 2.0)) * lifeEnv;

        float threshold = bayer8(cellId);
        float frameStep = floor(t * 28.0);
        float sparkle = hash21(cellId + vec2(frameStep * 0.41, frameStep * 0.79));
        float ditherSignal = density * 1.24 + seamBoost * 0.65 + (sparkle - 0.5) * 0.20 * density;
        float pixelOn = step(threshold, ditherSignal);

        // Crisp micro-LED square pixel gap
        vec2 tileEdge = smoothstep(vec2(0.0), vec2(0.08), cellLocal) *
                        (1.0 - smoothstep(vec2(0.92), vec2(1.0), cellLocal));
        float tileMask = mix(0.86, 1.0, tileEdge.x * tileEdge.y);

        // Multicolored iridescent band: Tempo Orange -> Solar Gold -> Electric Cyan -> Violet
        vec3 colA = vec3(u_colorAR, u_colorAG, u_colorAB);
        vec3 colB = vec3(u_colorBR, u_colorBG, u_colorBB);
        vec3 colC = vec3(u_colorCR, u_colorCG, u_colorCB);
        vec3 colViolet = vec3(0.545, 0.361, 0.965); // #8B5CF6 prismatic wake

        float bandT = clamp(
            0.35 + signedDy * 3.1 + sin(xNorm * 6.2831853 + t * 2.6) * 0.14 + (sparkle - 0.5) * 0.18,
            0.0,
            1.0
        );
        vec3 waveRgb;
        if (bandT < 0.34) {
            waveRgb = mix(colA, colB, bandT / 0.34);
        } else if (bandT < 0.68) {
            waveRgb = mix(colB, colC, (bandT - 0.34) / 0.34);
        } else {
            waveRgb = mix(colC, colViolet, (bandT - 0.68) / 0.32);
        }

        if (u_isDark > 0.5) {
            waveRgb = mix(waveRgb, vec3(1.0), seamBoost * 0.28);
        } else {
            // Vivid saturated mosaic that pops cleanly on white Light Mode workout cards
            waveRgb = mix(waveRgb, waveRgb * 0.90, 0.16);
        }

        float coreAlpha = seamBoost * (u_isDark > 0.5 ? 0.88 : 0.76);
        float pixelAlpha = pixelOn * tileMask * clamp(density * 1.45, 0.0, 1.0) *
                           (u_isDark > 0.5 ? 0.95 : 0.88);
        float totalAlpha = clamp(max(pixelAlpha, coreAlpha) * u_intensity, 0.0, 1.0);

        frag_color = vec4(waveRgb * totalAlpha, totalAlpha);
        return;
    }

    vec2 halfSize = size * 0.5;
    float radius = min(u_radius, min(halfSize.x, halfSize.y));
    vec2 p = coord - halfSize;

    float sd = sdRoundedRect(p, halfSize, radius);
    if (sd > 1.2) {
        frag_color = vec4(0.0);
        return;
    }
    float insideCov = clamp(0.5 - sd / 1.2, 0.0, 1.0);

    // Aspect-normalized coordinates & sweep origin
    float minDim = max(min(size.x, size.y), 1.0);
    vec2 originPx = vec2(u_originX, u_originY) * size;

    // Max distance from origin to the farthest corner of the card
    float d00 = length(vec2(0.0, 0.0) - originPx);
    float d10 = length(vec2(size.x, 0.0) - originPx);
    float d01 = length(vec2(0.0, size.y) - originPx);
    float d11 = length(vec2(size.x, size.y) - originPx);
    float maxDistPx = max(max(d00, d10), max(d01, d11));
    float invMaxDist = 1.0 / max(maxDistPx, 1.0);

    // Snap sampling coordinates to crisp square Bayer pixel cells
    float cellPx = max(u_cellPx, 2.0);
    vec2 cellId = floor(coord / cellPx);
    vec2 cellCenter = (cellId + 0.5) * cellPx;
    vec2 cellLocal = fract(coord / cellPx);

    // Normalized distance of this cell from the trigger origin
    vec2 relCell = cellCenter - originPx;
    float baseDist = length(relCell) * invMaxDist;

    // Subtle organic wave undulation along angle & position
    vec2 uvCell = cellCenter / size;
    float angle = atan(relCell.y, relCell.x);
    float ripple =
        sin(angle * 3.0 + u_progress * 5.2 + uvCell.x * 4.5) * 0.042 +
        cos(angle * 5.0 - u_progress * 4.0 + uvCell.y * 5.0) * 0.024;
    float warpedDist = baseDist + ripple;

    // Smooth ease-out wave front sweeping cleanly from -0.20 to 1.32
    float t = clamp(u_progress, 0.0, 1.0);
    float eased = 1.0 - pow(1.0 - t, 2.35);
    float waveFront = mix(-0.18, 1.28, eased);

    // Signed offset relative to moving crest:
    // > 0 = ahead of crest (leading edge), < 0 = behind crest (dithered trailing wake)
    float delta = warpedDist - waveFront;

    // Asymmetric wave density envelope: crisp leading crest + sparkling trailing wake
    float leadEnv = exp(-pow(max(delta, 0.0) / 0.11, 2.0));
    float trailEnv = exp(-pow(min(delta, 0.0) / 0.28, 2.0));
    float waveEnv = delta >= 0.0 ? leadEnv : trailEnv;

    // Lifecycle fade-in (0..8%) and fade-out (78..100%) for zero popping
    float lifeEnv = smoothstep(0.0, 0.08, t) * (1.0 - smoothstep(0.76, 1.0, t));
    float density = waveEnv * lifeEnv;

    // True 8x8 Bayer ordered dither + subtle per-cell temporal twinkle
    float threshold = bayer8(cellId);
    float frameStep = floor(t * 24.0);
    float sparkle = hash21(cellId + vec2(frameStep * 0.37, frameStep * 0.71));
    float ditherSignal = density * 1.18 + (sparkle - 0.5) * 0.18 * density;
    float pixelOn = step(threshold, ditherSignal);

    // Crisp micro-tile edge framing so adjacent dither pixels read sharply
    vec2 tileEdge = smoothstep(vec2(0.0), vec2(0.09), cellLocal) *
                    (1.0 - smoothstep(vec2(0.91), vec2(1.0), cellLocal));
    float tileMask = mix(0.84, 1.0, tileEdge.x * tileEdge.y);

    // 3-stop multicolored chromatic spectrum across the moving wave band
    vec3 colA = vec3(u_colorAR, u_colorAG, u_colorAB);
    vec3 colB = vec3(u_colorBR, u_colorBG, u_colorBB);
    vec3 colC = vec3(u_colorCR, u_colorCG, u_colorCB);

    float colorT = clamp(
        0.52 - delta * 2.1 + (sparkle - 0.5) * 0.26 + sin(uvCell.x * 6.0 - uvCell.y * 4.0) * 0.12,
        0.0,
        1.0
    );
    vec3 waveRgb = colorT < 0.5
        ? mix(colA, colB, colorT * 2.0)
        : mix(colB, colC, (colorT - 0.5) * 2.0);

    // Subtle luminous crest highlight on peak cells in Dark Mode
    float crestCore = exp(-pow(delta / 0.075, 2.0)) * lifeEnv;
    if (u_isDark > 0.5) {
        waveRgb = mix(waveRgb, vec3(1.0), crestCore * 0.34);
    } else {
        // Keep colors rich & crisp over white Light Mode cards
        waveRgb = mix(waveRgb, waveRgb * 0.84, 0.25);
    }

    // Soft ambient chromatic wash right under the crest to bind the pixel grid
    float softWashAlpha = crestCore * (u_isDark > 0.5 ? 0.20 : 0.14);
    float pixelAlpha = pixelOn * tileMask * clamp(density * 1.45, 0.0, 1.0) *
                       (u_isDark > 0.5 ? 0.90 : 0.78);

    // Synchronized luminous SDF rounded border rim hugging the card perimeter
    float rimWidthPx = max(cellPx * 0.90, 2.8);
    float rimDist = abs(sd);
    float rimGeo = smoothstep(rimWidthPx, 0.0, rimDist);
    float rimWave = exp(-pow((baseDist + ripple * 0.5 - waveFront) / 0.24, 2.0)) * lifeEnv;
    float rimAlpha = rimGeo * rimWave * (u_isDark > 0.5 ? 0.96 : 0.84);
    vec3 rimRgb = u_isDark > 0.5 ? mix(waveRgb, vec3(1.0), 0.25) : waveRgb;

    float totalAlpha = clamp(
        (max(pixelAlpha, softWashAlpha) + rimAlpha * 0.85) * u_intensity * insideCov,
        0.0,
        1.0
    );
    vec3 finalRgb = mix(waveRgb, rimRgb, clamp(rimAlpha, 0.0, 1.0));

    // Premultiplied alpha output for Flutter Impeller
    frag_color = vec4(finalRgb * totalAlpha, totalAlpha);
}
