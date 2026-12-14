#!/usr/bin/env python3
"""
Processes the 5 Nano Banana studio 3D anatomy renders into aligned, de-haloed
RGBA turntable sprites (`angle_000.png`..`angle_180.png`) plus anatomically
calibrated per-muscle shading overlays (`front_*.png` & `back_*.png`) inside
`assets/anatomy/`.
"""

from __future__ import annotations

from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

BRAIN_DIR = Path(
    r"C:\Users\Kean\.gemini\antigravity\brain\5297e1c0-607f-4720-a1c2-da5b3b8e24df"
)
REPO_ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = REPO_ROOT / "assets" / "anatomy"
QA_PATH = BRAIN_DIR / "scratch" / "nano_banana_qa.png"

SOURCES = {
    "angle_000": BRAIN_DIR / "male_anatomy_front_1797166631089.jpg",
    "angle_045": BRAIN_DIR / "male_anatomy_three_quarter_front_v3_1797166777989.jpg",
    "angle_090": BRAIN_DIR / "male_anatomy_side_profile_1797166717604.jpg",
    "angle_135": BRAIN_DIR / "male_anatomy_back_3q_135_1797166709820.jpg",
    "angle_180": BRAIN_DIR / "male_anatomy_back_1797166707518.jpg",
}

TARGET_W, TARGET_H = 600, 900
TOP_MARGIN = 44
BOTTOM_MARGIN = 44


def extract_clean_rgba(img_path: Path) -> Image.Image:
    """
    Flood-fills connected pure-white exterior background to transparent alpha
    without touching bright highlights inside the statue, then cleanly feathers
    and de-contaminates the outer rim so Dark Mode has zero white halo.
    """
    im = Image.open(img_path).convert("RGB")
    arr = np.asarray(im, dtype=np.float32)
    h, w, _ = arr.shape

    # Background candidate: very bright, near-achromatic pixels
    min_c = arr.min(axis=2)
    max_c = arr.max(axis=2)
    is_white_cand = (min_c >= 244.0) & ((max_c - min_c) <= 10.0)

    # Flood-fill strictly from image borders so interior speculars stay opaque
    bg = np.zeros((h, w), dtype=bool)
    q: deque[tuple[int, int]] = deque()
    for x in range(w):
        if is_white_cand[0, x]:
            bg[0, x] = True
            q.append((0, x))
        if is_white_cand[h - 1, x]:
            bg[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(h):
        if is_white_cand[y, 0] and not bg[y, 0]:
            bg[y, 0] = True
            q.append((y, 0))
        if is_white_cand[y, w - 1] and not bg[y, w - 1]:
            bg[y, w - 1] = True
            q.append((y, w - 1))

    while q:
        cy, cx = q.popleft()
        for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
            if 0 <= ny < h and 0 <= nx < w and not bg[ny, nx] and is_white_cand[ny, nx]:
                bg[ny, nx] = True
                q.append((ny, nx))

    # Also catch enclosed arm-torso / leg gaps that are pure white >= 249
    # Check interior white components > 40 pixels with min_c >= 250
    inner_white = (min_c >= 250.0) & ~bg
    if inner_white.any():
        visited = np.zeros((h, w), dtype=bool)
        ys, xs = np.where(inner_white)
        for sy, sx in zip(ys, xs):
            if visited[sy, sx]:
                continue
            comp = []
            cq: deque[tuple[int, int]] = deque([(sy, sx)])
            visited[sy, sx] = True
            while cq:
                cy, cx = cq.popleft()
                comp.append((cy, cx))
                for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                    if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and inner_white[ny, nx]:
                        visited[ny, nx] = True
                        cq.append((ny, nx))
            if len(comp) >= 80:
                for cy, cx in comp:
                    bg[cy, cx] = True

    # Build soft matte near boundary using luminance distance from white
    from scipy.ndimage import binary_dilation, gaussian_filter

    near_bg = binary_dilation(bg, iterations=3) & ~bg
    alpha = np.where(bg, 0.0, 1.0).astype(np.float32)

    # Smooth partial alpha on the 3px exterior anti-aliasing fringe
    luma = 0.299 * arr[:, :, 0] + 0.587 * arr[:, :, 1] + 0.114 * arr[:, :, 2]
    edge_alpha = np.clip((251.0 - luma) / 26.0, 0.0, 1.0)
    alpha = np.where(near_bg, np.minimum(alpha, edge_alpha), alpha)
    # Very gentle 0.55px anti-alias smoothing only on the alpha channel
    alpha = np.clip(gaussian_filter(alpha, sigma=0.55), 0.0, 1.0)
    alpha = np.where(bg & (alpha < 0.04), 0.0, alpha)

    # De-contaminate white background bleed along semi-transparent edge pixels
    rgb = arr.copy()
    fringe = (alpha > 0.02) & (alpha < 0.96)
    safe_a = np.maximum(alpha, 0.18)
    for ch in range(3):
        unmatted = (arr[:, :, ch] - 255.0 * (1.0 - alpha)) / safe_a
        rgb[:, :, ch] = np.where(fringe, np.clip(unmatted, 95.0, 238.0), arr[:, :, ch])

    # Normalize slight JPEG warmth to crisp neutral studio clay
    rgba = np.dstack([
        np.clip(rgb, 0, 255).astype(np.uint8),
        np.clip(np.round(alpha * 255.0), 0, 255).astype(np.uint8),
    ])
    return Image.fromarray(rgba, mode="RGBA")


def align_to_canvas(rgba: Image.Image) -> Image.Image:
    """
    Crops tight to the statue's opaque silhouette, scales so head-to-foot height
    fills exactly `TARGET_H - TOP_MARGIN - BOTTOM_MARGIN`, and centers horizontally
    on the torso/head vertical axis so spinning 360° has zero bounce or drift.
    """
    arr = np.asarray(rgba)
    mask = arr[:, :, 3] > 28
    ys, xs = np.where(mask)
    y0, y1 = int(ys.min()), int(ys.max())
    x0, x1 = int(xs.min()), int(xs.max())

    # Compute visual horizontal center from torso/head core (top 55% of figure)
    core_y_max = y0 + int((y1 - y0) * 0.55)
    core_mask = mask[y0:core_y_max, :]
    _, core_xs = np.where(core_mask)
    center_x = float(np.median(core_xs))

    # Scale cleanly to target height
    fig_h = y1 - y0 + 1
    desired_h = TARGET_H - TOP_MARGIN - BOTTOM_MARGIN
    scale = desired_h / fig_h

    crop = rgba.crop((x0, y0, x1 + 1, y1 + 1))
    new_w = max(1, int(round(crop.width * scale)))
    new_h = desired_h
    resized = crop.resize((new_w, new_h), Image.Resampling.LANCZOS)

    rel_cx = (center_x - x0) * scale
    paste_x = int(round(TARGET_W * 0.5 - rel_cx))
    # Ensure entire resized silhouette stays comfortably inside [0, TARGET_W]
    paste_x = max(8, min(TARGET_W - new_w - 8, paste_x))

    canvas = Image.new("RGBA", (TARGET_W, TARGET_H), (0, 0, 0, 0))
    canvas.paste(resized, (paste_x, TOP_MARGIN), resized)
    return canvas


def build_muscle_mask(
    base_rgba: Image.Image,
    shapes: list[tuple[str, list[tuple[float, float]]]],
    blur_radius: float = 11.0,
    mirror_x: bool = True,
) -> Image.Image:
    """
    Renders a smooth, studio-lit white RGBA muscle shading mask clipped to the
    statue's exact silhouette. Modulating this mask with `BlendMode.modulate`
    in Flutter tints the clay sculpture cleanly while preserving every sculpted
    muscle crease and highlight.
    """
    w, h = base_rgba.size
    mask_im = Image.new("L", (w, h), 0)
    draw = ImageDraw.Draw(mask_im)

    def draw_shape(kind: str, pts: list[tuple[float, float]], flip: bool):
        px = [((1.0 - x) * w if flip else x * w, y * h) for (x, y) in pts]
        if kind == "poly":
            draw.polygon(px, fill=255)
        elif kind == "ellipse":
            x0, y0 = px[0]
            x1, y1 = px[1]
            draw.ellipse([min(x0, x1), min(y0, y1), max(x0, x1), max(y0, y1)], fill=255)

    for kind, pts in shapes:
        draw_shape(kind, pts, flip=False)
        if mirror_x:
            draw_shape(kind, pts, flip=True)

    mask_soft = mask_im.filter(ImageFilter.GaussianBlur(radius=blur_radius))
    mask_arr = np.asarray(mask_soft, dtype=np.float32) / 255.0

    base_arr = np.asarray(base_rgba, dtype=np.float32)
    base_a = base_arr[:, :, 3] / 255.0
    # Preserve the Nano Banana sculpture's crisp 3D luminance relief inside the overlay!
    luma = (0.299 * base_arr[:, :, 0] + 0.587 * base_arr[:, :, 1] + 0.114 * base_arr[:, :, 2]) / 255.0
    # Gently lift shadow contrast so colored muscle looks sculpted & vibrant
    relief = np.clip((luma - 0.12) * 1.18, 0.25, 1.0)
    shade_u8 = np.clip(np.round(relief * 255.0), 0, 255).astype(np.uint8)
    out_a = np.clip(np.round(mask_arr * base_a * 255.0), 0, 255).astype(np.uint8)
    # Zero RGB on fully transparent pixels for ~5x smaller lossless PNGs
    shade_u8 = np.where(out_a > 0, shade_u8, 0).astype(np.uint8)

    out = np.dstack([shade_u8, shade_u8, shade_u8, out_a])
    return Image.fromarray(out, mode="RGBA")


def build_front_overlays(front_im: Image.Image) -> dict[str, Image.Image]:
    """Calibrated directly to aligned 600x900 `angle_000.png` (Nano Banana Front)."""
    return {
        "front_chest": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.493, 0.218),
                        (0.382, 0.224),
                        (0.362, 0.266),
                        (0.384, 0.308),
                        (0.490, 0.308),
                    ],
                )
            ],
            blur_radius=9.5,
        ),
        "front_shoulders": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.370, 0.214),
                        (0.320, 0.226),
                        (0.296, 0.268),
                        (0.305, 0.306),
                        (0.356, 0.296),
                        (0.372, 0.250),
                    ],
                )
            ],
            blur_radius=9.5,
        ),
        "front_biceps": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.348, 0.296),
                        (0.296, 0.300),
                        (0.268, 0.382),
                        (0.316, 0.392),
                    ],
                )
            ],
            blur_radius=8.5,
        ),
        "front_forearms": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.314, 0.390),
                        (0.266, 0.382),
                        (0.215, 0.492),
                        (0.264, 0.500),
                    ],
                )
            ],
            blur_radius=8.5,
        ),
        "front_abs": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.416, 0.314),
                        (0.584, 0.314),
                        (0.596, 0.415),
                        (0.562, 0.484),
                        (0.438, 0.484),
                        (0.404, 0.415),
                    ],
                )
            ],
            blur_radius=10.5,
            mirror_x=False,
        ),
        "front_quads": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.480, 0.525),
                        (0.372, 0.498),
                        (0.355, 0.595),
                        (0.384, 0.688),
                        (0.456, 0.682),
                        (0.478, 0.585),
                    ],
                )
            ],
            blur_radius=10.5,
        ),
        "front_calves": build_muscle_mask(
            front_im,
            [
                (
                    "poly",
                    [
                        (0.454, 0.728),
                        (0.384, 0.728),
                        (0.376, 0.808),
                        (0.404, 0.882),
                        (0.446, 0.882),
                        (0.458, 0.800),
                    ],
                )
            ],
            blur_radius=9.5,
        ),
    }


def build_back_overlays(back_im: Image.Image) -> dict[str, Image.Image]:
    """Calibrated directly to aligned 600x900 `angle_180.png` (Nano Banana Back)."""
    return {
        "back_back": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.445, 0.175),
                        (0.555, 0.175),
                        (0.625, 0.228),
                        (0.642, 0.318),
                        (0.598, 0.438),
                        (0.402, 0.438),
                        (0.358, 0.318),
                        (0.375, 0.228),
                    ],
                )
            ],
            blur_radius=11.0,
            mirror_x=False,
        ),
        "back_shoulders": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.376, 0.214),
                        (0.324, 0.226),
                        (0.298, 0.266),
                        (0.308, 0.292),
                        (0.358, 0.284),
                        (0.376, 0.246),
                    ],
                )
            ],
            blur_radius=9.0,
        ),
        "back_triceps": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.352, 0.284),
                        (0.300, 0.286),
                        (0.268, 0.384),
                        (0.316, 0.392),
                    ],
                )
            ],
            blur_radius=8.5,
        ),
        "back_forearms": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.314, 0.392),
                        (0.266, 0.384),
                        (0.215, 0.494),
                        (0.264, 0.502),
                    ],
                )
            ],
            blur_radius=8.5,
        ),
        "back_glutes": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.400, 0.440),
                        (0.600, 0.440),
                        (0.630, 0.515),
                        (0.596, 0.556),
                        (0.404, 0.556),
                        (0.370, 0.515),
                    ],
                )
            ],
            blur_radius=10.0,
            mirror_x=False,
        ),
        "back_hamstrings": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.482, 0.554),
                        (0.374, 0.552),
                        (0.368, 0.632),
                        (0.392, 0.692),
                        (0.460, 0.692),
                        (0.484, 0.618),
                    ],
                )
            ],
            blur_radius=10.0,
        ),
        "back_calves": build_muscle_mask(
            back_im,
            [
                (
                    "poly",
                    [
                        (0.456, 0.720),
                        (0.382, 0.720),
                        (0.368, 0.798),
                        (0.400, 0.878),
                        (0.444, 0.878),
                        (0.458, 0.795),
                    ],
                )
            ],
            blur_radius=9.5,
        ),
    }


def tint_overlay(mask_rgba: Image.Image, rgb: tuple[int, int, int], opacity: float = 0.88) -> Image.Image:
    arr = np.asarray(mask_rgba, dtype=np.float32)
    out = np.zeros_like(arr)
    out[:, :, 0] = arr[:, :, 0] * (rgb[0] / 255.0)
    out[:, :, 1] = arr[:, :, 1] * (rgb[1] / 255.0)
    out[:, :, 2] = arr[:, :, 2] * (rgb[2] / 255.0)
    out[:, :, 3] = arr[:, :, 3] * opacity
    return Image.fromarray(np.clip(out, 0, 255).astype(np.uint8), mode="RGBA")


def main():
    OUT_DIR.mkdir(parents=True, exist_ok=True)
    aligned: dict[str, Image.Image] = {}

    for name, src in SOURCES.items():
        print(f"Processing {name} from {src.name} ...")
        rgba = extract_clean_rgba(src)
        al = align_to_canvas(rgba)
        aligned[name] = al
        out_file = OUT_DIR / f"{name}.png"
        al.save(out_file, optimize=True)
        print(f"  -> {out_file.name}: {out_file.stat().st_size / 1024:.1f} KB")

    front_overlays = build_front_overlays(aligned["angle_000"])
    back_overlays = build_back_overlays(aligned["angle_180"])

    for name, im in {**front_overlays, **back_overlays}.items():
        out_file = OUT_DIR / f"{name}.png"
        im.save(out_file, optimize=True)
        print(f"  -> {out_file.name}: {out_file.stat().st_size / 1024:.1f} KB")

    # Build visual QA contact sheet:
    # Row 1: All 5 aligned turntable angles on Light Mode white
    # Row 2: Front (Dark Mode + Chest/Abs/Quads) | Back (Dark Mode + Back/Glutes/Calves) | Front (Light + Shoulders/Biceps/Forearms) | Back (Light + Triceps/Hams)
    tw, th = 260, 390
    sheet = Image.new("RGB", (tw * 5, th * 2), (244, 245, 247))

    for i, key in enumerate(["angle_000", "angle_045", "angle_090", "angle_135", "angle_180"]):
        bg = Image.new("RGBA", (TARGET_W, TARGET_H), (255, 255, 255, 255))
        comp = Image.alpha_composite(bg, aligned[key]).convert("RGB").resize((tw, th), Image.Resampling.LANCZOS)
        sheet.paste(comp, (i * tw, 0))

    # Row 2 QA composites (including Dark Mode anti-halo check!)
    def dark_tint(im: Image.Image) -> Image.Image:
        arr = np.asarray(im, dtype=np.float32)
        arr[:, :, 0] *= 0.66
        arr[:, :, 1] *= 0.68
        arr[:, :, 2] *= 0.72
        return Image.fromarray(np.clip(arr, 0, 255).astype(np.uint8), mode="RGBA")

    qa_cards = [
        (
            (22, 22, 26, 255),
            dark_tint(aligned["angle_000"]),
            [
                tint_overlay(front_overlays["front_chest"], (255, 106, 36), 0.90),
                tint_overlay(front_overlays["front_abs"], (52, 199, 89), 0.85),
                tint_overlay(front_overlays["front_quads"], (255, 159, 10), 0.85),
            ],
        ),
        (
            (22, 22, 26, 255),
            dark_tint(aligned["angle_180"]),
            [
                tint_overlay(back_overlays["back_back"], (255, 106, 36), 0.90),
                tint_overlay(back_overlays["back_glutes"], (255, 159, 10), 0.85),
                tint_overlay(back_overlays["back_calves"], (52, 199, 89), 0.85),
            ],
        ),
        (
            (255, 255, 255, 255),
            aligned["angle_000"],
            [
                tint_overlay(front_overlays["front_shoulders"], (255, 106, 36), 0.88),
                tint_overlay(front_overlays["front_biceps"], (52, 199, 89), 0.82),
                tint_overlay(front_overlays["front_forearms"], (255, 159, 10), 0.82),
            ],
        ),
        (
            (255, 255, 255, 255),
            aligned["angle_180"],
            [
                tint_overlay(back_overlays["back_triceps"], (255, 106, 36), 0.88),
                tint_overlay(back_overlays["back_hamstrings"], (255, 159, 10), 0.85),
                tint_overlay(back_overlays["back_shoulders"], (52, 199, 89), 0.80),
            ],
        ),
        (
            (22, 22, 26, 255),
            dark_tint(aligned["angle_045"]),
            [],
        ),
    ]

    for i, (bg_col, base, ovs) in enumerate(qa_cards):
        comp = Image.new("RGBA", (TARGET_W, TARGET_H), bg_col)
        comp = Image.alpha_composite(comp, base)
        for ov in ovs:
            comp = Image.alpha_composite(comp, ov)
        sheet.paste(comp.convert("RGB").resize((tw, th), Image.Resampling.LANCZOS), (i * tw, th))

    QA_PATH.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(QA_PATH)
    print(f"Saved QA contact sheet to {QA_PATH}")


if __name__ == "__main__":
    main()
