import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/appearance_service.dart';
import '../theme/app_colors.dart';
import 'bitchord_glass_lens.dart';
import 'bitchord_pill_motion.dart';
import 'liquid_glass_surface.dart';

/// iOS 26 / iOS 27 & LiquidDroid-calibrated 120Hz Liquid Glass toggle switch.
///
/// Design & physics:
/// - **Elongated iOS 26 pill proportions:** `58 × 30 dp` capsule track with a
///   `34 × 24 dp` elevated white capsule thumb at rest (`0%` GPU shader cost
///   when settled — `BackdropFilterLayer` detaches completely).
/// - **Crystal Liquid Glass lift on tap, hold, or slide:** powered by
///   [BitChordPillMotion] (8.33 ms first-frame lift lead, 200 ms minimum bloom
///   hold, decoupled X/Y overshoot springs, acceleration squash, flick momentum)
///   and [BitChordGlassLensBox] (`shaders/liquid_glass_lens.frag` 7-band prism
///   refraction + contact light). The thumb inflates into a crystal-clear
///   `46 × 34 dp` droplet overhanging the track while the resting white fill
///   dissolves (`1 - material`) so the colored ON/OFF rail refracts vividly
///   through the glass.
/// - **Zero `Opacity` around `BackdropFilter`:** disabled dimming adjusts track
///   and thumb paint alphas directly for locked-120Hz Impeller frame pacing.
/// - **Full Appearance integration:** honors `Reduce animation`, `Liquid Glass`,
///   `Better Performance for Glass`, and `Reduce Dynamic Blur`.
class TempoLiquidSwitch extends StatefulWidget {
  final bool value;
  final ValueChanged<bool>? onChanged;
  final Color? activeTrackColor;
  final Color? inactiveTrackColor;
  final String? semanticsLabel;

  const TempoLiquidSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    this.activeTrackColor,
    this.inactiveTrackColor,
    this.semanticsLabel,
  });

  static const double trackWidth = 58.0;
  static const double trackHeight = 30.0;
  static const double hitHeight = 44.0;
  static const double _inset = 3.0;
  static const Size _restThumb = Size(34.0, 24.0);
  static const Size _liftedThumb = Size(46.0, 34.0);

  @override
  State<TempoLiquidSwitch> createState() => _TempoLiquidSwitchState();
}

class _TempoLiquidSwitchState extends State<TempoLiquidSwitch>
    with TickerProviderStateMixin {
  ui.FragmentProgram? _program;
  late final BitChordPillMotion _motion;

  Timer? _holdLiftTimer;
  int? _activePointerId;
  Offset _pointerDownLocal = Offset.zero;
  double _dragStartPos = 0.0;
  bool _isDragging = false;
  bool _scrollRejected = false;
  bool _dragPreviewValue = false;

  int get _sourceId => identityHashCode(this);
  bool get _enabled => widget.onChanged != null;

  double get _travelSpan =>
      TempoLiquidSwitch.trackWidth -
      TempoLiquidSwitch._restThumb.width -
      TempoLiquidSwitch._inset * 2.0;

  @override
  void initState() {
    super.initState();
    _dragPreviewValue = widget.value;
    _motion = BitChordPillMotion(
      vsync: this,
      initialIndex: widget.value ? 1 : 0,
    )
      ..stepDp = _travelSpan
      ..reduceMotion = TempoAppearanceService.instance.reduceAnimation;
    _loadShader();
    TempoAppearanceService.instance.notifier.addListener(_syncAppearance);
  }

  void _syncAppearance() {
    if (!mounted) return;
    _motion.reduceMotion = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
  }

  Future<void> _loadShader() async {
    final existing = TempoLiquidShaderCache.program;
    if (existing != null) {
      _program = existing;
      return;
    }
    final loaded = await TempoLiquidShaderCache.load();
    if (loaded != null && mounted) {
      setState(() => _program = loaded);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.reduceMotion = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
  }

  @override
  void didUpdateWidget(covariant TempoLiquidSwitch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_isDragging && widget.value != oldWidget.value) {
      _dragPreviewValue = widget.value;
      _motion.animateTo(widget.value ? 1 : 0);
    }
  }

  @override
  void dispose() {
    TempoGlobalTouchLight.instance.emitCancel(_sourceId);
    TempoAppearanceService.instance.notifier.removeListener(_syncAppearance);
    _holdLiftTimer?.cancel();
    _motion.dispose();
    super.dispose();
  }

  void _enterDragMode(double rawPos) {
    if (_isDragging || _scrollRejected || !_enabled) return;
    _holdLiftTimer?.cancel();
    _isDragging = true;
    _dragStartPos = _motion.position.clamp(0.0, 1.0);
    _dragPreviewValue = _dragStartPos >= 0.5;
    _motion.startDrag(initialPosition: _dragStartPos);
    _motion.dragTo(rawPos, itemCount: 2);
  }

  void _handlePointerDown(PointerDownEvent event) {
    if (!_enabled || _activePointerId != null) return;
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryButton) {
      return;
    }
    _activePointerId = event.pointer;
    _pointerDownLocal = event.localPosition;
    _dragStartPos = _motion.position.clamp(0.0, 1.0);
    _isDragging = false;
    _scrollRejected = false;
    _holdLiftTimer?.cancel();

    if (!_motion.reduceMotion) {
      final route = ModalRoute.of(context);
      TempoGlobalTouchLight.instance.emitDown(
        sourceId: _sourceId,
        globalPosition: event.position,
        routeHash: route != null ? identityHashCode(route) : null,
      );
    }

    _holdLiftTimer = Timer(const Duration(milliseconds: 95), () {
      if (!mounted ||
          _activePointerId != event.pointer ||
          _isDragging ||
          _scrollRejected) {
        return;
      }
      _enterDragMode(_dragStartPos);
    });
  }

  void _handlePointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId) return;
    final dx = event.localPosition.dx - _pointerDownLocal.dx;
    final dy = event.localPosition.dy - _pointerDownLocal.dy;
    final absDx = dx.abs();
    final absDy = dy.abs();

    if (!_isDragging) {
      if (_scrollRejected) return;
      if (absDx >= 5.0 && absDx >= absDy * 0.85) {
        final rawPos = _dragStartPos + dx / _travelSpan;
        _enterDragMode(rawPos);
      } else if (absDy > 12.0 && absDy > absDx) {
        _scrollRejected = true;
        _holdLiftTimer?.cancel();
        TempoGlobalTouchLight.instance.emitCancel(_sourceId);
      }
      return;
    }

    TempoGlobalTouchLight.instance.emitMove(_sourceId, event.position);
    final rawPos = _dragStartPos + dx / _travelSpan;
    _motion.dragTo(rawPos, itemCount: 2);

    final nextPreview = rawPos >= 0.5;
    if (nextPreview != _dragPreviewValue) {
      _dragPreviewValue = nextPreview;
      HapticFeedback.selectionClick();
    }
  }

  void _handlePointerUp(PointerUpEvent event) {
    if (event.pointer != _activePointerId) return;
    _holdLiftTimer?.cancel();
    _activePointerId = null;
    TempoGlobalTouchLight.instance.emitUp(_sourceId);

    if (_isDragging) {
      _isDragging = false;
      final dx = event.localPosition.dx - _pointerDownLocal.dx;
      final movedEnough = dx.abs() >= 6.0;
      final targetBool = movedEnough
          ? (_dragStartPos + dx / _travelSpan) >= 0.5
          : !widget.value;
      _motion.release(targetBool ? 1 : 0);
      if (targetBool != widget.value) {
        HapticFeedback.selectionClick();
        widget.onChanged?.call(targetBool);
      }
      return;
    }

    if (_scrollRejected) {
      _scrollRejected = false;
      return;
    }

    // Crisp tap: toggle immediately, lift into crystal glass, glide & settle!
    final next = !widget.value;
    HapticFeedback.selectionClick();
    _motion.animateTo(next ? 1 : 0);
    widget.onChanged?.call(next);
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointerId) return;
    _holdLiftTimer?.cancel();
    _activePointerId = null;
    _scrollRejected = false;
    TempoGlobalTouchLight.instance.emitCancel(_sourceId);
    if (_isDragging) {
      _isDragging = false;
      _motion.release(widget.value ? 1 : 0);
    }
  }

  Offset _thumbCenter() {
    final pos = _motion.position;
    final leftCenter =
        TempoLiquidSwitch._inset + TempoLiquidSwitch._restThumb.width * 0.5;
    final cx = leftCenter + pos * _travelSpan;
    return Offset(cx, TempoLiquidSwitch.hitHeight * 0.5);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isDark = c.isDark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final activeColor = widget.activeTrackColor ?? c.accent;
    final inactiveColor = widget.inactiveTrackColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.17)
            : const Color(0xFF787880).withValues(alpha: 0.22));
    final disabledAlpha = _enabled ? 1.0 : 0.44;

    return ValueListenableBuilder<TempoAppearanceSettings>(
      valueListenable: TempoAppearanceService.instance.notifier,
      builder: (context, appearance, _) {
        _motion.reduceMotion = appearance.reduceAnimation ||
            MediaQuery.disableAnimationsOf(context);
        final showLiftedGlass =
            _enabled && appearance.useLiquidGlass && !appearance.reduceAnimation;

        return Semantics(
          label: widget.semanticsLabel,
          toggled: widget.value,
          enabled: _enabled,
          onTap: _enabled
              ? () {
                  final next = !widget.value;
                  HapticFeedback.selectionClick();
                  _motion.animateTo(next ? 1 : 0);
                  widget.onChanged?.call(next);
                }
              : null,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _enabled ? () {} : null,
            onHorizontalDragStart: _enabled ? (_) {} : null,
            onHorizontalDragUpdate: _enabled ? (_) {} : null,
            onHorizontalDragEnd: _enabled ? (_) {} : null,
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: _handlePointerDown,
              onPointerMove: _handlePointerMove,
              onPointerUp: _handlePointerUp,
              onPointerCancel: _handlePointerCancel,
              child: SizedBox(
                width: TempoLiquidSwitch.trackWidth,
                height: TempoLiquidSwitch.hitHeight,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // Layer 1 (PAINT-ONLY): iOS 26 recessed track + resting
                    // elongated white capsule thumb (dissolves smoothly as
                    // crystal refraction lens lifts -> 0 rebuilds per frame!).
                    Positioned.fill(
                      child: IgnorePointer(
                        child: CustomPaint(
                          painter: _LiquidSwitchTrackAndThumbPainter(
                            motion: _motion,
                            travelSpan: _travelSpan,
                            activeColor: activeColor,
                            inactiveColor: inactiveColor,
                            isDark: isDark,
                            disabledAlpha: disabledAlpha,
                            clearWhileLifted:
                                appearance.useGlassRefraction && showLiftedGlass,
                          ),
                        ),
                      ),
                    ),

                    // Layer 2 (TOP, ZERO-ALLOCATION POOLED GPU LENS):
                    // Crystal Liquid Glass refracting droplet while tapped or
                    // dragged; completely detached at rest (0% GPU cost).
                    if (showLiftedGlass)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: BitChordGlassLensBox(
                            program: _program ?? TempoLiquidShaderCache.program,
                            repaint: _motion,
                            isDark: isDark,
                            dpr: dpr,
                            useRefractionShader: appearance.useGlassRefraction,
                            enableContactLight: true,
                            frameBuilder: (_) {
                              if (_motion.isFlat) {
                                return BitChordLensFrame.inactive;
                              }
                              final liveSize = _motion.liveSize(
                                TempoLiquidSwitch._restThumb,
                                TempoLiquidSwitch._liftedThumb,
                              );
                              final localRect = Rect.fromCenter(
                                center: _thumbCenter(),
                                width: liveSize.width,
                                height: liveSize.height,
                              );
                              final presence = _motion.glassPresence;
                              final material = _motion.material;
                              final rimAlpha =
                                  (material * _motion.rimFactor).clamp(0.0, 1.0);
                              return BitChordLensFrame(
                                active: true,
                                rect: localRect,
                                borderRadius: liveSize.height * 0.5,
                                refractionHeightDp: 9.5 * presence,
                                refractionAmountDp: 12.5 * material,
                                depthEffect: 0.52,
                                aberration: 0.95,
                                rimAlpha: rimAlpha,
                                shadowAlpha: rimAlpha,
                                material: material,
                                toneGrade: 0.18,
                              );
                            },
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _LiquidSwitchTrackAndThumbPainter extends CustomPainter {
  final BitChordPillMotion motion;
  final double travelSpan;
  final Color activeColor;
  final Color inactiveColor;
  final bool isDark;
  final double disabledAlpha;
  final bool clearWhileLifted;

  _LiquidSwitchTrackAndThumbPainter({
    required this.motion,
    required this.travelSpan,
    required this.activeColor,
    required this.inactiveColor,
    required this.isDark,
    required this.disabledAlpha,
    required this.clearWhileLifted,
  }) : super(repaint: motion);

  @override
  void paint(Canvas canvas, Size size) {
    final trackTop = (size.height - TempoLiquidSwitch.trackHeight) * 0.5;
    final trackRect = Rect.fromLTWH(
      0.0,
      trackTop,
      TempoLiquidSwitch.trackWidth,
      TempoLiquidSwitch.trackHeight,
    );
    final trackRadius = TempoLiquidSwitch.trackHeight * 0.5;
    final trackRRect = RRect.fromRectAndRadius(
      trackRect,
      Radius.circular(trackRadius),
    );

    final progress = motion.position.clamp(0.0, 1.0);
    final baseTrack = Color.lerp(inactiveColor, activeColor, progress)!;
    final trackFill = baseTrack.withValues(alpha: baseTrack.a * disabledAlpha);

    // 1. Recessed pill track
    canvas.drawRRect(trackRRect, Paint()..color = trackFill);

    // Subtle inner top cavity shading + crisp 0.7px contour for tactile depth
    canvas.save();
    canvas.clipRRect(trackRRect);
    final innerShade = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(
            alpha: (isDark ? 0.24 : 0.08) * disabledAlpha,
          ),
          Colors.transparent,
          Colors.white.withValues(
            alpha: (isDark ? 0.05 : 0.10) * disabledAlpha,
          ),
        ],
        stops: const [0.0, 0.36, 1.0],
      ).createShader(trackRect);
    canvas.drawRect(trackRect, innerShade);
    canvas.restore();

    final trackBorder = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..isAntiAlias = true
      ..color = isDark
          ? Colors.white.withValues(
              alpha: (0.09 + 0.06 * progress) * disabledAlpha,
            )
          : Colors.black.withValues(
              alpha: (0.06 * (1.0 - progress * 0.45)) * disabledAlpha,
            );
    canvas.drawRRect(trackRRect.deflate(0.35), trackBorder);

    // 2. Elongated white capsule thumb (fades smoothly to crystal glass on lift)
    final restAlpha =
        (clearWhileLifted ? (1.0 - motion.material).clamp(0.0, 1.0) : 1.0) *
            disabledAlpha;
    if (restAlpha <= 0.004) return;

    final liveSize = motion.liveSize(
      TempoLiquidSwitch._restThumb,
      TempoLiquidSwitch._liftedThumb,
    );
    final leftCenter =
        TempoLiquidSwitch._inset + TempoLiquidSwitch._restThumb.width * 0.5;
    final cx = leftCenter + motion.position * travelSpan;
    final cy = size.height * 0.5;
    final thumbRect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: liveSize.width,
      height: liveSize.height,
    );
    final thumbRRect = RRect.fromRectAndRadius(
      thumbRect,
      Radius.circular(liveSize.height * 0.5),
    );

    // Soft floating elevation shadow beneath the white capsule
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(
        alpha: (isDark ? 0.34 : 0.16) * restAlpha,
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
    canvas.drawRRect(thumbRRect.shift(const Offset(0, 1.6)), shadowPaint);

    // Crisp convex iOS 26 pearlescent white capsule fill
    final thumbPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.white.withValues(alpha: restAlpha),
          const Color(0xFFF5F6FA).withValues(alpha: restAlpha),
        ],
      ).createShader(thumbRect);
    canvas.drawRRect(thumbRRect, thumbPaint);

    // Hairline specular rim around the resting capsule
    final thumbRim = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..isAntiAlias = true
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.32 * restAlpha)
          : Colors.black.withValues(alpha: 0.055 * restAlpha);
    canvas.drawRRect(thumbRRect.deflate(0.3), thumbRim);
  }

  @override
  bool shouldRepaint(covariant _LiquidSwitchTrackAndThumbPainter oldDelegate) =>
      oldDelegate.travelSpan != travelSpan ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor ||
      oldDelegate.isDark != isDark ||
      oldDelegate.disabledAlpha != disabledAlpha ||
      oldDelegate.clearWhileLifted != clearWhileLifted;
}
