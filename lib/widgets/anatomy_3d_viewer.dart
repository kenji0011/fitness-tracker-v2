import 'dart:io' show zlib;
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/muscle_recovery_service.dart';

/// Compact decoded 3D human anatomy mesh loaded once from
/// `assets/anatomy/human_anatomy_3d.t3d` (CC0 1.0 sculpted athletic figure,
/// ~9.9k welded vertices, ~19.8k triangles, baked cavity AO + feathered
/// per-vertex masks for all 11 [MuscleGroup]s).
class TempoAnatomyMeshData {
  static const String assetPath = 'assets/anatomy/human_anatomy_3d.t3d';
  static const int muscleNone = 255;

  final int vertexCount;
  final int triangleCount;

  /// Interleaved `(x, y, z)` positions normalized so `y ∈ [-1, +1]`.
  final Float32List positions;

  /// Interleaved `(nx, ny, nz)` area-weighted unit vertex normals.
  final Float32List normals;

  /// Baked cavity & studio ambient occlusion per vertex in `[0.44, 1.0]`.
  final Float32List cavityAo;

  /// Top-2 feathered [MuscleGroup] indices (`0..10` or `255` for neutral clay).
  final Uint8List primaryGroup;
  final Float32List primaryWeight;
  final Uint8List secondaryGroup;
  final Float32List secondaryWeight;

  /// Triangle vertex indices (`triangleCount * 3`).
  final Uint16List indices;

  const TempoAnatomyMeshData({
    required this.vertexCount,
    required this.triangleCount,
    required this.positions,
    required this.normals,
    required this.cavityAo,
    required this.primaryGroup,
    required this.primaryWeight,
    required this.secondaryGroup,
    required this.secondaryWeight,
    required this.indices,
  });

  static TempoAnatomyMeshData? _cached;
  static Future<TempoAnatomyMeshData>? _inflight;

  /// Synchronously returns the cached mesh if already loaded.
  static TempoAnatomyMeshData? get cached => _cached;

  /// Loads and decodes the 3D anatomy mesh once, caching it globally for
  /// instant Frame-0 rendering across all screens.
  static Future<TempoAnatomyMeshData> load({AssetBundle? bundle}) {
    if (_cached != null) return Future<TempoAnatomyMeshData>.value(_cached!);
    if (bundle == null && _inflight != null) return _inflight!;
    final future = _decodeFromBundle(bundle ?? rootBundle);
    if (bundle == null) {
      _inflight = future;
    }
    return future;
  }

  static Future<TempoAnatomyMeshData> _decodeFromBundle(
    AssetBundle bundle,
  ) async {
    try {
      final byteData = await bundle.load(assetPath);
      final compressed = byteData.buffer.asUint8List(
        byteData.offsetInBytes,
        byteData.lengthInBytes,
      );
      final mesh = decodeBytes(compressed);
      _cached = mesh;
      return mesh;
    } finally {
      _inflight = null;
    }
  }

  /// Decodes a zlib-compressed `T3DM` v1 binary payload.
  static TempoAnatomyMeshData decodeBytes(List<int> compressed) {
    final rawList = zlib.decode(compressed);
    final raw = rawList is Uint8List ? rawList : Uint8List.fromList(rawList);
    final bd = ByteData.sublistView(raw);

    // Header: 4s magic ('T3DM'), uint16 version, uint16 flags, uint32 v, uint32 t
    if (raw.length < 16 ||
        raw[0] != 0x54 ||
        raw[1] != 0x33 ||
        raw[2] != 0x44 ||
        raw[3] != 0x4D) {
      throw const FormatException('Invalid T3DM anatomy mesh header');
    }
    final version = bd.getUint16(4, Endian.little);
    if (version != 1) {
      throw FormatException('Unsupported T3DM version: $version');
    }
    final vCount = bd.getUint32(8, Endian.little);
    final tCount = bd.getUint32(12, Endian.little);

    int off = 16;
    final pos = Float32List(vCount * 3);
    const invPosScale = 1.0 / 30000.0;
    for (int i = 0; i < vCount * 3; i++) {
      pos[i] = bd.getInt16(off, Endian.little) * invPosScale;
      off += 2;
    }

    final nrm = Float32List(vCount * 3);
    const invNrmScale = 1.0 / 127.0;
    for (int i = 0; i < vCount; i++) {
      double nx = bd.getInt8(off++) * invNrmScale;
      double ny = bd.getInt8(off++) * invNrmScale;
      double nz = bd.getInt8(off++) * invNrmScale;
      final len = math.sqrt(nx * nx + ny * ny + nz * nz);
      if (len > 1e-5) {
        final inv = 1.0 / len;
        nx *= inv;
        ny *= inv;
        nz *= inv;
      }
      final base = i * 3;
      nrm[base] = nx;
      nrm[base + 1] = ny;
      nrm[base + 2] = nz;
    }

    final ao = Float32List(vCount);
    const inv255 = 1.0 / 255.0;
    for (int i = 0; i < vCount; i++) {
      ao[i] = raw[off++] * inv255;
    }

    final g1 = Uint8List.fromList(raw.sublist(off, off + vCount));
    off += vCount;
    final w1 = Float32List(vCount);
    for (int i = 0; i < vCount; i++) {
      w1[i] = raw[off++] * inv255;
    }

    final g2 = Uint8List.fromList(raw.sublist(off, off + vCount));
    off += vCount;
    final w2 = Float32List(vCount);
    for (int i = 0; i < vCount; i++) {
      w2[i] = raw[off++] * inv255;
    }

    final idx = Uint16List(tCount * 3);
    for (int i = 0; i < tCount * 3; i++) {
      idx[i] = bd.getUint16(off, Endian.little);
      off += 2;
    }

    return TempoAnatomyMeshData(
      vertexCount: vCount,
      triangleCount: tCount,
      positions: pos,
      normals: nrm,
      cavityAo: ao,
      primaryGroup: g1,
      primaryWeight: w1,
      secondaryGroup: g2,
      secondaryWeight: w2,
      indices: idx,
    );
  }
}

/// Visual highlight parameters for one [MuscleGroup] on the 3D sculpture.
class AnatomyMusclePaint {
  final Color color;

  /// Blend strength over the neutral studio clay (`0.0..1.0`).
  final double strength;

  /// Adds subtle luminous focus lift for the currently inspected muscle.
  final bool focused;

  const AnatomyMusclePaint({
    required this.color,
    required this.strength,
    this.focused = false,
  });
}

/// Reactive camera state for paint-only 120Hz Impeller 3D orbit updates
/// (zero widget tree rebuilds during dragging, inertia, or focus flights).
class AnatomyCameraController extends ChangeNotifier {
  double _yawDeg;
  double _pitchDeg;
  double _zoom;
  Offset _pan;

  AnatomyCameraController({
    double yawDeg = 0.0,
    double pitchDeg = 5.0,
    double zoom = 1.0,
    Offset pan = Offset.zero,
  })  : _yawDeg = yawDeg,
        _pitchDeg = pitchDeg,
        _zoom = zoom,
        _pan = pan;

  double get yawDeg => _yawDeg;
  double get pitchDeg => _pitchDeg;
  double get zoom => _zoom;
  Offset get pan => _pan;

  double get normalizedYawDeg => ((_yawDeg % 360.0) + 360.0) % 360.0;

  bool get isBackFacing {
    final a = normalizedYawDeg;
    return a > 90.0 && a < 270.0;
  }

  void setPose({
    double? yawDeg,
    double? pitchDeg,
    double? zoom,
    Offset? pan,
  }) {
    bool changed = false;
    if (yawDeg != null && yawDeg != _yawDeg) {
      _yawDeg = yawDeg;
      changed = true;
    }
    if (pitchDeg != null && pitchDeg != _pitchDeg) {
      _pitchDeg = pitchDeg;
      changed = true;
    }
    if (zoom != null && zoom != _zoom) {
      _zoom = zoom;
      changed = true;
    }
    if (pan != null && pan != _pan) {
      _pan = pan;
      changed = true;
    }
    if (changed) notifyListeners();
  }
}

/// Zero-GC, 120Hz Impeller GPU renderer for [TempoAnatomyMeshData].
///
/// Transforms all vertices, computes 3-point studio clay lighting + Fresnel rim
/// + baked cavity AO + feathered per-muscle recovery colors, radix-sorts
/// visible triangles back-to-front in `O(N)` with 16-bit depth precision, and
/// renders the entire figure in a single `Canvas.drawVertices` GPU pass.
class TempoAnatomy3DEngine {
  final TempoAnatomyMeshData mesh;

  // Pre-allocated frame scratch buffers (zero GC allocations during orbit)
  final Float32List _screenXY;
  final Float32List _viewZ;
  final Int32List _vertexColors;
  final Int32List _visTri;
  final Int32List _visDepth;
  final Int32List _tmpTri;
  final Int32List _tmpDepth;
  final Int32List _counts = Int32List(256);
  final Uint16List _sortedIndices;

  // Compact 11-muscle lookup tables (zero Map lookups in inner vertex loop)
  final Float32List _mR = Float32List(11);
  final Float32List _mG = Float32List(11);
  final Float32List _mB = Float32List(11);
  final Float32List _mStrength = Float32List(11);
  final Float32List _mFocus = Float32List(11);

  int _lastVisCount = 0;

  // Normalized 3-point studio light vectors (constant across frames)
  static const double _l1x = 0.4193;
  static const double _l1y = 0.5391;
  static const double _l1z = 0.7310;
  static const double _l2x = -0.7616;
  static const double _l2y = 0.2016;
  static const double _l2z = 0.6159;
  static const double _h1x = 0.2248;
  static const double _h1y = 0.2890;
  static const double _h1z = 0.9306;

  static const double _cameraDist = 3.25;

  TempoAnatomy3DEngine(this.mesh)
      : _screenXY = Float32List(mesh.vertexCount * 2),
        _viewZ = Float32List(mesh.vertexCount),
        _vertexColors = Int32List(mesh.vertexCount),
        _visTri = Int32List(mesh.triangleCount),
        _visDepth = Int32List(mesh.triangleCount),
        _tmpTri = Int32List(mesh.triangleCount),
        _tmpDepth = Int32List(mesh.triangleCount),
        _sortedIndices = Uint16List(mesh.triangleCount * 3);

  void _populateMuscleTable(Map<MuscleGroup, AnatomyMusclePaint> styles) {
    for (int i = 0; i < 11; i++) {
      _mStrength[i] = 0.0;
      _mFocus[i] = 0.0;
    }
    for (final entry in styles.entries) {
      final idx = entry.key.index;
      if (idx < 0 || idx >= 11) continue;
      final st = entry.value;
      _mR[idx] = st.color.r;
      _mG[idx] = st.color.g;
      _mB[idx] = st.color.b;
      _mStrength[idx] = st.strength.clamp(0.0, 1.0);
      _mFocus[idx] = st.focused ? 1.0 : 0.0;
    }
  }

  /// Renders the 3D anatomy figure + optional studio pedestal ring into [canvas].
  void paint({
    required Canvas canvas,
    required Size size,
    required double yawDeg,
    required double pitchDeg,
    required double zoom,
    required Offset pan,
    required bool isDark,
    required Map<MuscleGroup, AnatomyMusclePaint> muscleStyles,
    required bool showPedestal,
  }) {
    if (size.width <= 1 || size.height <= 1) return;

    final yawRad = yawDeg * (math.pi / 180.0);
    final pitchRad = pitchDeg * (math.pi / 180.0);
    final cy = math.cos(yawRad);
    final sy = math.sin(yawRad);
    final cx = math.cos(pitchRad);
    final sx = math.sin(pitchRad);

    // Combined R = Rx(pitch) * Ry(yaw)
    final double r00 = cy;
    final double r02 = sy;
    final double r10 = sx * sy;
    final double r11 = cx;
    final double r12 = -sx * cy;
    final double r20 = -cx * sy;
    final double r21 = sx;
    final double r22 = cx * cy;

    final double baseScale = math.min(size.height * 1.38, size.width * 2.15);
    final double projScale = baseScale * zoom;
    final double centerX = size.width * 0.5 + pan.dx;
    final double centerY = size.height * 0.51 + pan.dy;

    if (showPedestal) {
      _paintStudioPedestal(
        canvas: canvas,
        size: size,
        centerX: centerX,
        centerY: centerY,
        projScale: projScale,
        r00: r00,
        r02: r02,
        r10: r10,
        r11: r11,
        r12: r12,
        r20: r20,
        r21: r21,
        r22: r22,
        isDark: isDark,
      );
    }

    _populateMuscleTable(muscleStyles);

    final vCount = mesh.vertexCount;
    final pos = mesh.positions;
    final nrm = mesh.normals;
    final ao = mesh.cavityAo;
    final g1 = mesh.primaryGroup;
    final w1 = mesh.primaryWeight;
    final g2 = mesh.secondaryGroup;
    final w2 = mesh.secondaryWeight;

    // Base sculptural studio clay albedo (calibrated for Light & Dark Mode)
    final double baseR = isDark ? 0.78 : 0.855;
    final double baseG = isDark ? 0.80 : 0.865;
    final double baseB = isDark ? 0.845 : 0.892;

    double zMin = 1e9;
    double zMax = -1e9;

    // 1. Transform vertices, project to screen space, and shade studio clay
    for (int i = 0; i < vCount; i++) {
      final p3 = i * 3;
      final px = pos[p3];
      final py = pos[p3 + 1];
      final pz = pos[p3 + 2];

      final vx = r00 * px + r02 * pz;
      final vy = r10 * px + r11 * py + r12 * pz;
      final vz = r20 * px + r21 * py + r22 * pz;

      final zCam = _cameraDist - vz;
      final invZ = projScale / zCam;
      final s2 = i * 2;
      _screenXY[s2] = centerX + vx * invZ;
      _screenXY[s2 + 1] = centerY - vy * invZ;
      _viewZ[i] = zCam;
      if (zCam < zMin) zMin = zCam;
      if (zCam > zMax) zMax = zCam;

      // Rotate smooth vertex normal
      final nx0 = nrm[p3];
      final ny0 = nrm[p3 + 1];
      final nz0 = nrm[p3 + 2];
      final nx = r00 * nx0 + r02 * nz0;
      final ny = r10 * nx0 + r11 * ny0 + r12 * nz0;
      final nz = r20 * nx0 + r21 * ny0 + r22 * nz0;

      // 3-point studio clay shading: velvety half-Lambert key + cool fill + rim + satin spec
      final dot1 = nx * _l1x + ny * _l1y + nz * _l1z;
      final nd1 = dot1 > 0.0 ? dot1 : 0.0;
      final hl = (dot1 * 0.5 + 0.5).clamp(0.0, 1.0);
      final diff1 = 0.62 * nd1 + 0.38 * hl * hl;

      final dot2 = nx * _l2x + ny * _l2y + nz * _l2z;
      final diff2 = dot2 > 0.0 ? dot2 : 0.0;

      final absNz = nz < 0.0 ? -nz : nz;
      final edge = 1.0 - (absNz > 1.0 ? 1.0 : absNz);
      final edgeSq = edge * edge;
      final rimUp = (ny * 0.45 + 0.65).clamp(0.0, 1.0);
      final rim = edgeSq * edge * rimUp;

      final dotH = nx * _h1x + ny * _h1y + nz * _h1z;
      double spec = 0.0;
      if (dotH > 0.0) {
        final h2 = dotH * dotH;
        final h4 = h2 * h2;
        final h8 = h4 * h4;
        spec = h8 * h8 * h4; // dotH^20 satin clay sheen
      }

      final vAo = ao[i];
      double lit;
      if (isDark) {
        lit = (0.21 + 0.62 * diff1 + 0.17 * diff2) * vAo +
            0.22 * rim +
            0.08 * spec;
      } else {
        // Gentle edge contour darkening lets alabaster clay separate crisply from white cards
        lit = (0.40 + 0.50 * diff1 + 0.15 * diff2) * vAo +
            0.05 * rim +
            0.07 * spec -
            0.115 * edgeSq * edge;
      }

      // Blend feathered per-muscle recovery tints (top-2 anatomical weights)
      double cr = baseR;
      double cg = baseG;
      double cb = baseB;
      double emissive = 0.0;

      final m1 = g1[i];
      if (m1 < 11) {
        final st1 = _mStrength[m1];
        if (st1 > 0.001) {
          final b = w1[i] * st1;
          final invB = 1.0 - b;
          cr = cr * invB + _mR[m1] * b;
          cg = cg * invB + _mG[m1] * b;
          cb = cb * invB + _mB[m1] * b;
          final foc = _mFocus[m1];
          emissive += b * ((isDark ? 0.14 : 0.07) + foc * (isDark ? 0.10 : 0.05));
        }
      }

      final m2 = g2[i];
      if (m2 < 11) {
        final st2 = _mStrength[m2];
        if (st2 > 0.001) {
          final b = w2[i] * st2;
          final invB = 1.0 - b;
          cr = cr * invB + _mR[m2] * b;
          cg = cg * invB + _mG[m2] * b;
          cb = cb * invB + _mB[m2] * b;
          final foc = _mFocus[m2];
          emissive += b * ((isDark ? 0.12 : 0.06) + foc * (isDark ? 0.08 : 0.04));
        }
      }

      final shade = lit + emissive;
      int ir = (cr * shade * 255.0).round();
      int ig = (cg * shade * 255.0).round();
      int ib = (cb * shade * 255.0).round();
      if (ir < 0) {
        ir = 0;
      } else if (ir > 255) {
        ir = 255;
      }
      if (ig < 0) {
        ig = 0;
      } else if (ig > 255) {
        ig = 255;
      }
      if (ib < 0) {
        ib = 0;
      } else if (ib > 255) {
        ib = 255;
      }
      _vertexColors[i] = 0xFF000000 | (ir << 16) | (ig << 8) | ib;
    }

    // 2. Backface culling + 16-bit inverted depth key (larger Z = further back = drawn first)
    final tCount = mesh.triangleCount;
    final idx = mesh.indices;
    final zRange = math.max(zMax - zMin, 1e-4);
    final zScale = 65535.0 / zRange;
    int visCount = 0;

    for (int t = 0; t < tCount; t++) {
      final t3 = t * 3;
      final i0 = idx[t3];
      final i1 = idx[t3 + 1];
      final i2 = idx[t3 + 2];

      final x0 = _screenXY[i0 * 2];
      final y0 = _screenXY[i0 * 2 + 1];
      final x1 = _screenXY[i1 * 2];
      final y1 = _screenXY[i1 * 2 + 1];
      final x2 = _screenXY[i2 * 2];
      final y2 = _screenXY[i2 * 2 + 1];

      // Screen Y points down, so front-facing CCW triangles have negative signed area
      final area2 = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0);
      if (area2 >= 0.0) continue;

      final zAvg = (_viewZ[i0] + _viewZ[i1] + _viewZ[i2]) * (1.0 / 3.0);
      int key = ((zMax - zAvg) * zScale).round();
      if (key < 0) {
        key = 0;
      } else if (key > 65535) {
        key = 65535;
      }
      _visTri[visCount] = t;
      _visDepth[visCount] = key;
      visCount++;
    }

    _lastVisCount = visCount;
    if (visCount == 0) return;

    // 3. 2-pass 8-bit LSB radix sort (16-bit depth precision, O(N), zero allocations)
    // Pass 1: low byte (bits 0..7)
    _counts.fillRange(0, 256, 0);
    for (int i = 0; i < visCount; i++) {
      _counts[_visDepth[i] & 0xFF]++;
    }
    int sum = 0;
    for (int b = 0; b < 256; b++) {
      final c = _counts[b];
      _counts[b] = sum;
      sum += c;
    }
    for (int i = 0; i < visCount; i++) {
      final d = _visDepth[i];
      final posOut = _counts[d & 0xFF]++;
      _tmpTri[posOut] = _visTri[i];
      _tmpDepth[posOut] = d;
    }

    // Pass 2: high byte (bits 8..15)
    _counts.fillRange(0, 256, 0);
    for (int i = 0; i < visCount; i++) {
      _counts[(_tmpDepth[i] >> 8) & 0xFF]++;
    }
    sum = 0;
    for (int b = 0; b < 256; b++) {
      final c = _counts[b];
      _counts[b] = sum;
      sum += c;
    }
    for (int i = 0; i < visCount; i++) {
      final d = _tmpDepth[i];
      final posOut = _counts[(d >> 8) & 0xFF]++;
      _visTri[posOut] = _tmpTri[i];
    }

    // 4. Pack sorted triangle indices & issue single Impeller GPU drawVertices pass
    for (int i = 0; i < visCount; i++) {
      final srcT = _visTri[i] * 3;
      final dstT = i * 3;
      _sortedIndices[dstT] = idx[srcT];
      _sortedIndices[dstT + 1] = idx[srcT + 1];
      _sortedIndices[dstT + 2] = idx[srcT + 2];
    }

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      _screenXY,
      colors: _vertexColors,
      indices: Uint16List.sublistView(_sortedIndices, 0, visCount * 3),
    );
    final paint = Paint()
      ..color = const Color(0xFFFFFFFF)
      ..isAntiAlias = true;
    canvas.drawVertices(vertices, BlendMode.modulate, paint);
    vertices.dispose();
  }

  /// Paints a soft perspective contact shadow & delicate 360° spatial orbit
  /// ring directly under the feet so the 3D figure feels grounded in space.
  void _paintStudioPedestal({
    required Canvas canvas,
    required Size size,
    required double centerX,
    required double centerY,
    required double projScale,
    required double r00,
    required double r02,
    required double r10,
    required double r11,
    required double r12,
    required double r20,
    required double r21,
    required double r22,
    required bool isDark,
  }) {
    const double floorY = -1.015;
    const double ringRadius = 0.56;

    // Project floor center for soft grounding shadow
    final cVy = r11 * floorY;
    final cVz = r21 * floorY;
    final cZ = _cameraDist - cVz;
    final footX = centerX;
    final footY = centerY - (cVy * projScale / cZ);
    final shadowW = (ringRadius * 1.42 * projScale / cZ).clamp(24.0, size.width);
    final shadowH = (shadowW * 0.16).clamp(8.0, 44.0);

    final shadowR = shadowW * 0.5;
    final shadowPaint = Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        shadowR,
        [
          Colors.black.withValues(alpha: isDark ? 0.44 : 0.13),
          Colors.black.withValues(alpha: isDark ? 0.16 : 0.045),
          Colors.transparent,
        ],
        const [0.0, 0.54, 1.0],
      );
    canvas.save();
    canvas.translate(footX, footY);
    canvas.scale(1.0, shadowH / shadowW);
    canvas.drawCircle(Offset.zero, shadowR, shadowPaint);
    canvas.restore();

    // Subtle 3D perspective orbit ring with a tiny front-facing orientation tick
    const int segs = 48;
    final path = Path();
    Offset? frontTick;
    for (int s = 0; s <= segs; s++) {
      final theta = (s / segs) * math.pi * 2.0;
      final wx = math.sin(theta) * ringRadius;
      final wz = math.cos(theta) * ringRadius;
      final vx = r00 * wx + r02 * wz;
      final vy = r10 * wx + r11 * floorY + r12 * wz;
      final vz = r20 * wx + r21 * floorY + r22 * wz;
      final zCam = _cameraDist - vz;
      final inv = projScale / zCam;
      final sx = centerX + vx * inv;
      final sy = centerY - vy * inv;
      if (s == 0) {
        path.moveTo(sx, sy);
        frontTick = Offset(sx, sy);
      } else {
        path.lineTo(sx, sy);
      }
    }
    path.close();

    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0
      ..color = (isDark ? Colors.white : Colors.black)
          .withValues(alpha: isDark ? 0.095 : 0.075);
    canvas.drawPath(path, ringPaint);

    if (frontTick != null) {
      final tickPaint = Paint()
        ..color = (isDark ? Colors.white : Colors.black)
            .withValues(alpha: isDark ? 0.42 : 0.28);
      canvas.drawCircle(frontTick, 2.3, tickPaint);
    }
  }

  /// Exact 3D frontmost-triangle hit test at screen-space [point], with a
  /// thumb-friendly 14 dp fallback radius for slender limbs (forearms/calves).
  MuscleGroup? hitTestMuscle(Offset point) {
    if (_lastVisCount == 0) return null;
    final px = point.dx;
    final py = point.dy;
    final idx = mesh.indices;
    final g1 = mesh.primaryGroup;
    final w1 = mesh.primaryWeight;
    final g2 = mesh.secondaryGroup;
    final w2 = mesh.secondaryWeight;

    // Walk front-to-back (end of back-to-front sorted list first)
    for (int i = _lastVisCount - 1; i >= 0; i--) {
      final t3 = _visTri[i] * 3;
      final i0 = idx[t3];
      final i1 = idx[t3 + 1];
      final i2 = idx[t3 + 2];

      final x0 = _screenXY[i0 * 2];
      final y0 = _screenXY[i0 * 2 + 1];
      final x1 = _screenXY[i1 * 2];
      final y1 = _screenXY[i1 * 2 + 1];
      final x2 = _screenXY[i2 * 2];
      final y2 = _screenXY[i2 * 2 + 1];

      // Fast AABB rejection
      final minX = x0 < x1 ? (x0 < x2 ? x0 : x2) : (x1 < x2 ? x1 : x2);
      if (px < minX) continue;
      final maxX = x0 > x1 ? (x0 > x2 ? x0 : x2) : (x1 > x2 ? x1 : x2);
      if (px > maxX) continue;
      final minY = y0 < y1 ? (y0 < y2 ? y0 : y2) : (y1 < y2 ? y1 : y2);
      if (py < minY) continue;
      final maxY = y0 > y1 ? (y0 > y2 ? y0 : y2) : (y1 > y2 ? y1 : y2);
      if (py > maxY) continue;

      // Exact barycentric check (triangles are front-facing -> denom < 0)
      final denom = (x1 - x0) * (y2 - y0) - (y1 - y0) * (x2 - x0);
      if (denom >= -1e-6) continue;
      final invDenom = 1.0 / denom;
      final u = ((x1 - px) * (y2 - py) - (y1 - py) * (x2 - px)) * invDenom;
      if (u < -1e-4) continue;
      final v = ((x2 - px) * (y0 - py) - (y2 - py) * (x0 - px)) * invDenom;
      if (v < -1e-4) continue;
      final w = 1.0 - u - v;
      if (w < -1e-4) continue;

      // Accumulate feathered muscle weights at the exact hit point
      final scores = Float32List(11);
      void accum(int vi, double bw) {
        final m1 = g1[vi];
        if (m1 < 11) scores[m1] += w1[vi] * bw;
        final m2 = g2[vi];
        if (m2 < 11) scores[m2] += w2[vi] * bw;
      }

      accum(i0, u);
      accum(i1, v);
      accum(i2, w);

      int bestIdx = -1;
      double bestScore = 0.14;
      for (int m = 0; m < 11; m++) {
        if (scores[m] > bestScore) {
          bestScore = scores[m];
          bestIdx = m;
        }
      }
      return bestIdx >= 0 ? MuscleGroup.values[bestIdx] : null;
    }

    // Thumb-friendly 14 dp edge tolerance (helps tapping slender arms/calves)
    const double maxDistSq = 14.0 * 14.0;
    double bestDistSq = maxDistSq;
    int bestMuscle = -1;
    final vCount = mesh.vertexCount;
    for (int i = 0; i < vCount; i++) {
      final m1 = g1[i];
      if (m1 >= 11 || w1[i] < 0.35) continue;
      final dx = _screenXY[i * 2] - px;
      final dy = _screenXY[i * 2 + 1] - py;
      final d2 = dx * dx + dy * dy;
      if (d2 < bestDistSq) {
        bestDistSq = d2;
        bestMuscle = m1;
      }
    }
    return bestMuscle >= 0 ? MuscleGroup.values[bestMuscle] : null;
  }
}

/// Real-time 120Hz Impeller 3D Human Anatomy canvas driven by an
/// [AnatomyCameraController] (zero widget rebuilds during orbit gestures).
class TempoAnatomy3DCanvas extends StatefulWidget {
  final AnatomyCameraController camera;
  final Map<MuscleGroup, AnatomyMusclePaint> muscleStyles;
  final bool isDark;
  final bool showPedestal;
  final ValueChanged<TempoAnatomy3DEngine>? onEngineReady;

  const TempoAnatomy3DCanvas({
    super.key,
    required this.camera,
    required this.muscleStyles,
    required this.isDark,
    this.showPedestal = true,
    this.onEngineReady,
  });

  @override
  State<TempoAnatomy3DCanvas> createState() => _TempoAnatomy3DCanvasState();
}

class _TempoAnatomy3DCanvasState extends State<TempoAnatomy3DCanvas> {
  TempoAnatomy3DEngine? _engine;

  @override
  void initState() {
    super.initState();
    final cached = TempoAnatomyMeshData.cached;
    if (cached != null) {
      _engine = TempoAnatomy3DEngine(cached);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _engine != null) {
          widget.onEngineReady?.call(_engine!);
        }
      });
    } else {
      _loadMesh();
    }
  }

  Future<void> _loadMesh() async {
    try {
      final mesh = await TempoAnatomyMeshData.load();
      if (!mounted) return;
      final engine = TempoAnatomy3DEngine(mesh);
      setState(() => _engine = engine);
      widget.onEngineReady?.call(engine);
    } catch (_) {
      // Gracefully stays blank if asset bundle is unavailable in isolated tests
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    if (engine == null) {
      return const SizedBox.expand();
    }
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.infinite,
        painter: _Anatomy3DPainter(
          engine: engine,
          camera: widget.camera,
          muscleStyles: widget.muscleStyles,
          isDark: widget.isDark,
          showPedestal: widget.showPedestal,
        ),
      ),
    );
  }
}

class _Anatomy3DPainter extends CustomPainter {
  final TempoAnatomy3DEngine engine;
  final AnatomyCameraController camera;
  final Map<MuscleGroup, AnatomyMusclePaint> muscleStyles;
  final bool isDark;
  final bool showPedestal;

  _Anatomy3DPainter({
    required this.engine,
    required this.camera,
    required this.muscleStyles,
    required this.isDark,
    required this.showPedestal,
  }) : super(repaint: camera);

  @override
  void paint(Canvas canvas, Size size) {
    engine.paint(
      canvas: canvas,
      size: size,
      yawDeg: camera.yawDeg,
      pitchDeg: camera.pitchDeg,
      zoom: camera.zoom,
      pan: camera.pan,
      isDark: isDark,
      muscleStyles: muscleStyles,
      showPedestal: showPedestal,
    );
  }

  @override
  bool shouldRepaint(covariant _Anatomy3DPainter oldDelegate) {
    return oldDelegate.engine != engine ||
        oldDelegate.camera != camera ||
        oldDelegate.isDark != isDark ||
        oldDelegate.showPedestal != showPedestal ||
        oldDelegate.muscleStyles != muscleStyles;
  }
}
