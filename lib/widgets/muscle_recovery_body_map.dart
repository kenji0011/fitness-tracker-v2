import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/muscle_recovery_service.dart';
import '../theme/app_colors.dart';
import 'anatomy_3d_viewer.dart';
import 'liquid_glass_surface.dart';

/// Calibrated 3D camera orbit target for inspecting a specific muscle group
/// on Tempo's real-time sculpted 3D anatomy model.
class _MuscleCameraTarget {
  final double yawDeg;
  final double pitchDeg;
  final double zoom;

  /// Normalized vertical focus center (`+1.0` = head, `-1.0` = feet).
  final double focusY;

  const _MuscleCameraTarget({
    required this.yawDeg,
    required this.pitchDeg,
    required this.zoom,
    required this.focusY,
  });
}

/// Minimal, borderless 3D Muscle Recovery section for Tempo's Progress → Recovery tab.
///
/// Design discipline:
/// - **Zero boilerplate & zero duplication**: no redundant section header,
///   no duplicate pill rail, no summary stat box repeating the list below,
///   and no decorative progress bars or glow/halftone backdrops.
/// - **Sculptural 3D hero**: the 120Hz Impeller 3D human anatomy figure floats
///   directly on the page canvas with 360° yaw + pitch orbit drag, inertia,
///   pinch-to-zoom, and exact 3D muscle tap hit-testing.
/// - **Earned color**: pure studio clay when fresh; semantic color appears only
///   for muscles that are recovering/fatigued or actively focused by the user.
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
  static const double _maxZoom = 2.4;
  static const double _minPitchDeg = -20.0;
  static const double _maxPitchDeg = 24.0;
  static const double _defaultYawDeg = 14.0;
  static const double _defaultBackYawDeg = 166.0;
  static const double _defaultPitchDeg = 6.0;

  static const List<MuscleGroup> _canonicalMuscles = [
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

  /// Subtle 3/4 angles reveal 3D anatomical contour depth on focus.
  static const Map<MuscleGroup, _MuscleCameraTarget> _muscleTargets = {
    MuscleGroup.chest: _MuscleCameraTarget(
      yawDeg: 10.0,
      pitchDeg: 8.0,
      zoom: 2.10,
      focusY: 0.49,
    ),
    MuscleGroup.shoulders: _MuscleCameraTarget(
      yawDeg: 34.0,
      pitchDeg: 10.0,
      zoom: 2.05,
      focusY: 0.54,
    ),
    MuscleGroup.biceps: _MuscleCameraTarget(
      yawDeg: 24.0,
      pitchDeg: 6.0,
      zoom: 2.05,
      focusY: 0.36,
    ),
    MuscleGroup.abs: _MuscleCameraTarget(
      yawDeg: -8.0,
      pitchDeg: 6.0,
      zoom: 2.10,
      focusY: 0.25,
    ),
    MuscleGroup.forearms: _MuscleCameraTarget(
      yawDeg: 28.0,
      pitchDeg: 4.0,
      zoom: 1.95,
      focusY: 0.18,
    ),
    MuscleGroup.quads: _MuscleCameraTarget(
      yawDeg: 14.0,
      pitchDeg: 4.0,
      zoom: 2.00,
      focusY: -0.26,
    ),
    MuscleGroup.back: _MuscleCameraTarget(
      yawDeg: 172.0,
      pitchDeg: 8.0,
      zoom: 2.00,
      focusY: 0.42,
    ),
    MuscleGroup.triceps: _MuscleCameraTarget(
      yawDeg: 152.0,
      pitchDeg: 6.0,
      zoom: 2.05,
      focusY: 0.36,
    ),
    MuscleGroup.glutes: _MuscleCameraTarget(
      yawDeg: 158.0,
      pitchDeg: 4.0,
      zoom: 2.10,
      focusY: -0.02,
    ),
    MuscleGroup.hamstrings: _MuscleCameraTarget(
      yawDeg: 162.0,
      pitchDeg: 2.0,
      zoom: 2.00,
      focusY: -0.30,
    ),
    MuscleGroup.calves: _MuscleCameraTarget(
      yawDeg: 156.0,
      pitchDeg: -4.0,
      zoom: 2.10,
      focusY: -0.64,
    ),
  };

  late final AnatomyCameraController _camera;
  TempoAnatomy3DEngine? _engine;

  /// Null when viewing the full body at rest; non-null when the user explicitly
  /// selects or taps a muscle to inspect it in 3D.
  MuscleGroup? _focusedMuscle;
  Size _stageSize = const Size(340, 396);

  late final AnimationController _cameraAnimController;
  late final AnimationController _inertiaController;
  Animation<double>? _yawAnim;
  Animation<double>? _pitchAnim;
  Animation<double>? _zoomAnim;
  Animation<Offset>? _panAnim;

  // Raw multi-touch pinch tracking (isolated from single-finger 3D orbit)
  final Map<int, Offset> _pointers = <int, Offset>{};
  double? _pinchStartDistance;
  double _pinchStartZoom = 1.0;
  Offset? _pinchLastFocal;
  bool _isPinching = false;

  @override
  void initState() {
    super.initState();
    final firstFatigued = widget.report.fatiguedGroups.isNotEmpty
        ? widget.report.fatiguedGroups.first
        : null;
    final startTarget =
        firstFatigued != null ? _muscleTargets[firstFatigued] : null;
    final startBack = startTarget != null &&
        startTarget.yawDeg > 90.0 &&
        startTarget.yawDeg < 270.0;

    _camera = AnatomyCameraController(
      yawDeg: startBack ? _defaultBackYawDeg : _defaultYawDeg,
      pitchDeg: _defaultPitchDeg,
    );

    _cameraAnimController = AnimationController(
      vsync: this,
      duration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 420),
      ),
    )..addListener(() {
        _camera.setPose(
          yawDeg: _yawAnim?.value,
          pitchDeg: _pitchAnim?.value,
          zoom: _zoomAnim?.value,
          pan: _panAnim?.value,
        );
      });

    _inertiaController = AnimationController.unbounded(vsync: this)
      ..addListener(() {
        _camera.setPose(yawDeg: _inertiaController.value);
      });
  }

  @override
  void dispose() {
    _cameraAnimController.dispose();
    _inertiaController.dispose();
    _camera.dispose();
    super.dispose();
  }

  bool get _isZoomed => _camera.zoom > 1.06;

  bool get _reduceMotion =>
      TempoAppearanceService.instance.reduceAnimation ||
      MediaQuery.disableAnimationsOf(context);

  Offset _clampPan(Offset pan, double zoom) {
    if (zoom <= 1.001) return Offset.zero;
    final maxDx = (_stageSize.width * (zoom - 1.0) * 0.42).clamp(0.0, 280.0);
    final maxDy = (_stageSize.height * (zoom - 1.0) * 0.56).clamp(0.0, 460.0);
    return Offset(pan.dx.clamp(-maxDx, maxDx), pan.dy.clamp(-maxDy, maxDy));
  }

  Offset _panForFocusY(double focusY, double zoom) {
    final baseScale =
        math.min(_stageSize.height * 1.38, _stageSize.width * 2.15);
    final dy = focusY * (baseScale * zoom / 3.25);
    return _clampPan(Offset(0.0, dy), zoom);
  }

  void _scrollToStageIfNeeded() {
    final scrollable = Scrollable.maybeOf(context);
    if (scrollable == null) return;
    final pos = scrollable.position;
    if (pos.pixels <= 16.0) return;
    if (_reduceMotion) {
      pos.jumpTo(0.0);
    } else {
      pos.animateTo(
        0.0,
        duration: TempoAnimationSpeedService.instance.scale(
          const Duration(milliseconds: 340),
        ),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _animateCameraTo({
    double? targetYawDeg,
    double? targetPitchDeg,
    required double targetZoom,
    required Offset targetPan,
    int durationMs = 420,
  }) {
    _inertiaController.stop();
    final clampedZoom = targetZoom.clamp(_minZoom, _maxZoom);
    final clampedPan = _clampPan(targetPan, clampedZoom);
    final clampedPitch =
        (targetPitchDeg ?? _camera.pitchDeg).clamp(_minPitchDeg, _maxPitchDeg);

    double resolvedYaw = _camera.yawDeg;
    if (targetYawDeg != null) {
      double delta = (targetYawDeg - _camera.yawDeg) % 360.0;
      if (delta > 180.0) delta -= 360.0;
      if (delta < -180.0) delta += 360.0;
      resolvedYaw = _camera.yawDeg + delta;
    }

    if (_reduceMotion) {
      _cameraAnimController.stop();
      _camera.setPose(
        yawDeg: resolvedYaw,
        pitchDeg: clampedPitch,
        zoom: clampedZoom,
        pan: clampedPan,
      );
      setState(() {});
      return;
    }

    _cameraAnimController.duration = TempoAnimationSpeedService.instance.scale(
      Duration(milliseconds: durationMs),
    );
    final curve = CurvedAnimation(
      parent: _cameraAnimController,
      curve: Curves.easeOutCubic,
    );
    _yawAnim = Tween<double>(begin: _camera.yawDeg, end: resolvedYaw)
        .animate(curve);
    _pitchAnim = Tween<double>(begin: _camera.pitchDeg, end: clampedPitch)
        .animate(curve);
    _zoomAnim =
        Tween<double>(begin: _camera.zoom, end: clampedZoom).animate(curve);
    _panAnim =
        Tween<Offset>(begin: _camera.pan, end: clampedPan).animate(curve);
    _cameraAnimController.forward(from: 0);
  }

  void _focusMuscle(
    MuscleGroup group, {
    bool toggleIfFocused = true,
    bool scrollToTop = false,
  }) {
    HapticFeedback.selectionClick();
    if (toggleIfFocused && _focusedMuscle == group && _isZoomed) {
      _resetToFullBody();
      return;
    }
    final target = _muscleTargets[group]!;
    final double targetYaw =
        (group == MuscleGroup.shoulders && _camera.isBackFacing)
            ? 146.0
            : target.yawDeg;

    setState(() => _focusedMuscle = group);
    if (scrollToTop) _scrollToStageIfNeeded();
    _animateCameraTo(
      targetYawDeg: targetYaw,
      targetPitchDeg: target.pitchDeg,
      targetZoom: target.zoom,
      targetPan: _panForFocusY(target.focusY, target.zoom),
      durationMs: 440,
    );
  }

  void _resetToFullBody() {
    HapticFeedback.selectionClick();
    setState(() => _focusedMuscle = null);
    _animateCameraTo(
      targetYawDeg:
          _camera.isBackFacing ? _defaultBackYawDeg : _defaultYawDeg,
      targetPitchDeg: _defaultPitchDeg,
      targetZoom: 1.0,
      targetPan: Offset.zero,
      durationMs: 360,
    );
  }

  void _flipFrontBack() {
    HapticFeedback.selectionClick();
    final targetBack = !_camera.isBackFacing;
    setState(() => _focusedMuscle = null);
    _animateCameraTo(
      targetYawDeg: targetBack ? _defaultBackYawDeg : _defaultYawDeg,
      targetPitchDeg: _defaultPitchDeg,
      targetZoom: 1.0,
      targetPan: Offset.zero,
      durationMs: 440,
    );
  }

  void _handlePointerDown(PointerDownEvent e) {
    _pointers[e.pointer] = e.localPosition;
    if (_pointers.length == 2) {
      _cameraAnimController.stop();
      _inertiaController.stop();
      final pts = _pointers.values.toList();
      _pinchStartDistance = (pts[0] - pts[1]).distance;
      _pinchStartZoom = _camera.zoom;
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
      final wasZoomed = _isZoomed;
      _camera.setPose(
        zoom: nextZoom,
        pan: _clampPan(_camera.pan + focalDelta, nextZoom),
      );
      if (nextZoom <= 1.06 && _focusedMuscle != null) {
        setState(() => _focusedMuscle = null);
      } else if (wasZoomed != _isZoomed) {
        setState(() {});
      }
    }
  }

  void _handlePointerUpOrCancel(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_pointers.length < 2) {
      _pinchStartDistance = null;
      _pinchLastFocal = null;
      if (_isPinching && _pointers.isEmpty) {
        _isPinching = false;
        if (_camera.zoom < 1.06) {
          _resetToFullBody();
        }
      }
    }
  }

  void _handleOrbitStart() {
    if (_isPinching || _pointers.length >= 2) return;
    _cameraAnimController.stop();
    _inertiaController.stop();
  }

  void _handleOrbitUpdate(Offset delta) {
    if (_isPinching || _pointers.length >= 2) return;
    final prevBack = _camera.isBackFacing;
    final sensitivity = 1.0 / math.sqrt(_camera.zoom);
    final nextYaw = _camera.yawDeg + delta.dx * 0.82 * sensitivity;
    final nextPitch = (_camera.pitchDeg + delta.dy * 0.34 * sensitivity)
        .clamp(_minPitchDeg, _maxPitchDeg);
    _camera.setPose(yawDeg: nextYaw, pitchDeg: nextPitch);
    if (prevBack != _camera.isBackFacing) {
      HapticFeedback.selectionClick();
    }
  }

  void _handleOrbitEnd(Velocity velocity) {
    if (_isPinching || _reduceMotion) return;
    final vx = velocity.pixelsPerSecond.dx;
    final degPerSec = (vx * 0.52 / math.sqrt(_camera.zoom)).clamp(-540.0, 540.0);
    if (degPerSec.abs() > 26.0) {
      _inertiaController.value = _camera.yawDeg;
      _inertiaController.animateWith(
        FrictionSimulation(0.055, _camera.yawDeg, degPerSec),
      );
    }
  }

  void _handleDoubleTap() {
    if (_isZoomed) {
      _resetToFullBody();
    } else {
      final target = _focusedMuscle ??
          (widget.report.fatiguedGroups.isNotEmpty
              ? widget.report.fatiguedGroups.first
              : MuscleGroup.chest);
      _focusMuscle(target, toggleIfFocused: false);
    }
  }

  void _handleBodyTap(Offset localPos) {
    if (_isPinching) return;
    final hit = _engine?.hitTestMuscle(localPos);
    if (hit != null) {
      _focusMuscle(hit);
    } else if (_isZoomed) {
      _resetToFullBody();
    }
  }

  String? _shortAgo(DateTime? dt) {
    if (dt == null) return null;
    final diff = DateTime.now().difference(dt);
    if (diff.inMinutes < 60) return '${diff.inMinutes.clamp(1, 59)}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    return '${diff.inDays}d ago';
  }

  Color _readyInk(AppColors c) =>
      c.isDark ? const Color(0xFF30D158) : const Color(0xFF17803D);

  Color _recoveringInk(AppColors c) =>
      c.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFA85D00);

  Color _fatiguedInk(AppColors c) =>
      c.isDark ? c.accent : const Color(0xFFC44200);

  Color _readySurface(AppColors c) =>
      c.isDark ? const Color(0xFF34C759) : const Color(0xFF22A851);

  Color _recoveringSurface(AppColors c) =>
      c.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFEB8A00);

  Color _fatiguedSurface(AppColors c) =>
      c.isDark ? const Color(0xFFFF6E2B) : const Color(0xFFFF6420);

  /// Earned semantic ink: calm secondary text when fully ready; warm amber or
  /// Tempo orange only when a muscle is recovering or fatigued.
  Color _rowPercentInk(MuscleRecoveryStatus status, AppColors c, bool focused) {
    if (status.lastTrainedAt != null && status.recoveryPercent < 50) {
      return _fatiguedInk(c);
    }
    if (status.lastTrainedAt != null && status.recoveryPercent < 85) {
      return _recoveringInk(c);
    }
    if (focused) return _readyInk(c);
    return c.textSecondary;
  }

  /// Pure studio clay when fresh; lights up fatigued/recovering muscles
  /// automatically, and highlights a fresh muscle only while explicitly focused.
  Map<MuscleGroup, AnatomyMusclePaint> _buildMuscleStyles(AppColors c) {
    final map = <MuscleGroup, AnatomyMusclePaint>{};
    for (final m in _canonicalMuscles) {
      final st = widget.report.statusOf(m);
      final isFocused = m == _focusedMuscle;
      if (st.lastTrainedAt != null && st.recoveryPercent < 50) {
        map[m] = AnatomyMusclePaint(
          color: _fatiguedSurface(c),
          strength: isFocused ? 0.92 : 0.78,
          focused: isFocused,
        );
      } else if (st.lastTrainedAt != null && st.recoveryPercent < 85) {
        map[m] = AnatomyMusclePaint(
          color: _recoveringSurface(c),
          strength: isFocused ? 0.88 : 0.72,
          focused: isFocused,
        );
      } else if (isFocused) {
        map[m] = AnatomyMusclePaint(
          color: _readySurface(c),
          strength: c.isDark ? 0.72 : 0.66,
          focused: true,
        );
      }
    }
    return map;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final readiness = widget.report.overallReadinessPercent;
    final muscleStyles = _buildMuscleStyles(c);

    int recoveringCount = 0;
    int fatiguedCount = 0;
    for (final m in _canonicalMuscles) {
      final st = widget.report.statusOf(m);
      if (st.lastTrainedAt != null && st.recoveryPercent < 50) {
        fatiguedCount++;
      } else if (st.lastTrainedAt != null && st.recoveryPercent < 85) {
        recoveringCount++;
      }
    }

    final statusNote = <String>[
      if (fatiguedCount > 0) '$fatiguedCount fatigued',
      if (recoveringCount > 0) '$recoveringCount recovering',
    ].join(' · ');

    // Single canonical list sorted by lowest recovery first
    final orderedMuscles = List<MuscleGroup>.from(_canonicalMuscles)
      ..sort((a, b) {
        final cmp = widget.report
            .statusOf(a)
            .recoveryPercent
            .compareTo(widget.report.statusOf(b).recoveryPercent);
        if (cmp != 0) return cmp;
        return _canonicalMuscles
            .indexOf(a)
            .compareTo(_canonicalMuscles.indexOf(b));
      });

    final focused = _focusedMuscle;
    final focusedStatus =
        focused != null ? widget.report.statusOf(focused) : null;
    final heroPercent = focusedStatus?.recoveryPercent ?? readiness;
    final heroLabel = focused?.label ?? 'Readiness';
    final heroSubtitle = focusedStatus != null
        ? _focusedSubtitle(focusedStatus)
        : statusNote;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Single Dynamic Hero Header (shows Overall Readiness at rest, or
        //    the inspected muscle's live telemetry when focused — zero duplication)
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 2, 4, 0),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Text(
                          '$heroPercent%',
                          style: TextStyle(
                            color: focusedStatus != null
                                ? _rowPercentInk(focusedStatus, c, true)
                                : c.textPrimary,
                            fontSize: 32,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -1.0,
                            height: 1.05,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Flexible(
                          child: Text(
                            heroLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: focused != null
                                  ? c.textPrimary
                                  : c.textSecondary,
                              fontSize: 15,
                              fontWeight: focused != null
                                  ? FontWeight.w600
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (heroSubtitle.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        heroSubtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              AnimatedBuilder(
                animation: _camera,
                builder: (context, _) {
                  final zoomed = _isZoomed;
                  return Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (zoomed) ...[
                        GestureDetector(
                          key: const ValueKey('muscle_btn_full_body'),
                          behavior: HitTestBehavior.opaque,
                          onTap: _resetToFullBody,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 7,
                            ),
                            decoration: BoxDecoration(
                              color: c.isDark ? c.searchBg : c.card,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${_camera.zoom.toStringAsFixed(1)}×',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ],
                      GestureDetector(
                        key: const ValueKey('anatomy_flip_or_reset_btn'),
                        behavior: HitTestBehavior.opaque,
                        onTap: zoomed ? _resetToFullBody : _flipFrontBack,
                        child: Container(
                          width: 38,
                          height: 38,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: c.isDark ? c.searchBg : c.card,
                          ),
                          child: Icon(
                            zoomed
                                ? Icons.restart_alt_rounded
                                : Icons.autorenew_rounded,
                            size: 19,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),

        // 2. Full-Bleed Borderless 3D Anatomy Stage (strictly clipped on zoom)
        ClipRect(
          child: SizedBox(
            key: const ValueKey('interactive_3d_anatomy_stage'),
            height: 396,
            width: double.infinity,
            child: LayoutBuilder(
              builder: (ctx, box) {
                _stageSize = box.biggest;
                return Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: _handlePointerDown,
                  onPointerMove: _handlePointerMove,
                  onPointerUp: _handlePointerUpOrCancel,
                  onPointerCancel: _handlePointerUpOrCancel,
                  child: RawGestureDetector(
                    behavior: HitTestBehavior.opaque,
                    gestures: <Type, GestureRecognizerFactory>{
                      _Anatomy3DOrbitRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              _Anatomy3DOrbitRecognizer>(
                        () => _Anatomy3DOrbitRecognizer(),
                        (_Anatomy3DOrbitRecognizer instance) {
                          instance
                            ..onStart = _handleOrbitStart
                            ..onUpdate = _handleOrbitUpdate
                            ..onEnd = _handleOrbitEnd
                            ..isMultiTouch =
                                () => _isPinching || _pointers.length >= 2;
                        },
                      ),
                      TapGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              TapGestureRecognizer>(
                        () => TapGestureRecognizer(),
                        (TapGestureRecognizer instance) {
                          instance.onTapUp =
                              (d) => _handleBodyTap(d.localPosition);
                        },
                      ),
                      DoubleTapGestureRecognizer:
                          GestureRecognizerFactoryWithHandlers<
                              DoubleTapGestureRecognizer>(
                        () => DoubleTapGestureRecognizer(),
                        (DoubleTapGestureRecognizer instance) {
                          instance.onDoubleTap = _handleDoubleTap;
                        },
                      ),
                    },
                    child: TempoAnatomy3DCanvas(
                      camera: _camera,
                      muscleStyles: muscleStyles,
                      isDark: c.isDark,
                      showPedestal: true,
                      onEngineReady: (engine) => _engine = engine,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(height: 10),

        // 3. Single Canonical Muscle List (hairline-divided, zero bars, zero duplication)
        AppleCard(
          borderRadius: 22,
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          child: Column(
            children: [
              for (int i = 0; i < orderedMuscles.length; i++) ...[
                if (i > 0)
                  Divider(height: 1, thickness: 0.8, color: c.divider),
                _MinimalMuscleRow(
                  key: ValueKey('muscle_btn_${orderedMuscles[i].name}'),
                  label: orderedMuscles[i].label,
                  ago: _shortAgo(
                    widget.report.statusOf(orderedMuscles[i]).lastTrainedAt,
                  ),
                  sets7d:
                      widget.report.statusOf(orderedMuscles[i]).setsLast7Days,
                  percent:
                      widget.report.statusOf(orderedMuscles[i]).recoveryPercent,
                  percentColor: _rowPercentInk(
                    widget.report.statusOf(orderedMuscles[i]),
                    c,
                    orderedMuscles[i] == _focusedMuscle,
                  ),
                  focused: orderedMuscles[i] == _focusedMuscle,
                  onTap: () => _focusMuscle(
                    orderedMuscles[i],
                    scrollToTop: true,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  String _focusedSubtitle(MuscleRecoveryStatus st) {
    final ago = _shortAgo(st.lastTrainedAt);
    final setsLabel =
        '${st.setsLast7Days} ${st.setsLast7Days == 1 ? 'set' : 'sets'} this week';
    if (ago == null) return '${st.statusLabel} · $setsLabel';
    return '$ago · $setsLabel';
  }
}

class _MinimalMuscleRow extends StatelessWidget {
  final String label;
  final String? ago;
  final int sets7d;
  final int percent;
  final Color percentColor;
  final bool focused;
  final VoidCallback onTap;

  const _MinimalMuscleRow({
    super.key,
    required this.label,
    required this.ago,
    required this.sets7d,
    required this.percent,
    required this.percentColor,
    required this.focused,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        height: 48,
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: focused ? FontWeight.w700 : FontWeight.w500,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            if (ago != null) ...[
              Text(
                ago!,
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 14),
            ],
            SizedBox(
              width: 44,
              child: Text(
                '$percent%',
                textAlign: TextAlign.right,
                style: TextStyle(
                  color: percentColor,
                  fontSize: 14.5,
                  fontWeight: focused || percent < 85
                      ? FontWeight.w700
                      : FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Borderless, outline-free Primary & Secondary 3D anatomy strip for
/// Exercise Form Previews (supports horizontal drag to spin the mini 3D figure).
class ExerciseMuscleFocusStrip extends StatefulWidget {
  final ExerciseMuscleProfile profile;

  const ExerciseMuscleFocusStrip({
    super.key,
    required this.profile,
  });

  @override
  State<ExerciseMuscleFocusStrip> createState() =>
      _ExerciseMuscleFocusStripState();
}

class _ExerciseMuscleFocusStripState extends State<ExerciseMuscleFocusStrip> {
  late final AnatomyCameraController _camera;

  bool get _isBackDominant => widget.profile.primary.any(
        (m) =>
            m == MuscleGroup.back ||
            m == MuscleGroup.hamstrings ||
            m == MuscleGroup.glutes ||
            m == MuscleGroup.triceps,
      );

  @override
  void initState() {
    super.initState();
    _camera = AnatomyCameraController(
      yawDeg: _isBackDominant ? 162.0 : 18.0,
      pitchDeg: 6.0,
    );
  }

  @override
  void didUpdateWidget(covariant ExerciseMuscleFocusStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    _camera.setPose(yawDeg: _isBackDominant ? 162.0 : 18.0);
  }

  @override
  void dispose() {
    _camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final primaryInk = c.isDark ? c.accent : const Color(0xFFC44200);
    final primarySurface =
        c.isDark ? const Color(0xFFFF6E2B) : const Color(0xFFFF6420);
    final secondarySurface =
        c.isDark ? const Color(0xFFFF9F0A) : const Color(0xFFEB8A00);

    final styles = <MuscleGroup, AnatomyMusclePaint>{
      for (final m in widget.profile.secondary)
        m: AnatomyMusclePaint(
          color: secondarySurface,
          strength: 0.72,
        ),
      for (final m in widget.profile.primary)
        m: AnatomyMusclePaint(
          color: primarySurface,
          strength: 0.92,
          focused: true,
        ),
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (d) {
              _camera.setPose(yawDeg: _camera.yawDeg + d.delta.dx * 1.1);
            },
            child: SizedBox(
              width: 92,
              height: 136,
              child: TempoAnatomy3DCanvas(
                camera: _camera,
                muscleStyles: styles,
                isDark: c.isDark,
                showPedestal: false,
              ),
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'TARGET MUSCLES',
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.85,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ...widget.profile.primary.map(
                      (m) => _MuscleTag(
                        label: m.label,
                        fillColor: primarySurface.withValues(
                          alpha: c.isDark ? 0.20 : 0.12,
                        ),
                        textColor: primaryInk,
                      ),
                    ),
                    ...widget.profile.secondary.map(
                      (m) => _MuscleTag(
                        label: m.label,
                        fillColor: c.searchBg,
                        textColor: c.textSecondary,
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
  final Color fillColor;
  final Color textColor;

  const _MuscleTag({
    required this.label,
    required this.fillColor,
    required this.textColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: textColor,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.1,
        ),
      ),
    );
  }
}

/// Low-slop (`6 dp`) 2D orbit drag recognizer for the 3D anatomy viewport.
///
/// Claims the gesture arena ahead of ancestor `TempoShellScreen` horizontal
/// tab-swipes (`18 dp`) and `SingleChildScrollView` vertical drags (`18 dp`)
/// whenever a drag begins inside the 3D model stage, while still allowing
/// single taps (`< 6 dp`) and double-taps to pass cleanly through.
class _Anatomy3DOrbitRecognizer extends OneSequenceGestureRecognizer {
  VoidCallback? onStart;
  ValueChanged<Offset>? onUpdate;
  ValueChanged<Velocity>? onEnd;
  bool Function()? isMultiTouch;

  static const double _orbitSlop = 6.0;

  int? _activePointer;
  Offset _startPosition = Offset.zero;
  Offset _lastPosition = Offset.zero;
  bool _accepted = false;
  VelocityTracker? _velocityTracker;

  @override
  String get debugDescription => 'anatomy_3d_orbit';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_activePointer != null) {
      if (!_accepted) {
        _accepted = true;
        resolve(GestureDisposition.accepted);
      }
      return;
    }
    _activePointer = event.pointer;
    _startPosition = event.position;
    _lastPosition = event.position;
    _accepted = false;
    _velocityTracker = VelocityTracker.withKind(event.kind)
      ..addPosition(event.timeStamp, event.position);
    startTrackingPointer(event.pointer, event.transform);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _activePointer) return;

    if (event is PointerMoveEvent) {
      if (isMultiTouch?.call() ?? false) {
        if (!_accepted) {
          _accepted = true;
          resolve(GestureDisposition.accepted);
        }
        _lastPosition = event.position;
        return;
      }

      _velocityTracker?.addPosition(event.timeStamp, event.position);
      if (!_accepted) {
        if ((event.position - _startPosition).distance >= _orbitSlop) {
          _accepted = true;
          resolve(GestureDisposition.accepted);
          onStart?.call();
          final initialDelta = event.position - _lastPosition;
          _lastPosition = event.position;
          onUpdate?.call(initialDelta);
        }
      } else {
        final delta = event.position - _lastPosition;
        _lastPosition = event.position;
        onUpdate?.call(delta);
      }
    } else if (event is PointerUpEvent) {
      final wasAccepted = _accepted;
      final velocity = _velocityTracker?.getVelocity() ?? Velocity.zero;
      if (!wasAccepted) {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
      _reset();
      if (wasAccepted && !(isMultiTouch?.call() ?? false)) {
        onEnd?.call(velocity);
      }
    } else if (event is PointerCancelEvent) {
      if (!_accepted) {
        resolve(GestureDisposition.rejected);
      }
      stopTrackingPointer(event.pointer);
      _reset();
    }
  }

  @override
  void acceptGesture(int pointer) {
    if (pointer == _activePointer && !_accepted) {
      _accepted = true;
      onStart?.call();
    }
  }

  @override
  void rejectGesture(int pointer) {
    if (pointer == _activePointer) {
      stopTrackingPointer(pointer);
      _reset();
    }
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    _reset();
  }

  void _reset() {
    _activePointer = null;
    _accepted = false;
    _velocityTracker = null;
  }
}
