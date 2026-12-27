#!/usr/bin/env python3
"""
Builds Tempo's compact, offline-first 3D human anatomy binary mesh
(`assets/anatomy/human_anatomy_3d.t3d`) from the CC0 1.0 Public Domain
`heroic-male-base-mesh` GLB.

Pipeline:
  1. Welds UV-seam duplicate vertices into a single watertight smooth mesh.
  2. Normalizes coordinates to Y in [-1, +1] (crown = +1, soles = -1), centered
     on X/Z, facing +Z at yaw = 0°.
  3. Recomputes area-weighted smooth vertex normals.
  4. Bakes sculptural cavity curvature + studio ambient occlusion per vertex
     so every muscle contour pops under 120Hz real-time Gouraud lighting.
  5. Assigns anatomically calibrated 3D muscle group weights for all 11
     Tempo `MuscleGroup` enum values (0..10) with geodesic Laplacian feathering.
  6. Exports zlib-compressed compact binary `assets/anatomy/human_anatomy_3d.t3d`
     and renders a multi-angle visual QA sheet.
"""

from __future__ import annotations

import json
import math
import struct
import zlib
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw

REPO_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_GLB = Path(
    r"C:\Users\Kean\.gemini\antigravity\brain\1d8e5631-5288-4a9c-95d0-60ae8d322eec\scratch\meshes\heroic_male.glb"
)
OUT_ASSET = REPO_ROOT / "assets" / "anatomy" / "human_anatomy_3d.t3d"
QA_SHEET = Path(
    r"C:\Users\Kean\.gemini\antigravity\brain\1d8e5631-5288-4a9c-95d0-60ae8d322eec\scratch\meshes\anatomy_3d_qa.png"
)

# Exact MuscleGroup enum indices from lib/services/muscle_recovery_service.dart
MUSCLE_CHEST = 0
MUSCLE_SHOULDERS = 1
MUSCLE_BICEPS = 2
MUSCLE_TRICEPS = 3
MUSCLE_FOREARMS = 4
MUSCLE_ABS = 5
MUSCLE_QUADS = 6
MUSCLE_BACK = 7
MUSCLE_GLUTES = 8
MUSCLE_HAMSTRINGS = 9
MUSCLE_CALVES = 10
NUM_MUSCLES = 11
MUSCLE_NONE = 255


def load_and_weld_glb(path: Path) -> tuple[np.ndarray, np.ndarray]:
    data = path.read_bytes()
    c0_len, _ = struct.unpack_from("<I4s", data, 12)
    gltf = json.loads(data[20 : 20 + c0_len].decode("utf-8"))
    c1_off = 20 + c0_len
    c1_len, _ = struct.unpack_from("<I4s", data, c1_off)
    buf = data[c1_off + 8 : c1_off + 8 + c1_len]

    def read_acc(idx: int) -> np.ndarray:
        acc = gltf["accessors"][idx]
        bv = gltf["bufferViews"][acc["bufferView"]]
        off = bv.get("byteOffset", 0) + acc.get("byteOffset", 0)
        ct = {5126: np.float32, 5123: np.uint16, 5125: np.uint32}[acc["componentType"]]
        nc = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[acc["type"]]
        arr = np.frombuffer(buf, dtype=ct, count=acc["count"] * nc, offset=off)
        return arr.reshape(acc["count"], nc) if nc > 1 else arr

    prim = gltf["meshes"][0]["primitives"][0]
    raw_pos = read_acc(prim["attributes"]["POSITION"]).astype(np.float64)
    raw_idx = read_acc(prim["indices"]).astype(np.int32).reshape(-1, 3)

    # Weld vertices within 1e-4 meters (merges UV seams into watertight manifold)
    quant = np.round(raw_pos * 10000.0).astype(np.int64)
    _, unique_first, inverse = np.unique(
        quant, axis=0, return_index=True, return_inverse=True
    )
    pos = raw_pos[unique_first].astype(np.float64)
    tris = inverse[raw_idx].astype(np.int32)

    # Drop any degenerate triangles produced by welding
    valid = (
        (tris[:, 0] != tris[:, 1])
        & (tris[:, 1] != tris[:, 2])
        & (tris[:, 2] != tris[:, 0])
    )
    tris = tris[valid]

    # Normalize Y to [-1.0, +1.0], center X & Z cleanly
    ymin, ymax = pos[:, 1].min(), pos[:, 1].max()
    scale = 2.0 / (ymax - ymin)
    pos[:, 0] = (pos[:, 0] - 0.5 * (pos[:, 0].min() + pos[:, 0].max())) * scale
    pos[:, 1] = (pos[:, 1] - 0.5 * (ymin + ymax)) * scale
    pos[:, 2] = (pos[:, 2] - 0.5 * (pos[:, 2].min() + pos[:, 2].max())) * scale

    return pos.astype(np.float32), tris


def compute_smooth_normals(pos: np.ndarray, tris: np.ndarray) -> np.ndarray:
    p0 = pos[tris[:, 0]]
    p1 = pos[tris[:, 1]]
    p2 = pos[tris[:, 2]]
    fn = np.cross(p1 - p0, p2 - p0)  # area-weighted face normals
    nrm = np.zeros_like(pos, dtype=np.float64)
    np.add.at(nrm, tris[:, 0], fn)
    np.add.at(nrm, tris[:, 1], fn)
    np.add.at(nrm, tris[:, 2], fn)
    lengths = np.linalg.norm(nrm, axis=1, keepdims=True)
    nrm /= np.maximum(lengths, 1e-8)
    return nrm.astype(np.float32)


def build_adjacency(num_verts: int, tris: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    edges = np.vstack(
        [
            tris[:, [0, 1]],
            tris[:, [1, 0]],
            tris[:, [1, 2]],
            tris[:, [2, 1]],
            tris[:, [2, 0]],
            tris[:, [0, 2]],
        ]
    )
    # Deduplicate directed edges
    keys = edges[:, 0].astype(np.int64) * num_verts + edges[:, 1].astype(np.int64)
    _, uniq_idx = np.unique(keys, return_index=True)
    edges = edges[uniq_idx]
    return edges[:, 0], edges[:, 1]


def compute_sculptural_ao(
    pos: np.ndarray, nrm: np.ndarray, src: np.ndarray, dst: np.ndarray
) -> np.ndarray:
    """
    Computes multi-scale sculptural cavity & ambient occlusion in [0.42, 1.0]:
    - 1-ring & 2-ring concave crease darkening (accentuates pec shelf, abs,
      deltoid sulcus, biceps/triceps line, spinal furrow, quads, calves).
    - Gentle crevice occlusion in armpits, inner thighs, and under chin.
    - Subtle zenith studio hemisphere bounce.
    """
    n = len(pos)
    deg = np.bincount(src, minlength=n).astype(np.float32)
    deg = np.maximum(deg, 1.0)

    def neighbor_avg(arr: np.ndarray) -> np.ndarray:
        out = np.zeros_like(arr, dtype=np.float32)
        np.add.at(out, src, arr[dst])
        if arr.ndim == 2:
            return out / deg[:, None]
        return out / deg

    # 1-ring and 3-ring smoothed positions for fine + broad cavity depth
    p1 = neighbor_avg(pos)
    p2 = neighbor_avg(p1)
    p3 = neighbor_avg(p2)

    # Positive when vertex sits inside a concave crease/furrow
    cav_fine = np.sum((p1 - pos) * nrm, axis=1)
    cav_broad = np.sum((p3 - pos) * nrm, axis=1)

    # Convert curvature into sculptural clay AO
    ao_cav = 1.0 - np.clip(cav_fine * 26.0, -0.06, 0.24) - np.clip(
        cav_broad * 13.0, -0.05, 0.22
    )

    # Gentle studio hemisphere (top slightly brighter, downward-facing crevices darker)
    hemi = 0.88 + 0.12 * np.clip(nrm[:, 1] * 0.5 + 0.5, 0.0, 1.0)

    # Soft physical crevice darkening (armpits, inner upper thigh, under chin)
    x = np.abs(pos[:, 0])
    y = pos[:, 1]
    z = pos[:, 2]

    armpit = np.exp(
        -(((x - 0.215) / 0.055) ** 2 + ((y - 0.375) / 0.075) ** 2 + ((z + 0.01) / 0.12) ** 2)
    )
    inner_thigh = np.exp(
        -(((x - 0.03) / 0.055) ** 2 + ((y + 0.15) / 0.11) ** 2 + ((z - 0.0) / 0.14) ** 2)
    )
    under_chin = np.exp(
        -(((x - 0.0) / 0.08) ** 2 + ((y - 0.725) / 0.045) ** 2 + ((z - 0.07) / 0.07) ** 2)
    ) * np.clip(-nrm[:, 1] + 0.3, 0.0, 1.0)

    crevice = 1.0 - 0.20 * armpit - 0.14 * inner_thigh - 0.14 * under_chin

    ao = np.clip(ao_cav * hemi * crevice, 0.44, 1.0).astype(np.float32)
    # One gentle smoothing pass to remove any micro-triangle jitter
    ao = (0.72 * ao + 0.28 * neighbor_avg(ao)).astype(np.float32)
    return np.clip(ao, 0.44, 1.0)


def smoothstep(edge0: float, edge1: float, x: np.ndarray) -> np.ndarray:
    t = np.clip((x - edge0) / (edge1 - edge0), 0.0, 1.0)
    return t * t * (3.0 - 2.0 * t)


def band(x: np.ndarray, lo: float, hi: float, feather: float) -> np.ndarray:
    return smoothstep(lo - feather, lo + feather, x) * (
        1.0 - smoothstep(hi - feather, hi + feather, x)
    )


def compute_muscle_weights(
    pos: np.ndarray, nrm: np.ndarray, src: np.ndarray, dst: np.ndarray
) -> tuple[np.ndarray, np.ndarray, np.ndarray, np.ndarray]:
    """
    Computes smooth 3D anatomical muscle masks for all 11 Tempo muscle groups,
    then runs topological Laplacian diffusion so borders wrap cleanly around
    the 3D anatomy at every viewing angle.
    """
    n = len(pos)
    x = np.abs(pos[:, 0])
    y = pos[:, 1]
    z = pos[:, 2]
    nx = np.abs(nrm[:, 0])
    ny = nrm[:, 1]
    nz = nrm[:, 2]

    w = np.zeros((n, NUM_MUSCLES), dtype=np.float32)

    # Torso vs Arm boundary curve as a function of Y:
    # Above y = 0.38 torso widens smoothly up to the shoulder joint (~0.215);
    # below y = 0.38 torso tapers to waist (~0.185) while arms diverge outward.
    arm_split_x = np.where(
        y >= 0.40,
        0.215 + (y - 0.40) * 0.18,
        np.where(y >= 0.15, 0.215, 0.245),
    )
    is_torso = 1.0 - smoothstep(arm_split_x - 0.022, arm_split_x + 0.022, x)
    is_arm = smoothstep(arm_split_x - 0.020, arm_split_x + 0.024, x)

    # Approximate arm centerline Z along its length (shifts forward toward hand)
    arm_z_center = np.interp(y, [-0.05, 0.15, 0.34, 0.56], [0.04, -0.015, -0.052, -0.055])
    arm_z_rel = z - arm_z_center

    # Approximate thigh & calf centerline Z
    thigh_z_center = np.interp(y, [-0.48, -0.28, -0.08], [-0.025, 0.005, 0.015])
    thigh_z_rel = z - thigh_z_center
    calf_z_center = np.interp(y, [-0.84, -0.64, -0.48], [-0.075, -0.070, -0.035])
    calf_z_rel = z - calf_z_center

    # 0. CHEST (Pectoralis Major): anterior upper torso strictly below clavicle
    chest_y = band(y, 0.405, 0.590, 0.022)
    chest_x = 1.0 - smoothstep(0.188, 0.228, x)
    chest_front = smoothstep(0.025, 0.075, z) * smoothstep(0.14, 0.44, nz)
    # Exclude neck / clavicle hollow at top center
    throat_cut = 1.0 - smoothstep(0.555, 0.605, y) * (1.0 - smoothstep(0.04, 0.11, x))
    w[:, MUSCLE_CHEST] = chest_y * chest_x * chest_front * throat_cut

    # 1. SHOULDERS (Deltoids — wraps smoothly anterior, lateral & posterior!)
    delt_y = band(y, 0.460, 0.648, 0.026)
    # Taper lower outer edge of deltoid into V-insertion on lateral humerus
    delt_low_taper = smoothstep(0.435 + 0.045 * (1.0 - nx), 0.480 + 0.035 * (1.0 - nx), y)
    delt_x = smoothstep(0.188, 0.232, x) * (1.0 - smoothstep(0.355, 0.395, x))
    w[:, MUSCLE_SHOULDERS] = delt_y * delt_low_taper * delt_x

    # 2. BICEPS (Anterior & anteromedial upper arm)
    upper_arm_y = band(y, 0.255, 0.465, 0.024)
    bicep_front = smoothstep(-0.022, 0.018, arm_z_rel) * smoothstep(-0.22, 0.18, nz)
    w[:, MUSCLE_BICEPS] = is_arm * upper_arm_y * bicep_front

    # 3. TRICEPS (Posterior & posterolateral upper arm)
    tricep_y = band(y, 0.255, 0.470, 0.024)
    tricep_back = (1.0 - smoothstep(-0.028, 0.012, arm_z_rel)) * (
        1.0 - smoothstep(-0.20, 0.20, nz)
    )
    w[:, MUSCLE_TRICEPS] = is_arm * tricep_y * tricep_back

    # 4. FOREARMS (Full circumference of lower arm, elbow to wrist — hands stay pure clay!)
    forearm_y = band(y, 0.098, 0.255, 0.022)
    forearm_x = smoothstep(0.32, 0.365, x) * (1.0 - smoothstep(0.485, 0.520, x))
    w[:, MUSCLE_FOREARMS] = is_arm * forearm_y * forearm_x

    # 5. ABS & CORE (Rectus Abdominis + Obliques, cleanly above waistband line)
    abs_y = band(y, 0.118, 0.395, 0.024)
    abs_x = 1.0 - smoothstep(0.155, 0.195, x)
    abs_front = smoothstep(-0.015, 0.038, z) * smoothstep(-0.08, 0.25, nz)
    w[:, MUSCLE_ABS] = is_torso * abs_y * abs_x * abs_front

    # 7. BACK (Traps + Rhomboids + Lats + Erectors)
    back_y = band(y, 0.115, 0.665, 0.026)
    # Upper trapezius tapers cleanly toward neck base above y = 0.58
    trap_x_limit = np.where(y > 0.58, np.interp(y, [0.58, 0.69], [0.215, 0.090]), 0.235)
    back_x = 1.0 - smoothstep(trap_x_limit - 0.024, trap_x_limit + 0.022, x)
    back_rear = (1.0 - smoothstep(-0.035, 0.035, z)) * (1.0 - smoothstep(-0.22, 0.18, nz))
    # Include upper trap crest facing upward-back behind neck
    trap_crest = (
        band(y, 0.575, 0.685, 0.024)
        * (1.0 - smoothstep(0.06, 0.185, x))
        * (1.0 - smoothstep(-0.02, 0.035, z))
        * smoothstep(0.15, 0.60, ny)
    )
    w[:, MUSCLE_BACK] = np.maximum(is_torso * back_y * back_x * back_rear, trap_crest)

    # 8. GLUTES (Posterior pelvis from iliac crest down to gluteal fold)
    glute_y = band(y, -0.135, 0.095, 0.024)
    glute_x = 1.0 - smoothstep(0.215, 0.255, x)
    glute_rear = (1.0 - smoothstep(-0.035, 0.022, z)) * (1.0 - smoothstep(-0.18, 0.20, nz))
    w[:, MUSCLE_GLUTES] = glute_y * glute_x * glute_rear

    # 6. QUADS (Anterior & anterolateral thigh, hip crease to above kneecap)
    quad_y = band(y, -0.455, -0.060, 0.026)
    # Keep central groin / briefs center line tasteful & neutral above y = -0.16
    groin_cut = 1.0 - smoothstep(-0.165, -0.105, y) * (1.0 - smoothstep(0.065, 0.115, x))
    quad_x = smoothstep(0.025, 0.060, x) * (1.0 - smoothstep(0.235, 0.270, x))
    quad_front = smoothstep(-0.020, 0.025, thigh_z_rel) * smoothstep(-0.22, 0.18, nz)
    w[:, MUSCLE_QUADS] = quad_y * quad_x * quad_front * groin_cut

    # 9. HAMSTRINGS (Posterior thigh, gluteal fold to back of knee)
    ham_y = band(y, -0.465, -0.145, 0.024)
    ham_x = smoothstep(0.030, 0.065, x) * (1.0 - smoothstep(0.230, 0.265, x))
    ham_rear = (1.0 - smoothstep(-0.022, 0.020, thigh_z_rel)) * (
        1.0 - smoothstep(-0.18, 0.20, nz)
    )
    w[:, MUSCLE_HAMSTRINGS] = ham_y * ham_x * ham_rear

    # 10. CALVES (Gastrocnemius & Soleus — posterior & lateral lower leg)
    calf_y = band(y, -0.815, -0.495, 0.026)
    calf_x = smoothstep(0.075, 0.105, x) * (1.0 - smoothstep(0.255, 0.285, x))
    # Exclude narrow front tibial crest while wrapping around outer & inner calf heads
    calf_rear = (1.0 - smoothstep(-0.010, 0.045, calf_z_rel)) * (
        1.0 - smoothstep(0.25, 0.65, nz)
    )
    w[:, MUSCLE_CALVES] = calf_y * calf_x * calf_rear

    # Hard-exclude head, hands/wrists, and feet so smoothing never bleeds onto them
    head_mask = smoothstep(0.700, 0.750, y)
    hand_mask = smoothstep(0.455, 0.505, x) * (1.0 - smoothstep(0.075, 0.115, y))
    foot_mask = 1.0 - smoothstep(-0.875, -0.825, y)
    neutral_keep = np.clip(1.0 - np.maximum.reduce([head_mask, hand_mask, foot_mask]), 0.0, 1.0)
    w *= neutral_keep[:, None]

    # Topological Laplacian feathering (4 passes) for silky anatomical blends
    deg = np.maximum(np.bincount(src, minlength=n).astype(np.float32), 1.0)
    for _ in range(4):
        acc = np.zeros_like(w)
        np.add.at(acc, src, w[dst])
        avg = acc / deg[:, None]
        w = 0.55 * w + 0.45 * avg
        w *= neutral_keep[:, None]

    # Extract top-2 muscle influences per vertex
    order = np.argsort(-w, axis=1)
    g1 = order[:, 0].astype(np.uint8)
    w1 = w[np.arange(n), g1]
    g2 = order[:, 1].astype(np.uint8)
    w2 = w[np.arange(n), g2]

    # Clean noise floor & normalize when sum > 1
    g1 = np.where(w1 < 0.04, MUSCLE_NONE, g1).astype(np.uint8)
    w1 = np.where(g1 == MUSCLE_NONE, 0.0, w1)
    g2 = np.where(w2 < 0.06, MUSCLE_NONE, g2).astype(np.uint8)
    w2 = np.where(g2 == MUSCLE_NONE, 0.0, w2)

    total = w1 + w2
    over = total > 1.0
    w1 = np.where(over, w1 / np.maximum(total, 1e-6), w1)
    w2 = np.where(over, w2 / np.maximum(total, 1e-6), w2)

    return g1, w1, g2, w2


def export_binary(
    out_path: Path,
    pos: np.ndarray,
    nrm: np.ndarray,
    ao: np.ndarray,
    g1: np.ndarray,
    w1: np.ndarray,
    g2: np.ndarray,
    w2: np.ndarray,
    tris: np.ndarray,
) -> None:
    """
    Binary format `T3DM` (zlib compressed):
      Header (16 bytes):
        magic: 4s ('T3DM')
        version: uint16 (1)
        flags: uint16 (0)
        vertexCount: uint32
        triangleCount: uint32
      Payload (contiguous struct-of-arrays for fast Dart typed-data loading):
        posInt16: vertexCount * 3 * int16 (value = round(coord * 30000))
        nrmInt8:  vertexCount * 3 * int8  (value = round(n * 127))
        aoUint8:  vertexCount * uint8     (value = round(ao * 255))
        g1Uint8:  vertexCount * uint8
        w1Uint8:  vertexCount * uint8
        g2Uint8:  vertexCount * uint8
        w2Uint8:  vertexCount * uint8
        indices:  triangleCount * 3 * uint16
    """
    n = len(pos)
    t = len(tris)
    assert n <= 65535, f"Vertex count {n} exceeds uint16 index limit"

    header = struct.pack("<4sHHII", b"T3DM", 1, 0, n, t)
    pos_i16 = np.clip(np.round(pos * 30000.0), -32767, 32767).astype("<i2")
    nrm_i8 = np.clip(np.round(nrm * 127.0), -127, 127).astype("i1")
    ao_u8 = np.clip(np.round(ao * 255.0), 0, 255).astype("u1")
    w1_u8 = np.clip(np.round(w1 * 255.0), 0, 255).astype("u1")
    w2_u8 = np.clip(np.round(w2 * 255.0), 0, 255).astype("u1")
    idx_u16 = tris.astype("<u2")

    raw = (
        header
        + pos_i16.tobytes()
        + nrm_i8.tobytes()
        + ao_u8.tobytes()
        + g1.astype("u1").tobytes()
        + w1_u8.tobytes()
        + g2.astype("u1").tobytes()
        + w2_u8.tobytes()
        + idx_u16.tobytes()
    )
    compressed = zlib.compress(raw, level=9)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(compressed)
    print(
        f"Exported {out_path.name}: {n} verts, {t} tris | "
        f"raw {len(raw)/1024:.1f} KB -> zlib {len(compressed)/1024:.1f} KB"
    )


def render_qa_tile(
    pos: np.ndarray,
    nrm: np.ndarray,
    ao: np.ndarray,
    g1: np.ndarray,
    w1: np.ndarray,
    g2: np.ndarray,
    w2: np.ndarray,
    tris: np.ndarray,
    yaw_deg: float,
    pitch_deg: float,
    muscle_colors: dict[int, tuple[float, float, float, float]],
    is_dark: bool,
    w: int = 240,
    h: int = 340,
) -> Image.Image:
    ry = math.radians(yaw_deg)
    rx = math.radians(pitch_deg)
    cy, sy = math.cos(ry), math.sin(ry)
    cx, sx = math.cos(rx), math.sin(rx)
    # Yaw around Y, then pitch around X
    Ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]], dtype=np.float32)
    Rx = np.array([[1, 0, 0], [0, cx, -sx], [0, sx, cx]], dtype=np.float32)
    R = Rx @ Ry

    vp = pos @ R.T
    vn = nrm @ R.T

    # 3-point studio clay shading (mirrors Dart renderer math)
    L1 = np.array([0.42, 0.54, 0.73], dtype=np.float32)
    L1 /= np.linalg.norm(L1)
    L2 = np.array([-0.68, 0.18, 0.55], dtype=np.float32)
    L2 /= np.linalg.norm(L2)
    H1 = L1 + np.array([0.0, 0.0, 1.0], dtype=np.float32)
    H1 /= np.linalg.norm(H1)

    nd1 = np.clip(vn @ L1, 0.0, 1.0)
    half_lambert = np.clip(vn @ L1 * 0.5 + 0.5, 0.0, 1.0)
    diff1 = 0.62 * nd1 + 0.38 * (half_lambert * half_lambert)
    diff2 = np.clip(vn @ L2, 0.0, 1.0)
    rim = np.power(np.clip(1.0 - np.abs(vn[:, 2]), 0.0, 1.0), 2.3) * np.clip(
        vn[:, 1] * 0.45 + 0.65, 0.0, 1.0
    )
    spec = np.power(np.clip(vn @ H1, 0.0, 1.0), 20.0)

    if is_dark:
        base_r, base_g, base_b = 0.78, 0.80, 0.85
        lit = (0.20 + 0.62 * diff1 + 0.18 * diff2) * ao + 0.20 * rim + 0.08 * spec
        bg = (22, 24, 30)
    else:
        base_r, base_g, base_b = 0.86, 0.87, 0.90
        lit = (0.38 + 0.52 * diff1 + 0.16 * diff2) * ao + 0.06 * rim + 0.07 * spec
        # Subtle edge contour darkening in Light Mode so alabaster clay pops off white
        edge_contour = np.power(np.clip(1.0 - np.abs(vn[:, 2]), 0.0, 1.0), 2.5)
        lit = lit - 0.14 * edge_contour
        bg = (244, 245, 248)

    r = np.full(len(pos), base_r, dtype=np.float32)
    g = np.full(len(pos), base_g, dtype=np.float32)
    b = np.full(len(pos), base_b, dtype=np.float32)
    emissive = np.zeros(len(pos), dtype=np.float32)

    # Blend per-muscle recovery colors
    for m_id, (mr, mg, mb, strength) in muscle_colors.items():
        if strength <= 0.0:
            continue
        mw = np.where(g1 == m_id, w1, 0.0) + np.where(g2 == m_id, w2, 0.0)
        blend = np.clip(mw * strength, 0.0, 1.0)
        r = r * (1.0 - blend) + mr * blend
        g = g * (1.0 - blend) + mg * blend
        b = b * (1.0 - blend) + mb * blend
        emissive += blend * (0.14 if is_dark else 0.06)

    cr = np.clip(r * (lit + emissive) * 255.0, 0, 255)
    cg = np.clip(g * (lit + emissive) * 255.0, 0, 255)
    cb = np.clip(b * (lit + emissive) * 255.0, 0, 255)

    # Perspective projection
    z_cam = 3.2 - vp[:, 2]
    scale = h * 1.44
    px = vp[:, 0] / z_cam * scale + w * 0.5
    py = -vp[:, 1] / z_cam * scale + h * 0.5

    p0x, p0y = px[tris[:, 0]], py[tris[:, 0]]
    p1x, p1y = px[tris[:, 1]], py[tris[:, 1]]
    p2x, p2y = px[tris[:, 2]], py[tris[:, 2]]
    area = (p1x - p0x) * (p2y - p0y) - (p1y - p0y) * (p2x - p0x)
    front = np.where(area < 0)[0]
    tz = (z_cam[tris[front, 0]] + z_cam[tris[front, 1]] + z_cam[tris[front, 2]]) / 3.0
    order = front[np.argsort(-tz)]

    im = Image.new("RGB", (w, h), bg)
    dr = ImageDraw.Draw(im)
    for ti in order:
        i0, i1, i2 = tris[ti]
        col = (
            int((cr[i0] + cr[i1] + cr[i2]) / 3.0),
            int((cg[i0] + cg[i1] + cg[i2]) / 3.0),
            int((cb[i0] + cb[i1] + cb[i2]) / 3.0),
        )
        dr.polygon(
            [(float(px[i0]), float(py[i0])), (float(px[i1]), float(py[i1])), (float(px[i2]), float(py[i2]))],
            fill=col,
        )
    return im


def main() -> None:
    pos, tris = load_and_weld_glb(DEFAULT_GLB)
    nrm = compute_smooth_normals(pos, tris)
    src, dst = build_adjacency(len(pos), tris)
    ao = compute_sculptural_ao(pos, nrm, src, dst)
    g1, w1, g2, w2 = compute_muscle_weights(pos, nrm, src, dst)

    names = [
        "chest", "shoulders", "biceps", "triceps", "forearms",
        "abs", "quads", "back", "glutes", "hamstrings", "calves",
    ]
    print("Muscle vertex coverage (weight >= 0.25):")
    for m_id, name in enumerate(names):
        cnt = int(np.sum(((g1 == m_id) & (w1 >= 0.25)) | ((g2 == m_id) & (w2 >= 0.25))))
        print(f"  [{m_id:2d}] {name:12s}: {cnt:4d} verts")

    export_binary(OUT_ASSET, pos, nrm, ao, g1, w1, g2, w2, tris)

    # Render QA Sheet (3 rows x 5 cols)
    tw, th = 240, 340
    sheet = Image.new("RGB", (tw * 5, th * 3), (12, 13, 16))

    # Row 1: Studio clay (Dark 0°, Dark 38° pitch +14°, Dark 90°, Dark 180°, Light 25°)
    row1 = [
        (0, 4, {}, True),
        (38, 14, {}, True),
        (90, 4, {}, True),
        (180, 4, {}, True),
        (28, 6, {}, False),
    ]
    for c_idx, (yaw, pitch, cols, dark) in enumerate(row1):
        sheet.paste(
            render_qa_tile(pos, nrm, ao, g1, w1, g2, w2, tris, yaw, pitch, cols, dark, tw, th),
            (c_idx * tw, 0),
        )

    # Row 2: All 11 muscle regions color-coded across 0°, 45°, 90°, 135°, 180°
    atlas_colors = {
        MUSCLE_CHEST: (1.00, 0.36, 0.16, 0.90),
        MUSCLE_SHOULDERS: (0.98, 0.65, 0.10, 0.90),
        MUSCLE_BICEPS: (0.20, 0.80, 0.45, 0.90),
        MUSCLE_TRICEPS: (0.22, 0.68, 0.98, 0.90),
        MUSCLE_FOREARMS: (0.72, 0.40, 0.96, 0.90),
        MUSCLE_ABS: (0.96, 0.30, 0.56, 0.90),
        MUSCLE_QUADS: (0.20, 0.82, 0.84, 0.90),
        MUSCLE_BACK: (1.00, 0.42, 0.18, 0.90),
        MUSCLE_GLUTES: (0.96, 0.72, 0.16, 0.90),
        MUSCLE_HAMSTRINGS: (0.30, 0.82, 0.44, 0.90),
        MUSCLE_CALVES: (0.36, 0.62, 0.98, 0.90),
    }
    for c_idx, yaw in enumerate([0, 45, 90, 135, 180]):
        sheet.paste(
            render_qa_tile(pos, nrm, ao, g1, w1, g2, w2, tris, yaw, 6, atlas_colors, True, tw, th),
            (c_idx * tw, th),
        )

    # Row 3: Realistic Recovery scenario (Fatigued Chest/Back orange, Recovering Shoulders/Glutes amber, Selected Quads green)
    rec_colors = {
        MUSCLE_CHEST: (1.00, 0.44, 0.18, 0.88),
        MUSCLE_BACK: (1.00, 0.44, 0.18, 0.88),
        MUSCLE_SHOULDERS: (1.00, 0.65, 0.08, 0.78),
        MUSCLE_GLUTES: (1.00, 0.65, 0.08, 0.78),
        MUSCLE_QUADS: (0.20, 0.82, 0.42, 0.80),
    }
    row3 = [
        (0, 6, rec_colors, True),
        (36, 10, rec_colors, True),
        (180, 6, rec_colors, True),
        (24, 6, rec_colors, False),
        (152, 8, rec_colors, False),
    ]
    for c_idx, (yaw, pitch, cols, dark) in enumerate(row3):
        sheet.paste(
            render_qa_tile(pos, nrm, ao, g1, w1, g2, w2, tris, yaw, pitch, cols, dark, tw, th),
            (c_idx * tw, th * 2),
        )

    QA_SHEET.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(QA_SHEET)
    print(f"Saved QA contact sheet to {QA_SHEET}")


if __name__ == "__main__":
    main()
