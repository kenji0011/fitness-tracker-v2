import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';
import 'bitchord_glass_lens.dart';
import 'liquid_glass_surface.dart';

/// Action item rendered inside a [TempoLiquidActionGroup].
class TempoLiquidAction {
  final Widget icon;
  final VoidCallback onPressed;
  final String? tooltip;
  final Key? buttonKey;

  const TempoLiquidAction({
    required this.icon,
    required this.onPressed,
    this.tooltip,
    this.buttonKey,
  });
}

/// Computes the exact LiquidDroid (`library/glass/src/lens.wgsl`, Apache 2.0)
/// cubic smooth-min metaball coupling factor `k` for circular buttons of
/// [radius] spaced at center-to-center [pitch], modulated by [fuse] (`0..1`).
double liquidActionGroupCouplingK(
  double radius,
  double pitch, {
  double fuse = 1.0,
}) {
  final clampedFuse = fuse.clamp(0.0, 1.0);
  if (radius <= 0.0 || pitch <= 0.0 || clampedFuse <= 0.001) return 0.0;
  final t = ((pitch - 2.0 * radius) / (0.58 * radius)).clamp(0.0, 1.0);
  final smooth = t * t * (3.0 - 2.0 * t);
  final fade = 1.0 - smooth;
  if (fade <= 0.0) return 0.0;
  final maxK = 0.87 * (math.sqrt(pitch * pitch + radius * radius) - radius);
  return math.min(radius * 1.24, math.max(0.0, maxK)) * fade * clampedFuse;
}

/// Evaluates the cubic polynomial smooth-min distance to two adjacent circles
/// at `(0, 0)` and `(pitch, 0)` (exact Dart mirror of `evalMetaballGroup` in
/// `shaders/liquid_glass_lens.frag`).
double liquidActionGroupPairSmin(double lx, double y, double pitch, double k) {
  final a = math.sqrt(lx * lx + y * y);
  final rx = lx - pitch;
  final b = math.sqrt(rx * rx + y * y);
  if (k <= 1e-4) return math.min(a, b);
  final h = math.max(k - (a - b).abs(), 0.0) / k;
  return math.min(a, b) - (k / 6.0) * h * h * h;
}

/// True when adjacent buttons at [diameter], [spacing], and [fuse] form a
/// continuous fused liquid glass meniscus bridge (`smin < radius` at midpoint).
bool liquidActionGroupIsFused({
  required double diameter,
  required double spacing,
  double fuse = 1.0,
}) {
  final radius = diameter * 0.5;
  final pitch = math.max(diameter * 0.72, diameter + spacing);
  final k = liquidActionGroupCouplingK(radius, pitch, fuse: fuse);
  if (k <= 1e-4) return false;
  return liquidActionGroupPairSmin(pitch * 0.5, 0.0, pitch, k) < radius - 0.05;
}

/// Builds a pixel-exact [Path] matching `evalMetaballGroup` in
/// `shaders/liquid_glass_lens.frag` for `count` (`2..5`) horizontal circular
/// buttons of [diameter] separated by edge-to-edge [spacing] and bridge [fuse].
///
/// When separated (`fuse == 0` at rest or wide `spacing`), returns `count`
/// clean independent circular ovals. When fused on press, returns a single
/// continuous outer silhouette path with zero internal strokes.
Path buildLiquidActionGroupPath({
  required int count,
  required double diameter,
  required double spacing,
  double fuse = 1.0,
  int bridgeSamples = 14,
}) {
  final path = Path();
  if (count <= 0 || diameter <= 0.0) return path;

  final radius = diameter * 0.5;
  final clampedCount = count.clamp(1, 5);
  final pitch = math.max(diameter * 0.72, diameter + spacing);

  if (clampedCount == 1) {
    path.addOval(Rect.fromCircle(center: Offset(radius, radius), radius: radius));
    return path;
  }

  final k = liquidActionGroupCouplingK(radius, pitch, fuse: fuse);
  final isConnected = k > 1e-4 &&
      liquidActionGroupPairSmin(pitch * 0.5, 0.0, pitch, k) < radius - 0.05;

  if (!isConnected) {
    for (int i = 0; i < clampedCount; i++) {
      final cx = radius + i * pitch;
      path.addOval(Rect.fromCircle(center: Offset(cx, radius), radius: radius));
    }
    return path;
  }

  double solveBridgeY(double lx) {
    var lo = 0.0;
    var hi = radius;
    for (int iter = 0; iter < 12; iter++) {
      final mid = (lo + hi) * 0.5;
      if (liquidActionGroupPairSmin(lx, mid, pitch, k) < radius) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    return ((lo + hi) * 0.5).clamp(0.0, radius);
  }

  final xs = List<double>.generate(
    bridgeSamples + 1,
    (s) => (s / bridgeSamples) * pitch,
  );
  final ys = List<double>.generate(
    bridgeSamples + 1,
    (s) => s == 0 || s == bridgeSamples ? radius : solveBridgeY(xs[s]),
  );

  path.moveTo(radius, 0.0);
  for (int i = 0; i < clampedCount - 1; i++) {
    final baseX = radius + i * pitch;
    for (int s = 1; s <= bridgeSamples; s++) {
      path.lineTo(baseX + xs[s], radius - ys[s]);
    }
  }

  final lastCx = radius + (clampedCount - 1) * pitch;
  path.arcTo(
    Rect.fromCircle(center: Offset(lastCx, radius), radius: radius),
    -math.pi * 0.5,
    math.pi,
    false,
  );

  for (int i = clampedCount - 2; i >= 0; i--) {
    final baseX = radius + i * pitch;
    for (int s = bridgeSamples - 1; s >= 0; s--) {
      path.lineTo(baseX + xs[s], radius + ys[s]);
    }
  }

  path.arcTo(
    Rect.fromCircle(center: Offset(radius, radius), radius: radius),
    math.pi * 0.5,
    math.pi,
    false,
  );
  path.close();
  return path;
}

/// Single-pass circular glass action toolbar ported from
/// NiladriHazra/LiquidDroid (`library/glass/src/actions.rs` + `lens.wgsl`,
/// Apache 2.0) to Flutter Impeller.
///
/// By default ([fuseOnPress] = `true`):
/// - **At rest:** buttons render as crisp, completely separate circular glass
///   bubbles at [spacing] (`8 dp` default) while sharing one GPU pass.
/// - **While pressed:** adjacent bubbles magnetically pull toward
///   [pressedSpacing] (`2.8 dp`) and melt together with a liquid metaball
///   meniscus bridge, then pinch off and snap cleanly back apart on release.
class TempoLiquidActionGroup extends StatefulWidget {
  final List<TempoLiquidAction> actions;
  final double diameter;

  /// Resting edge-to-edge gap between circular buttons in logical dp.
  final double spacing;

  /// Target edge-to-edge gap while a button is pressed when [fuseOnPress] is `true`.
  final double pressedSpacing;

  /// When `true` (default), circles remain cleanly separated at rest and only
  /// fuse with the liquid metaball bridge when a button is pressed.
  final bool fuseOnPress;

  final double glassOpacity;
  final bool enableBlur;
  final bool enableRefraction;

  const TempoLiquidActionGroup({
    super.key,
    required this.actions,
    this.diameter = 42.0,
    this.spacing = 8.0,
    this.pressedSpacing = 2.8,
    this.fuseOnPress = true,
    this.glassOpacity = 1.0,
    this.enableBlur = true,
    this.enableRefraction = true,
  });

  @override
  State<TempoLiquidActionGroup> createState() => _TempoLiquidActionGroupState();
}

class _TempoLiquidActionGroupState extends State<TempoLiquidActionGroup>
    with SingleTickerProviderStateMixin {
  int? _pressedIndex;
  bool _pendingRelease = false;
  late final AnimationController _fuseCtrl;
  Animation<double>? _routeAnim;
  bool _routeSettled = true;
  ui.FragmentProgram? _program;

  int get _sourceId => identityHashCode(this);

  @override
  void initState() {
    super.initState();
    _fuseCtrl = AnimationController(
      vsync: this,
      value: widget.fuseOnPress ? 0.0 : 1.0,
    )..addStatusListener(_onFuseStatus);
    _loadShader();
  }

  @override
  void didUpdateWidget(covariant TempoLiquidActionGroup oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.fuseOnPress != widget.fuseOnPress) {
      _pendingRelease = false;
      _fuseCtrl.value = widget.fuseOnPress ? 0.0 : 1.0;
    }
  }

  void _onFuseStatus(AnimationStatus status) {
    if (!mounted) return;
    if (status == AnimationStatus.completed && _pendingRelease) {
      _pendingRelease = false;
      _animateSeparate();
    } else if (status == AnimationStatus.dismissed && _pressedIndex != null) {
      setState(() => _pressedIndex = null);
    }
  }

  Duration get _fuseInDur => TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 125),
      );

  Duration get _fuseFinishDur => TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 70),
      );

  Duration get _fuseOutDur => TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 260),
      );

  void _animateFuse({required bool reduceMotion}) {
    if (!widget.fuseOnPress || reduceMotion) return;
    _pendingRelease = false;
    _fuseCtrl.animateTo(
      1.0,
      duration: _fuseInDur,
      curve: Curves.easeOutCubic,
    );
  }

  void _animateRelease({
    required bool reduceMotion,
    required bool cancelled,
  }) {
    if (!widget.fuseOnPress) return;
    if (reduceMotion) {
      _pendingRelease = false;
      _fuseCtrl.value = 0.0;
      return;
    }
    if (!cancelled && _fuseCtrl.value < 0.72) {
      _pendingRelease = true;
      _fuseCtrl.animateTo(
        1.0,
        duration: _fuseFinishDur,
        curve: Curves.easeOutCubic,
      );
      return;
    }
    _pendingRelease = false;
    _animateSeparate();
  }

  void _animateSeparate() {
    if (!mounted) return;
    _fuseCtrl.animateBack(
      0.0,
      duration: _fuseOutDur,
      curve: Curves.easeOutCubic,
    );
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
    final nextAnim = ModalRoute.of(context)?.animation;
    if (!identical(_routeAnim, nextAnim)) {
      _routeAnim?.removeStatusListener(_onRouteStatus);
      _routeAnim = nextAnim;
      _routeAnim?.addStatusListener(_onRouteStatus);
      _routeSettled = _routeAnim == null ||
          _routeAnim!.status == AnimationStatus.completed;
    }
  }

  void _onRouteStatus(AnimationStatus status) {
    final settled = status == AnimationStatus.completed;
    if (settled != _routeSettled && mounted) {
      setState(() => _routeSettled = settled);
    }
  }

  @override
  void dispose() {
    TempoGlobalTouchLight.instance.emitCancel(_sourceId);
    _routeAnim?.removeStatusListener(_onRouteStatus);
    _fuseCtrl.removeStatusListener(_onFuseStatus);
    _fuseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final count = widget.actions.length;
    if (count == 0) return const SizedBox.shrink();

    final clampedCount = count.clamp(1, 5);
    final d = widget.diameter;
    final restPitch = math.max(d * 0.72, d + widget.spacing);
    final restWidth = d + restPitch * (clampedCount - 1);

    final c = AppColors.of(context);
    final isDark = c.isDark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final isRtl = Directionality.of(context) == TextDirection.rtl;
    final route = ModalRoute.of(context);
    final routeHash = route != null ? identityHashCode(route) : null;

    return ValueListenableBuilder<TempoAppearanceSettings>(
      valueListenable: TempoAppearanceService.instance.notifier,
      builder: (context, appearance, _) {
        final useBlur = widget.enableBlur && appearance.allowDynamicBlur;
        final useRim = appearance.useLiquidGlass;
        final useLens = widget.enableRefraction &&
            useBlur &&
            appearance.useGlassRefraction &&
            _routeSettled &&
            clampedCount >= 2;
        final reduceMotion = appearance.reduceAnimation ||
            MediaQuery.disableAnimationsOf(context);
        final blurSigma = appearance.betterGlassPerformance ? 14.0 : 8.5;
        final scrollBoost = widget.glassOpacity.clamp(0.0, 1.0);

        final pressDur = reduceMotion
            ? Duration.zero
            : TempoAnimationSpeedService.instance.scale(
                const Duration(milliseconds: 95),
              );
        final releaseDur = reduceMotion
            ? Duration.zero
            : TempoAnimationSpeedService.instance.scale(
                const Duration(milliseconds: 240),
              );

        return SizedBox(
          width: restWidth,
          height: d,
          child: AnimatedBuilder(
            animation: _fuseCtrl,
            builder: (context, _) {
              final fuse = widget.fuseOnPress
                  ? (reduceMotion ? 0.0 : _fuseCtrl.value.clamp(0.0, 1.0))
                  : 1.0;
              final liveSpacing = widget.fuseOnPress
                  ? ui.lerpDouble(widget.spacing, widget.pressedSpacing, fuse)!
                  : widget.spacing;
              final livePitch = math.max(d * 0.72, d + liveSpacing);
              final liveWidth = d + livePitch * (clampedCount - 1);
              final dx = (restWidth - liveWidth) * 0.5;
              final isPressedAny = _pressedIndex != null || fuse > 0.05;
              final rimIntensity =
                  isPressedAny ? 1.24 : (1.06 + 0.10 * scrollBoost);

              final path = buildLiquidActionGroupPath(
                count: clampedCount,
                diameter: d,
                spacing: liveSpacing,
                fuse: fuse,
              );

              final fillColor = !useBlur
                  ? c.card
                  : (isDark
                      ? const Color(0xFF121212)
                          .withValues(alpha: isPressedAny ? 0.40 : 0.30)
                      : const Color(0xFFFAFAFA)
                          .withValues(alpha: isPressedAny ? 0.44 : 0.34));

              final paintedBody = CustomPaint(
                foregroundPainter: _LiquidGroupRimPainter(
                  path: path,
                  count: clampedCount,
                  diameter: d,
                  spacing: liveSpacing,
                  fuse: fuse,
                  isDark: isDark,
                  useRim: useRim,
                  intensity: rimIntensity,
                  borderColor: c.cardBorder,
                ),
                child: ColoredBox(
                  color: fillColor,
                  child: const SizedBox.expand(),
                ),
              );

              final refractedBody = useLens
                  ? BitChordGlassLensBox(
                      program: _program ?? TempoLiquidShaderCache.program,
                      isDark: isDark,
                      dpr: dpr,
                      useRefractionShader: true,
                      enableContactLight: true,
                      frameBuilder: (sz) {
                        if (sz.isEmpty) return BitChordLensFrame.inactive;
                        return BitChordLensFrame(
                          active: true,
                          rect: Offset.zero & sz,
                          borderRadius: d * 0.5,
                          refractionHeightDp: 9.0,
                          refractionAmountDp: 11.5,
                          depthEffect: 0.42,
                          aberration: 0.55,
                          rimAlpha: 0.40,
                          shadowAlpha: 0.0,
                          material: 1.0,
                          toneGrade: 0.72,
                          groupCount: clampedCount,
                          groupPitchDp: livePitch,
                          groupFuse: fuse,
                        );
                      },
                      child: paintedBody,
                    )
                  : paintedBody;

              final clippedGlass = ClipPath(
                clipper: _LiquidGroupPathClipper(
                  count: clampedCount,
                  diameter: d,
                  spacing: liveSpacing,
                  fuse: fuse,
                  path: path,
                ),
                child: useBlur
                    ? BackdropFilter(
                        filter: ui.ImageFilter.blur(
                          sigmaX: blurSigma,
                          sigmaY: blurSigma,
                          tileMode: ui.TileMode.clamp,
                        ),
                        child: refractedBody,
                      )
                    : paintedBody,
              );

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  // Soft ground shadow matching the live separated/fused silhouette
                  Positioned(
                    left: dx,
                    top: 0,
                    width: liveWidth,
                    height: d,
                    child: IgnorePointer(
                      child: CustomPaint(
                        painter: _LiquidGroupShadowPainter(
                          path: path,
                          count: clampedCount,
                          diameter: d,
                          spacing: liveSpacing,
                          fuse: fuse,
                          isDark: isDark,
                          alphaScale: 0.88 + 0.12 * scrollBoost,
                        ),
                      ),
                    ),
                  ),

                  // Single-pass blurred & refracted glass layer
                  Positioned(
                    left: dx,
                    top: 0,
                    width: liveWidth,
                    height: d,
                    child: IgnorePointer(child: clippedGlass),
                  ),

                  // Individual accessible button hit targets & icons on top
                  for (int i = 0; i < clampedCount; i++)
                    _buildActionSlot(
                      index: i,
                      action: widget.actions[i],
                      left: dx + (isRtl ? (clampedCount - 1 - i) : i) * livePitch,
                      diameter: d,
                      pressDur: pressDur,
                      releaseDur: releaseDur,
                      reduceMotion: reduceMotion,
                      routeHash: routeHash,
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildActionSlot({
    required int index,
    required TempoLiquidAction action,
    required double left,
    required double diameter,
    required Duration pressDur,
    required Duration releaseDur,
    required bool reduceMotion,
    required int? routeHash,
  }) {
    final isPressed = _pressedIndex == index;
    Widget slot = Semantics(
      button: true,
      label: action.tooltip,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (e) {
          if (!reduceMotion) {
            TempoGlobalTouchLight.instance.emitDown(
              sourceId: _sourceId,
              globalPosition: e.position,
              routeHash: routeHash,
            );
          }
        },
        onPointerMove: (e) {
          TempoGlobalTouchLight.instance.emitMove(_sourceId, e.position);
        },
        onPointerUp: (_) {
          TempoGlobalTouchLight.instance.emitUp(_sourceId);
        },
        onPointerCancel: (_) {
          TempoGlobalTouchLight.instance.emitCancel(_sourceId);
        },
        child: GestureDetector(
          key: action.buttonKey,
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) {
            setState(() => _pressedIndex = index);
            _animateFuse(reduceMotion: reduceMotion);
          },
          onTapUp: (_) {
            if (!widget.fuseOnPress || reduceMotion) {
              if (_pressedIndex == index) setState(() => _pressedIndex = null);
            }
            _animateRelease(reduceMotion: reduceMotion, cancelled: false);
          },
          onTapCancel: () {
            if (_pressedIndex == index) setState(() => _pressedIndex = null);
            _animateRelease(reduceMotion: reduceMotion, cancelled: true);
          },
          onTap: () {
            HapticFeedback.selectionClick();
            action.onPressed();
          },
          child: SizedBox(
            width: diameter,
            height: diameter,
            child: Center(
              child: AnimatedScale(
                scale: (!reduceMotion && isPressed) ? 1.12 : 1.0,
                duration: isPressed ? pressDur : releaseDur,
                curve: isPressed ? Curves.easeOutCubic : Curves.easeOutBack,
                child: action.icon,
              ),
            ),
          ),
        ),
      ),
    );

    if (action.tooltip != null) {
      slot = Tooltip(message: action.tooltip!, child: slot);
    }

    return Positioned(
      left: left,
      top: 0,
      width: diameter,
      height: diameter,
      child: slot,
    );
  }
}

class _LiquidGroupPathClipper extends CustomClipper<Path> {
  final int count;
  final double diameter;
  final double spacing;
  final double fuse;
  final Path path;

  const _LiquidGroupPathClipper({
    required this.count,
    required this.diameter,
    required this.spacing,
    required this.fuse,
    required this.path,
  });

  @override
  Path getClip(Size size) => path;

  @override
  bool shouldReclip(covariant _LiquidGroupPathClipper oldClipper) =>
      oldClipper.count != count ||
      oldClipper.diameter != diameter ||
      oldClipper.spacing != spacing ||
      oldClipper.fuse != fuse;
}

class _LiquidGroupShadowPainter extends CustomPainter {
  final Path path;
  final int count;
  final double diameter;
  final double spacing;
  final double fuse;
  final bool isDark;
  final double alphaScale;

  const _LiquidGroupShadowPainter({
    required this.path,
    required this.count,
    required this.diameter,
    required this.spacing,
    required this.fuse,
    required this.isDark,
    required this.alphaScale,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final shadowPaint = Paint()
      ..color = Colors.black.withValues(
        alpha: (isDark ? 0.36 : 0.085) * alphaScale,
      )
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12.0);
    canvas.save();
    canvas.translate(0, 5);
    canvas.drawPath(path, shadowPaint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _LiquidGroupShadowPainter oldDelegate) =>
      oldDelegate.count != count ||
      oldDelegate.diameter != diameter ||
      oldDelegate.spacing != spacing ||
      oldDelegate.fuse != fuse ||
      oldDelegate.isDark != isDark ||
      oldDelegate.alphaScale != alphaScale;
}

class _LiquidGroupRimPainter extends CustomPainter {
  final Path path;
  final int count;
  final double diameter;
  final double spacing;
  final double fuse;
  final bool isDark;
  final bool useRim;
  final double intensity;
  final Color borderColor;

  const _LiquidGroupRimPainter({
    required this.path,
    required this.count,
    required this.diameter,
    required this.spacing,
    required this.fuse,
    required this.isDark,
    required this.useRim,
    required this.intensity,
    required this.borderColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;

    if (!useRim) {
      final stroke = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.8
        ..isAntiAlias = true
        ..color = borderColor;
      canvas.drawPath(path, stroke);
      return;
    }

    final contour = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7
      ..isAntiAlias = true
      ..color = Colors.black.withValues(
        alpha: ((isDark ? 0.24 : 0.085) * intensity).clamp(0.0, 0.45),
      );
    canvas.drawPath(path, contour);

    final peak = ((isDark ? 0.46 : 0.94) * intensity).clamp(0.0, 1.0);
    final counter = ((isDark ? 0.26 : 0.72) * intensity).clamp(0.0, 1.0);
    final valley = ((isDark ? 0.08 : 0.18) * intensity).clamp(0.0, 1.0);
    final rimColors = [
      Colors.white.withValues(alpha: valley),
      Colors.white.withValues(alpha: counter),
      Colors.white.withValues(alpha: valley),
      Colors.white.withValues(alpha: peak),
      Colors.white.withValues(alpha: peak * 0.72),
      Colors.white.withValues(alpha: valley),
    ];
    const rimStops = [0.0, 0.13, 0.36, 0.62, 0.74, 1.0];

    final isFused = liquidActionGroupIsFused(
      diameter: diameter,
      spacing: spacing,
      fuse: fuse,
    );
    if (!isFused && count >= 2) {
      // At rest (separated), give each circular bubble its own centered 45°
      // specular rim matching standalone TempoGlassCircleButton 1:1.
      final radius = diameter * 0.5;
      final pitch = math.max(diameter * 0.72, diameter + spacing);
      for (int i = 0; i < count; i++) {
        final circleRect = Rect.fromCircle(
          center: Offset(radius + i * pitch, radius),
          radius: radius - 0.6,
        );
        final rimPaint = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.25
          ..isAntiAlias = true
          ..shader = SweepGradient(
            center: Alignment.center,
            colors: rimColors,
            stops: rimStops,
          ).createShader(circleRect);
        canvas.drawOval(circleRect, rimPaint);
      }
      return;
    }

    final rect = Offset.zero & size;
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.25
      ..isAntiAlias = true
      ..shader = SweepGradient(
        center: Alignment.center,
        colors: rimColors,
        stops: rimStops,
      ).createShader(rect);
    canvas.drawPath(path, rimPaint);
  }

  @override
  bool shouldRepaint(covariant _LiquidGroupRimPainter oldDelegate) =>
      oldDelegate.count != count ||
      oldDelegate.diameter != diameter ||
      oldDelegate.spacing != spacing ||
      oldDelegate.fuse != fuse ||
      oldDelegate.isDark != isDark ||
      oldDelegate.useRim != useRim ||
      oldDelegate.intensity != intensity ||
      oldDelegate.borderColor != borderColor;
}
