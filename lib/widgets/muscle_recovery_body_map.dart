import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/muscle_recovery_service.dart';
import '../theme/app_colors.dart';
import 'liquid_glass_surface.dart';

/// Camera target for zooming directly onto a specific anatomical muscle group
/// on Tempo's Nano Banana 3D anatomy figure.
class _MuscleFocusTarget {
  final double yawDeg; // 0 = Front, 180 = Back
  final double zoom;

  /// Normalized focal point `(nx, ny)` inside the `600×900` figure canvas.
  final Offset focalNormalized;

  const _MuscleFocusTarget({
    required this.yawDeg,
    required this.zoom,
    required this.focalNormalized,
  });
}

/// Interactive Nano Banana 3D Muscle Recovery card for Tempo's
/// Progress → Recovery tab.
///
/// Features:
/// - **8-angle 360° Nano Banana 3D turntable** with inertial spin, smoothstep
///   cross-angle blending, subtle micro-perspective, and modulated per-muscle
///   front/back recovery overlays.
/// - **Readiness distribution bar** summarizing Ready / Recovering / Fatigued
///   muscle groups at a glance.
/// - **Tempo capsule pill muscle focus selector**: tapping any pill spins the
///   3D figure smoothly to its canonical view and zooms onto that region.
/// - **Pinch-to-zoom (`1.0×` – `2.8×`)**, pan, double-tap zoom, and tap-on-body
///   inspection in both Light Mode and Dark Mode.
class MuscleRecoveryCard extends StatefulWidget {
  final MuscleRecoveryReport report;

  const MuscleRecoveryCard({
    super.key,
    required this.report,
  });

  @override
  State<MuscleRecoveryCard> createState() => _MuscleRecoveryCardState();
}

class _MuscleRecoveryCardState extends State<MuscleRecoveryCard>
    with TickerProviderStateMixin {
  static const double _minZoom = 1.0;
  static const double _maxZoom = 2.8;
  static const double _figureAspect = 600.0 / 900.0;

  /// Ordered all-11 muscle pills so every body part is always 1 tap away.
  static const List<MuscleGroup> _allMuscleButtons = [
    MuscleGroup.chest,
    MuscleGroup.shoulders,
    MuscleGroup.biceps,
    MuscleGroup.abs,
    MuscleGroup.forearms,
    MuscleGroup.quads,
    MuscleGroup.back,
    MuscleGroup.triceps,
    MuscleGroup.glutes,
    MuscleGroup.hamstrings,
    MuscleGroup.calves,
  ];

  /// Exact zoom & focal point calibration on the `600×900` Nano Banana renders.
  static const Map<MuscleGroup, _MuscleFocusTarget> _muscleTargets = {
    MuscleGroup.chest: _MuscleFocusTarget(
      yawDeg: 0.0,
      zoom: 2.25,
      focalNormalized: Offset(0.50, 0.265),
    ),
    MuscleGroup.shoulders: _MuscleFocusTarget(
      yawDeg: 0.0,
      zoom: 2.20,
      focalNormalized: Offset(0.50, 0.250),
    ),
    MuscleGroup.biceps: _MuscleFocusTarget(
      yawDeg: 0.0,
      zoom: 2.20,
      focalNormalized: Offset(0.50, 0.340),
    ),
    MuscleGroup.abs: _MuscleFocusTarget(
      yawDeg: 0.0,
      zoom: 2.25,
      focalNormalized: Offset(0.50, 0.395),
    ),
    MuscleGroup.forearms: _MuscleFocusTarget(
      yawDeg: 0.0,
      zoom: 2.05,
      focalNormalized: Offset(0.50, 0.445),
    ),
    MuscleGroup.quads: _MuscleFocusTarget(
      yawDeg: 0.0,
      zoom: 2.15,
      focalNormalized: Offset(0.50, 0.595),
    ),
    MuscleGroup.back: _MuscleFocusTarget(
      yawDeg: 180.0,
      zoom: 2.10,
      focalNormalized: Offset(0.50, 0.310),
    ),
    MuscleGroup.triceps: _MuscleFocusTarget(
      yawDeg: 180.0,
      zoom: 2.20,
      focalNormalized: Offset(0.50, 0.335),
    ),
    MuscleGroup.glutes: _MuscleFocusTarget(
      yawDeg: 180.0,
      zoom: 2.30,
      focalNormalized: Offset(0.50, 0.495),
    ),
    MuscleGroup.hamstrings: _MuscleFocusTarget(
      yawDeg: 180.0,
      zoom: 2.20,
      focalNormalized: Offset(0.50, 0.625),
    ),
    MuscleGroup.calves: _MuscleFocusTarget(
      yawDeg: 180.0,
      zoom: 2.25,
      focalNormalized: Offset(0.50, 0.800),
    ),
  };

  MuscleGroup _selectedGroup = MuscleGroup.chest;
  MuscleGroup? _zoomedMuscle;
  bool _precached = false;

  // Continuous 360° turntable angle in degrees (0 = Front, 180 = Back)
  double _yawDeg = 0.0;
  double _zoom = 1.0;
  Offset _pan = Offset.zero;
  Size _stageSize = const Size(300, 336);

  late final AnimationController _cameraController;
  late final AnimationController _inertiaController;
  Animation<double>? _yawAnim;
  Animation<double>? _zoomAnim;
  Animation<Offset>? _panAnim;

  // Raw multi-touch pinch tracking (never fights parent vertical scroll)
  final Map<int, Offset> _pointers = <int, Offset>{};
  double? _pinchStartDistance;
  double _pinchStartZoom = 1.0;
  Offset? _pinchLastFocal;
  bool _isPinching = false;

  @override
  void initState() {
    super.initState();
    _selectedGroup = widget.report.fatiguedGroups.isNotEmpty
        ? widget.report.fatiguedGroups.first
        : MuscleGroup.chest;
    _yawDeg = _muscleTargets[_selectedGroup]?.yawDeg ?? 0.0;

    _cameraController = AnimationController(
      vsync: this,
      duration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 420),
      ),
    )..addListener(() {
        setState(() {
          if (_yawAnim != null) _yawDeg = _yawAnim!.value;
          if (_zoomAnim != null) _zoom = _zoomAnim!.value;
          if (_panAnim != null) _pan = _panAnim!.value;
        });
      });

    _inertiaController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        setState(() {
          _yawDeg = _inertiaController.value;
        });
      });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_precached) {
      _precached = true;
      for (final asset in _NanoBananaTurntable.allAssets) {
        precacheImage(AssetImage(asset), context);
      }
    }
  }

  @override
  void dispose() {
    _cameraController.dispose();
    _inertiaController.dispose();
    super.dispose();
  }

  double get _normalizedYawDeg => ((_yawDeg % 360.0) + 360.0) % 360.0;

  bool get _isBackFacing {
    final a = _normalizedYawDeg;
    return a > 90.0 && a < 270.0;
  }

  bool get _isZoomed => _zoom > 1.06;

  bool get _reduceMotion =>
      TempoAppearanceService.instance.reduceAnimation ||
      MediaQuery.disableAnimationsOf(context);

  Offset _clampPan(Offset pan, double zoom) {
    if (zoom <= 1.001) return Offset.zero;
    final maxDx = (_stageSize.width * (zoom - 1.0) * 0.52).clamp(0.0, 420.0);
    final maxDy = (_stageSize.height * (zoom - 1.0) * 0.54).clamp(0.0, 520.0);
    return Offset(pan.dx.clamp(-maxDx, maxDx), pan.dy.clamp(-maxDy, maxDy));
  }

  Offset _panForFocal(Offset focalNorm, double zoom) {
    final fitH = _stageSize.height;
    final fitW = math.min(_stageSize.width, fitH * _figureAspect);
    final dxFromCenter = (focalNorm.dx - 0.5) * fitW;
    final dyFromCenter = (focalNorm.dy - 0.5) * fitH;
    return _clampPan(
      Offset(-dxFromCenter * zoom, -dyFromCenter * zoom),
      zoom,
    );
  }

  void _animateCameraTo({
    double? targetYawDeg,
    required double targetZoom,
    required Offset targetPan,
    int durationMs = 420,
  }) {
    _inertiaController.stop();
    final clampedZoom = targetZoom.clamp(_minZoom, _maxZoom);
    final clampedPan = _clampPan(targetPan, clampedZoom);

    double resolvedYaw = _yawDeg;
    if (targetYawDeg != null) {
      double delta = (targetYawDeg - _yawDeg) % 360.0;
      if (delta > 180.0) delta -= 360.0;
      if (delta < -180.0) delta += 360.0;
      resolvedYaw = _yawDeg + delta;
    }

    if (_reduceMotion) {
      _cameraController.stop();
      setState(() {
        _yawDeg = resolvedYaw;
        _zoom = clampedZoom;
        _pan = clampedPan;
      });
      return;
    }

    _cameraController.duration = TempoAnimationSpeedService.instance.scale(
      Duration(milliseconds: durationMs),
    );
    final curve = CurvedAnimation(
      parent: _cameraController,
      curve: Curves.easeOutCubic,
    );
    _yawAnim = Tween<double>(begin: _yawDeg, end: resolvedYaw).animate(curve);
    _zoomAnim = Tween<double>(begin: _zoom, end: clampedZoom).animate(curve);
    _panAnim = Tween<Offset>(begin: _pan, end: clampedPan).animate(curve);
    _cameraController.forward(from: 0);
  }

  void _onMuscleButtonTap(MuscleGroup group) {
    HapticFeedback.selectionClick();
    if (_zoomedMuscle == group && _isZoomed) {
      _resetToFullBody();
      return;
    }
    final target = _muscleTargets[group]!;
    final double targetYaw =
        (group == MuscleGroup.shoulders && _isBackFacing) ? 180.0 : target.yawDeg;

    setState(() {
      _selectedGroup = group;
      _zoomedMuscle = group;
    });
    _animateCameraTo(
      targetYawDeg: targetYaw,
      targetZoom: target.zoom,
      targetPan: _panForFocal(target.focalNormalized, target.zoom),
      durationMs: 440,
    );
  }

  void _resetToFullBody() {
    HapticFeedback.selectionClick();
    setState(() => _zoomedMuscle = null);
    _animateCameraTo(
      targetYawDeg: _isBackFacing ? 180.0 : 0.0,
      targetZoom: 1.0,
      targetPan: Offset.zero,
      durationMs: 340,
    );
  }

  void _flipFrontBack() {
    HapticFeedback.selectionClick();
    final targetBack = !_isBackFacing;
    setState(() {
      _zoomedMuscle = null;
      if (targetBack &&
          _muscleTargets[_selectedGroup]?.yawDeg == 0.0 &&
          _selectedGroup != MuscleGroup.shoulders) {
        _selectedGroup = MuscleGroup.back;
      } else if (!targetBack &&
          _muscleTargets[_selectedGroup]?.yawDeg == 180.0) {
        _selectedGroup = MuscleGroup.chest;
      }
    });
    _animateCameraTo(
      targetYawDeg: targetBack ? 180.0 : 0.0,
      targetZoom: 1.0,
      targetPan: Offset.zero,
      durationMs: 420,
    );
  }

  void _handlePointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _cameraController.stop();
      _inertiaController.stop();
      final pts = _pointers.values.toList();
      _pinchStartDistance = (pts[0] - pts[1]).distance;
      _pinchStartZoom = _zoom;
      _pinchLastFocal = (pts[0] + pts[1]) * 0.5;
      _isPinching = true;
    }
  }

  void _handlePointerMove(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2 &&
        _pinchStartDistance != null &&
        _pinchStartDistance! > 8) {
      final pts = _pointers.values.toList();
      final dist = (pts[0] - pts[1]).distance;
      final focal = (pts[0] + pts[1]) * 0.5;
      final nextZoom = (_pinchStartZoom * (dist / _pinchStartDistance!))
          .clamp(_minZoom, _maxZoom);
      final focalDelta =
          _pinchLastFocal != null ? focal - _pinchLastFocal! : Offset.zero;
      _pinchLastFocal = focal;
      setState(() {
        _zoom = nextZoom;
        _pan = _clampPan(_pan + focalDelta, nextZoom);
        if (nextZoom <= 1.06) _zoomedMuscle = null;
      });
    }
  }

  void _handlePointerUpOrCancel(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) {
      _pinchStartDistance = null;
      _pinchLastFocal = null;
      if (_isPinching && _pointers.isEmpty) {
        _isPinching = false;
        if (_zoom < 1.06) {
          _resetToFullBody();
        }
      }
    }
  }

  void _handleHorizontalDragStart(DragStartDetails details) {
    if (_isPinching || _pointers.length >= 2) return;
    _cameraController.stop();
    _inertiaController.stop();
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (_isPinching || _pointers.length >= 2) return;
    final prevBack = _isBackFacing;
    setState(() {
      _yawDeg += details.delta.dx * 0.85;
      _zoomedMuscle = null;
    });
    if (prevBack != _isBackFacing) {
      HapticFeedback.selectionClick();
    }
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (_isPinching || _reduceMotion) return;
    final velocityPx = details.primaryVelocity ?? 0.0;
    final degPerSec = (velocityPx * 0.65).clamp(-540.0, 540.0);
    if (degPerSec.abs() > 28.0) {
      _inertiaController.value = _yawDeg;
      _inertiaController.animateWith(
        FrictionSimulation(0.055, _yawDeg, degPerSec),
      );
    }
  }

  void _handleZoomPanUpdate(DragUpdateDetails details) {
    if (_isPinching || _pointers.length >= 2) return;
    setState(() {
      _pan = _clampPan(_pan + details.delta, _zoom);
    });
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      _resetToFullBody();
    } else {
      _onMuscleButtonTap(_selectedGroup);
    }
  }

  void _handleBodyTap(Offset localPos, Size stageSize) {
    if (_isPinching || stageSize.width <= 0 || stageSize.height <= 0) return;
    final center = Offset(stageSize.width * 0.5, stageSize.height * 0.5);
    final unzoomed = (localPos - center - _pan) / _zoom + center;

    final fitH = stageSize.height;
    final fitW = math.min(stageSize.width, fitH * _figureAspect);
    final left = (stageSize.width - fitW) * 0.5;
    final nx = (unzoomed.dx - left) / fitW;
    final ny = unzoomed.dy / fitH;
    if (nx < 0 || nx > 1 || ny < 0 || ny > 1) return;

    final hit = _hitTestMuscle(nx, ny, isBack: _isBackFacing);
    if (hit != null) {
      _onMuscleButtonTap(hit);
    }
  }

  static MuscleGroup? _hitTestMuscle(
    double nx,
    double ny, {
    required bool isBack,
  }) {
    final dx = (nx - 0.5).abs();
    if (ny < 0.16 || ny > 0.90 || dx > 0.36) return null;

    if (!isBack) {
      if (ny >= 0.21 && ny < 0.305 && dx >= 0.125 && dx <= 0.24) {
        return MuscleGroup.shoulders;
      }
      if (ny >= 0.21 && ny < 0.315 && dx < 0.13) {
        return MuscleGroup.chest;
      }
      if (ny >= 0.295 && ny < 0.39 && dx >= 0.15 && dx <= 0.27) {
        return MuscleGroup.biceps;
      }
      if (ny >= 0.385 && ny < 0.51 && dx >= 0.18 && dx <= 0.34) {
        return MuscleGroup.forearms;
      }
      if (ny >= 0.31 && ny < 0.49 && dx < 0.13) {
        return MuscleGroup.abs;
      }
      if (ny >= 0.495 && ny < 0.695 && dx < 0.18) {
        return MuscleGroup.quads;
      }
      if (ny >= 0.72 && ny <= 0.89 && dx < 0.16) {
        return MuscleGroup.calves;
      }
    } else {
      if (ny >= 0.21 && ny < 0.295 && dx >= 0.125 && dx <= 0.24) {
        return MuscleGroup.shoulders;
      }
      if (ny >= 0.175 && ny < 0.44 && dx < 0.155) {
        return MuscleGroup.back;
      }
      if (ny >= 0.285 && ny < 0.395 && dx >= 0.15 && dx <= 0.27) {
        return MuscleGroup.triceps;
      }
      if (ny >= 0.39 && ny < 0.51 && dx >= 0.18 && dx <= 0.34) {
        return MuscleGroup.forearms;
      }
      if (ny >= 0.44 && ny < 0.555 && dx < 0.155) {
        return MuscleGroup.glutes;
      }
      if (ny >= 0.555 && ny < 0.695 && dx < 0.17) {
        return MuscleGroup.hamstrings;
      }
      if (ny >= 0.715 && ny <= 0.89 && dx < 0.16) {
        return MuscleGroup.calves;
      }
    }
    return null;
  }

  String _formatLastTrained(DateTime? dt) {
    if (dt == null) return 'Ready to train';
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return 'Trained ${diff.inMinutes.clamp(1, 59)}m ago';
    if (diff.inHours < 24) return 'Trained ${diff.inHours}h ago';
    final days = diff.inDays;
    return days == 1 ? 'Trained 1 day ago' : 'Trained $days days ago';
  }

  Color _readyColor(AppColors c) =>
      c.isDark ? const Color(0xFF34C759) : const Color(0xFF1F9D4A);

  Color _recoveringColor(AppColors c) =>
      c.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFC97300);

  Color _fatiguedColor(AppColors c) =>
      c.isDark ? c.accent : const Color(0xFFD94E08);

  Color _statusColor(MuscleRecoveryStatus status, AppColors c) {
    if (status.lastTrainedAt == null || status.recoveryPercent >= 85) {
      return _readyColor(c);
    }
    if (status.recoveryPercent >= 50) {
      return _recoveringColor(c);
    }
    return _fatiguedColor(c);
  }

  _MuscleOverlayStyle? _overlayStyleFor(
    MuscleGroup group,
    MuscleGroup selected,
    AppColors c,
  ) {
    final status = widget.report.statusOf(group);
    final isSelected = group == selected;

    if (status.lastTrainedAt != null && status.recoveryPercent < 50) {
      return _MuscleOverlayStyle(
        color: _fatiguedColor(c),
        opacity: isSelected ? 0.95 : 0.76,
      );
    }
    if (status.lastTrainedAt != null && status.recoveryPercent < 85) {
      return _MuscleOverlayStyle(
        color: _recoveringColor(c),
        opacity: isSelected ? 0.90 : 0.68,
      );
    }
    if (isSelected) {
      return _MuscleOverlayStyle(
        color: _readyColor(c),
        opacity: c.isDark ? 0.82 : 0.72,
      );
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final selectedStatus = widget.report.statusOf(_selectedGroup);
    final selectedAccent = _statusColor(selectedStatus, c);
    final readiness = widget.report.overallReadinessPercent;
    final readinessColor = readiness >= 85
        ? _readyColor(c)
        : (readiness >= 55 ? _recoveringColor(c) : _fatiguedColor(c));

    int readyCount = 0;
    int recoveringCount = 0;
    int fatiguedCount = 0;
    for (final m in _allMuscleButtons) {
      final st = widget.report.statusOf(m);
      if (st.lastTrainedAt == null || st.recoveryPercent >= 85) {
        readyCount++;
      } else if (st.recoveryPercent >= 50) {
        recoveringCount++;
      } else {
        fatiguedCount++;
      }
    }

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Title + readiness pill + circular Flip/Reset action
          Row(
            children: [
              Expanded(
                child: Text(
                  'Muscle Recovery',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: readinessColor.withValues(alpha: c.isDark ? 0.16 : 0.11),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$readiness% Ready',
                  style: TextStyle(
                    color: readinessColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.1,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              GestureDetector(
                key: const ValueKey('anatomy_flip_or_reset_btn'),
                behavior: HitTestBehavior.opaque,
                onTap: _isZoomed ? _resetToFullBody : _flipFrontBack,
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: c.searchBg,
                    border: Border.all(color: c.cardBorder, width: 0.7),
                  ),
                  child: Icon(
                    _isZoomed
                        ? CupertinoIcons.arrow_counterclockwise
                        : CupertinoIcons.arrow_2_circlepath,
                    size: 16,
                    color: c.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),

          // Readiness distribution micro-bar (Ready / Recovering / Fatigued)
          _ReadinessDistributionBar(
            readyCount: readyCount,
            recoveringCount: recoveringCount,
            fatiguedCount: fatiguedCount,
            readyColor: _readyColor(c),
            recoveringColor: _recoveringColor(c),
            fatiguedColor: _fatiguedColor(c),
          ),
          const SizedBox(height: 12),

          // Interactive Nano Banana 3D Turntable Stage (borderless studio card)
          ClipRRect(
            borderRadius: BorderRadius.circular(20),
            child: Container(
              key: const ValueKey('interactive_3d_anatomy_stage'),
              height: 332,
              width: double.infinity,
              decoration: BoxDecoration(
                gradient: RadialGradient(
                  center: const Alignment(0, -0.06),
                  radius: 0.85,
                  colors: c.isDark
                      ? [
                          const Color(0xFF1E222B),
                          const Color(0xFF121419),
                        ]
                      : [
                          const Color(0xFFFDFDFE),
                          const Color(0xFFF1F2F6),
                        ],
                ),
                borderRadius: BorderRadius.circular(20),
              ),
              child: LayoutBuilder(
                builder: (ctx, box) {
                  _stageSize = box.biggest;
                  return Listener(
                    behavior: HitTestBehavior.opaque,
                    onPointerDown: _handlePointerDown,
                    onPointerMove: _handlePointerMove,
                    onPointerUp: _handlePointerUpOrCancel,
                    onPointerCancel: _handlePointerUpOrCancel,
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTapUp: (d) =>
                          _handleBodyTap(d.localPosition, box.biggest),
                      onDoubleTap: _handleDoubleTap,
                      onHorizontalDragStart:
                          _isZoomed ? null : _handleHorizontalDragStart,
                      onHorizontalDragUpdate:
                          _isZoomed ? null : _handleHorizontalDragUpdate,
                      onHorizontalDragEnd:
                          _isZoomed ? null : _handleHorizontalDragEnd,
                      onPanUpdate: _isZoomed ? _handleZoomPanUpdate : null,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          // Subtle grounding contact shadow under feet
                          Positioned(
                            bottom: 18,
                            left: 0,
                            right: 0,
                            child: IgnorePointer(
                              child: Center(
                                child: Container(
                                  width: 112,
                                  height: 16,
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(999),
                                    gradient: RadialGradient(
                                      colors: [
                                        Colors.black.withValues(
                                          alpha: c.isDark ? 0.42 : 0.14,
                                        ),
                                        Colors.transparent,
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Zoomable + Pannable Nano Banana 3D Figure
                          Center(
                            child: Transform.translate(
                              offset: _pan,
                              child: Transform.scale(
                                scale: _zoom,
                                child: AspectRatio(
                                  aspectRatio: _figureAspect,
                                  child: _NanoBananaTurntable(
                                    yawDeg: _normalizedYawDeg,
                                    isDark: c.isDark,
                                    overlayResolver: (m) => _overlayStyleFor(
                                      m,
                                      _selectedGroup,
                                      c,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          // Top-right zoom reset pill when zoomed in
                          if (_isZoomed)
                            Positioned(
                              top: 10,
                              right: 10,
                              child: GestureDetector(
                                onTap: _resetToFullBody,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 4.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.card.withValues(
                                      alpha: c.isDark ? 0.88 : 0.94,
                                    ),
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: c.cardBorder,
                                      width: 0.7,
                                    ),
                                  ),
                                  child: Text(
                                    '${_zoom.toStringAsFixed(1)}×',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ),
          const SizedBox(height: 14),

          // Editorial Selected Muscle Telemetry Readout
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _selectedGroup.label,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${selectedStatus.statusLabel} — ${_formatLastTrained(selectedStatus.lastTrainedAt)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${selectedStatus.recoveryPercent}%',
                    style: TextStyle(
                      color: selectedAccent,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.5,
                      height: 1.0,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    '${selectedStatus.setsLast7Days} ${selectedStatus.setsLast7Days == 1 ? 'set' : 'sets'} this week',
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: (selectedStatus.recoveryPercent / 100.0).clamp(0.0, 1.0),
              minHeight: 3.5,
              backgroundColor: c.divider,
              valueColor: AlwaysStoppedAnimation<Color>(selectedAccent),
            ),
          ),

          const SizedBox(height: 14),

          // 2-Column Tempo Capsule Pill Grid (11 muscles + Full Body)
          GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              mainAxisExtent: 40,
            ),
            itemCount: _allMuscleButtons.length + 1,
            itemBuilder: (_, idx) {
              if (idx == _allMuscleButtons.length) {
                return _FullBodyResetPill(
                  active: !_isZoomed,
                  onTap: _resetToFullBody,
                );
              }
              final m = _allMuscleButtons[idx];
              final st = widget.report.statusOf(m);
              final isZoomedHere = _zoomedMuscle == m && _isZoomed;
              final isSel = m == _selectedGroup;
              final accent = _statusColor(st, c);
              return _MuscleFocusPill(
                key: ValueKey('muscle_btn_${m.name}'),
                label: m == MuscleGroup.abs ? 'Abs' : m.label,
                recoveryPercent: st.recoveryPercent,
                accentColor: accent,
                isFocused: isZoomedHere,
                isSelected: isSel,
                onTap: () => _onMuscleButtonTap(m),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _MuscleOverlayStyle {
  final Color color;
  final double opacity;

  const _MuscleOverlayStyle({
    required this.color,
    required this.opacity,
  });
}

class _TurntableStop {
  final String asset;
  final bool flipX;

  const _TurntableStop(this.asset, this.flipX);
}

/// 8-stop 360° Nano Banana 3D turntable renderer with smoothstep cross-angle
/// blending and modulated per-muscle front/back overlays.
class _NanoBananaTurntable extends StatelessWidget {
  final double yawDeg;
  final bool isDark;
  final _MuscleOverlayStyle? Function(MuscleGroup group) overlayResolver;

  const _NanoBananaTurntable({
    required this.yawDeg,
    required this.isDark,
    required this.overlayResolver,
  });

  static const List<_TurntableStop> _stops = [
    _TurntableStop('assets/anatomy/angle_000.png', false), // 0°
    _TurntableStop('assets/anatomy/angle_045.png', false), // 45°
    _TurntableStop('assets/anatomy/angle_090.png', false), // 90°
    _TurntableStop('assets/anatomy/angle_135.png', false), // 135°
    _TurntableStop('assets/anatomy/angle_180.png', false), // 180°
    _TurntableStop('assets/anatomy/angle_135.png', true), // 225°
    _TurntableStop('assets/anatomy/angle_090.png', true), // 270°
    _TurntableStop('assets/anatomy/angle_045.png', true), // 315°
  ];

  static const Map<MuscleGroup, String> _frontOverlays = {
    MuscleGroup.shoulders: 'assets/anatomy/front_shoulders.png',
    MuscleGroup.chest: 'assets/anatomy/front_chest.png',
    MuscleGroup.biceps: 'assets/anatomy/front_biceps.png',
    MuscleGroup.forearms: 'assets/anatomy/front_forearms.png',
    MuscleGroup.abs: 'assets/anatomy/front_abs.png',
    MuscleGroup.quads: 'assets/anatomy/front_quads.png',
    MuscleGroup.calves: 'assets/anatomy/front_calves.png',
  };

  static const Map<MuscleGroup, String> _backOverlays = {
    MuscleGroup.shoulders: 'assets/anatomy/back_shoulders.png',
    MuscleGroup.back: 'assets/anatomy/back_back.png',
    MuscleGroup.triceps: 'assets/anatomy/back_triceps.png',
    MuscleGroup.forearms: 'assets/anatomy/back_forearms.png',
    MuscleGroup.glutes: 'assets/anatomy/back_glutes.png',
    MuscleGroup.hamstrings: 'assets/anatomy/back_hamstrings.png',
    MuscleGroup.calves: 'assets/anatomy/back_calves.png',
  };

  static const List<String> allAssets = [
    'assets/anatomy/angle_000.png',
    'assets/anatomy/angle_045.png',
    'assets/anatomy/angle_090.png',
    'assets/anatomy/angle_135.png',
    'assets/anatomy/angle_180.png',
    'assets/anatomy/front_shoulders.png',
    'assets/anatomy/front_chest.png',
    'assets/anatomy/front_biceps.png',
    'assets/anatomy/front_forearms.png',
    'assets/anatomy/front_abs.png',
    'assets/anatomy/front_quads.png',
    'assets/anatomy/front_calves.png',
    'assets/anatomy/back_shoulders.png',
    'assets/anatomy/back_back.png',
    'assets/anatomy/back_triceps.png',
    'assets/anatomy/back_forearms.png',
    'assets/anatomy/back_glutes.png',
    'assets/anatomy/back_hamstrings.png',
    'assets/anatomy/back_calves.png',
  ];

  Widget _buildBaseImage(_TurntableStop stop, double opacity, Color? clayTint) {
    Widget img = Image.asset(
      stop.asset,
      fit: BoxFit.contain,
      gaplessPlayback: true,
      filterQuality: FilterQuality.medium,
      color: clayTint,
      colorBlendMode: clayTint != null ? BlendMode.modulate : null,
    );
    if (stop.flipX) {
      img = Transform.flip(flipX: true, child: img);
    }
    if (opacity < 0.999) {
      img = Opacity(opacity: opacity.clamp(0.0, 1.0), child: img);
    }
    return img;
  }

  @override
  Widget build(BuildContext context) {
    final norm = ((yawDeg % 360.0) + 360.0) % 360.0;
    final exactIdx = norm / 45.0;
    final i0 = exactIdx.floor() % _stops.length;
    final i1 = (i0 + 1) % _stops.length;
    final rawT = exactIdx - exactIdx.floor();
    final blend = rawT * rawT * (3.0 - 2.0 * rawT);

    // Subtle micro-perspective tilt between adjacent 45° stops
    final nearestDeg = (norm / 45.0).round() * 45.0;
    final deltaDeg = (norm - nearestDeg).clamp(-22.5, 22.5);
    final tiltRad = (deltaDeg / 22.5) * 0.095;
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.0011)
      ..rotateY(tiltRad);

    final clayTint = isDark ? const Color(0xFFA6ACBA) : null;

    // Front & back modulated muscle overlay strength near 0° / 180°
    final frontDist = math.min(norm, 360.0 - norm);
    final frontFactor = (1.0 - frontDist / 28.0).clamp(0.0, 1.0);
    final backDist = (norm - 180.0).abs();
    final backFactor = (1.0 - backDist / 28.0).clamp(0.0, 1.0);

    return Transform(
      alignment: Alignment.center,
      transform: matrix,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _buildBaseImage(_stops[i0], 1.0, clayTint),
          if (blend > 0.01) _buildBaseImage(_stops[i1], blend, clayTint),
          if (frontFactor > 0.01)
            for (final entry in _frontOverlays.entries)
              Builder(
                builder: (_) {
                  final style = overlayResolver(entry.key);
                  if (style == null) return const SizedBox.shrink();
                  final op = (style.opacity * frontFactor).clamp(0.0, 1.0);
                  if (op <= 0.01) return const SizedBox.shrink();
                  return Opacity(
                    opacity: op,
                    child: Image.asset(
                      entry.value,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      color: style.color,
                      colorBlendMode: BlendMode.modulate,
                    ),
                  );
                },
              ),
          if (backFactor > 0.01)
            for (final entry in _backOverlays.entries)
              Builder(
                builder: (_) {
                  final style = overlayResolver(entry.key);
                  if (style == null) return const SizedBox.shrink();
                  final op = (style.opacity * backFactor).clamp(0.0, 1.0);
                  if (op <= 0.01) return const SizedBox.shrink();
                  return Opacity(
                    opacity: op,
                    child: Image.asset(
                      entry.value,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      color: style.color,
                      colorBlendMode: BlendMode.modulate,
                    ),
                  );
                },
              ),
        ],
      ),
    );
  }
}

class _ReadinessDistributionBar extends StatelessWidget {
  final int readyCount;
  final int recoveringCount;
  final int fatiguedCount;
  final Color readyColor;
  final Color recoveringColor;
  final Color fatiguedColor;

  const _ReadinessDistributionBar({
    required this.readyCount,
    required this.recoveringCount,
    required this.fatiguedCount,
    required this.readyColor,
    required this.recoveringColor,
    required this.fatiguedColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: SizedBox(
            height: 5,
            child: Row(
              children: [
                if (readyCount > 0)
                  Expanded(
                    flex: readyCount,
                    child: Container(color: readyColor),
                  ),
                if (readyCount > 0 && (recoveringCount > 0 || fatiguedCount > 0))
                  const SizedBox(width: 2),
                if (recoveringCount > 0)
                  Expanded(
                    flex: recoveringCount,
                    child: Container(color: recoveringColor),
                  ),
                if (recoveringCount > 0 && fatiguedCount > 0)
                  const SizedBox(width: 2),
                if (fatiguedCount > 0)
                  Expanded(
                    flex: fatiguedCount,
                    child: Container(color: fatiguedColor),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(
          '$readyCount Ready  ·  $recoveringCount Recovering  ·  $fatiguedCount Fatigued',
          style: TextStyle(
            color: c.textTertiary,
            fontSize: 11.5,
            fontWeight: FontWeight.w600,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

/// Tempo capsule pill button for each muscle group (`Label` left, `%` right, zero dots).
class _MuscleFocusPill extends StatefulWidget {
  final String label;
  final int recoveryPercent;
  final Color accentColor;
  final bool isFocused;
  final bool isSelected;
  final VoidCallback onTap;

  const _MuscleFocusPill({
    super.key,
    required this.label,
    required this.recoveryPercent,
    required this.accentColor,
    required this.isFocused,
    required this.isSelected,
    required this.onTap,
  });

  @override
  State<_MuscleFocusPill> createState() => _MuscleFocusPillState();
}

class _MuscleFocusPillState extends State<_MuscleFocusPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isFocused = widget.isFocused;
    final isSelected = widget.isSelected;

    final Color fillColor = isFocused
        ? widget.accentColor
        : (isSelected
            ? widget.accentColor.withValues(alpha: c.isDark ? 0.18 : 0.12)
            : c.searchBg);
    final Color labelColor = isFocused
        ? Colors.white
        : (isSelected ? c.textPrimary : c.textSecondary);
    final Color pctColor = isFocused
        ? Colors.white.withValues(alpha: 0.92)
        : (isSelected ? widget.accentColor : c.textTertiary);

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: fillColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: labelColor,
                    fontSize: 13,
                    fontWeight: isFocused || isSelected
                        ? FontWeight.w700
                        : FontWeight.w600,
                    letterSpacing: -0.15,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${widget.recoveryPercent}%',
                style: TextStyle(
                  color: pctColor,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tempo monochrome inverted capsule pill to reset zoom back to Full Body (`1.0×`).
class _FullBodyResetPill extends StatefulWidget {
  final bool active;
  final VoidCallback onTap;

  const _FullBodyResetPill({
    required this.active,
    required this.onTap,
  });

  @override
  State<_FullBodyResetPill> createState() => _FullBodyResetPillState();
}

class _FullBodyResetPillState extends State<_FullBodyResetPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final active = widget.active;
    return GestureDetector(
      key: const ValueKey('muscle_btn_full_body'),
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active ? c.textPrimary : c.searchBg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Full Body',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? c.card : c.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.15,
                ),
              ),
              Text(
                '1.0×',
                style: TextStyle(
                  color: active
                      ? c.card.withValues(alpha: 0.78)
                      : c.textTertiary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Compact Primary & Secondary Nano Banana 3D anatomy strip for Exercise Form Previews.
class ExerciseMuscleFocusStrip extends StatelessWidget {
  final ExerciseMuscleProfile profile;

  const ExerciseMuscleFocusStrip({
    super.key,
    required this.profile,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isBackDominant = profile.primary.any(
      (m) =>
          m == MuscleGroup.back ||
          m == MuscleGroup.hamstrings ||
          m == MuscleGroup.glutes ||
          m == MuscleGroup.triceps,
    );

    final primaryColor = c.isDark ? c.accent : const Color(0xFFD94E08);
    final secondaryColor =
        c.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFC97300);

    _MuscleOverlayStyle? styleFor(MuscleGroup m) {
      if (profile.primary.contains(m)) {
        return _MuscleOverlayStyle(color: primaryColor, opacity: 0.94);
      }
      if (profile.secondary.contains(m)) {
        return _MuscleOverlayStyle(color: secondaryColor, opacity: 0.74);
      }
      return null;
    }

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: c.searchBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: c.divider.withValues(alpha: 0.7), width: 0.7),
      ),
      child: Row(
        children: [
          Container(
            width: 84,
            height: 128,
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              gradient: RadialGradient(
                colors: c.isDark
                    ? [const Color(0xFF1F232C), const Color(0xFF13151B)]
                    : [const Color(0xFFFDFDFE), const Color(0xFFEEEFF3)],
              ),
              borderRadius: BorderRadius.circular(14),
            ),
            child: _NanoBananaTurntable(
              yawDeg: isBackDominant ? 180.0 : 0.0,
              isDark: c.isDark,
              overlayResolver: styleFor,
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TARGET MUSCLES',
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.65,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    ...profile.primary.map(
                      (m) => _MuscleTag(
                        label: m.label,
                        color: primaryColor,
                        isDark: c.isDark,
                      ),
                    ),
                    ...profile.secondary.map(
                      (m) => _MuscleTag(
                        label: m.label,
                        color: secondaryColor,
                        isDark: c.isDark,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _MuscleTag extends StatelessWidget {
  final String label;
  final Color color;
  final bool isDark;

  const _MuscleTag({
    required this.label,
    required this.color,
    required this.isDark,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: isDark ? 0.22 : 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
