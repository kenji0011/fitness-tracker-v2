import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';

/// Semantic 3-stop iridescent color palette for [TempoDitherWaveCard].
@immutable
class TempoDitherWavePalette {
  final Color leading;
  final Color crest;
  final Color trailing;

  const TempoDitherWavePalette({
    required this.leading,
    required this.crest,
    required this.trailing,
  });

  /// Warm Tempo Orange -> Solar Gold -> Electric Cyan (Workout start & CTA unlock).
  static const TempoDitherWavePalette workoutIgnite = TempoDitherWavePalette(
    leading: Color(0xFFFF6A24),
    crest: Color(0xFFFFB020),
    trailing: Color(0xFF28D7FF),
  );

  /// Emerald -> Electric Cyan -> Violet (Exercise verified / completion milestones).
  static const TempoDitherWavePalette verifiedEmerald = TempoDitherWavePalette(
    leading: Color(0xFF34C759),
    crest: Color(0xFF28D7FF),
    trailing: Color(0xFF8B84FF),
  );

  /// Sky Cyan -> Azure -> Violet (Live Step Counter & cool sensor activation).
  static const TempoDitherWavePalette liveCool = TempoDitherWavePalette(
    leading: Color(0xFF38BDF8),
    crest: Color(0xFF2EA7FF),
    trailing: Color(0xFF8B84FF),
  );

  /// Derives a harmonious 3-stop chromatic palette from any Journey or Goal accent.
  factory TempoDitherWavePalette.fromAccent(Color accent) {
    final hsl = HSLColor.fromColor(accent);
    final shiftedWarm = hsl
        .withHue((hsl.hue + 34.0) % 360.0)
        .withSaturation((hsl.saturation * 1.05).clamp(0.55, 1.0))
        .withLightness(hsl.lightness.clamp(0.48, 0.64))
        .toColor();
    final shiftedCool = hsl
        .withHue((hsl.hue + 148.0) % 360.0)
        .withSaturation((hsl.saturation * 0.96).clamp(0.58, 1.0))
        .withLightness(hsl.lightness.clamp(0.50, 0.66))
        .toColor();
    return TempoDitherWavePalette(
      leading: accent,
      crest: shiftedWarm,
      trailing: shiftedCool,
    );
  }
}

/// Global one-time prewarm cache for `shaders/dither_waves.frag`.
class TempoDitherWaveShaderCache {
  TempoDitherWaveShaderCache._();

  static ui.FragmentProgram? _program;
  static Future<ui.FragmentProgram?>? _loading;

  static ui.FragmentProgram? get program => _program;

  static Future<ui.FragmentProgram?> load() {
    if (_program != null) return Future.value(_program);
    return _loading ??= _loadInternal();
  }

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      _program = await ui.FragmentProgram.fromAsset('shaders/dither_waves.frag');
      return _program;
    } catch (_) {
      return null;
    }
  }
}

/// One-shot trigger request stored on [TempoDitherWaveController].
@immutable
class _DitherWaveTrigger {
  final int token;
  final Offset origin;
  final TempoDitherWavePalette palette;
  final Duration duration;
  final double intensity;

  const _DitherWaveTrigger({
    required this.token,
    required this.origin,
    required this.palette,
    required this.duration,
    required this.intensity,
  });
}

/// Controller that fires one-shot Dither Wave state-change sweeps on a
/// [TempoDitherWaveCard]. Uses zero CPU/GPU resources while idle.
class TempoDitherWaveController extends ChangeNotifier {
  int _token = 0;
  bool _isAnimating = false;
  _DitherWaveTrigger? _latest;

  /// True while an attached [TempoDitherWaveCard] is actively sweeping.
  bool get isAnimating => _isAnimating;

  /// Monotonically increasing count of fired waves (useful for tests).
  int get triggerCount => _token;

  _DitherWaveTrigger? get _latestTrigger => _latest;

  void _setAnimating(bool value) {
    _isAnimating = value;
  }

  /// Triggers a single dithered pixel wave sweeping across the card from
  /// normalized [origin] (`0..1` in card coordinates).
  void trigger({
    Offset origin = const Offset(0.5, 0.85),
    TempoDitherWavePalette palette = TempoDitherWavePalette.workoutIgnite,
    Duration duration = const Duration(milliseconds: 780),
    double intensity = 1.0,
  }) {
    _token++;
    _latest = _DitherWaveTrigger(
      token: _token,
      origin: Offset(origin.dx.clamp(0.0, 1.0), origin.dy.clamp(0.0, 1.0)),
      palette: palette,
      duration: duration,
      intensity: intensity.clamp(0.0, 1.0),
    );
    notifyListeners();
  }
}

/// Wraps any rounded card or pill with Cristian Javier-inspired multicolored
/// 8x8 Bayer dither state-change waves.
///
/// Impeller 120Hz guarantees:
/// - Invariant keyed `Stack` spine (0 child reparenting / 0 `deactivate` calls)
/// - Zero `BackdropFilter` inside `Opacity`
/// - Zero idle ticker/paint cost once settled (`progress == 1.0`)
/// - Respects Appearance Settings (`ditherWaves`, `reduceAnimation`) and
///   `TempoAnimationSpeedService` (`Relaxed` / `Balanced` / `Fast`)
class TempoDitherWaveCard extends StatefulWidget {
  final TempoDitherWaveController controller;
  final double borderRadius;
  final Widget child;
  final bool autoTriggerOnMount;
  final Offset autoTriggerOrigin;
  final TempoDitherWavePalette autoTriggerPalette;
  final Duration autoTriggerDuration;
  final double autoTriggerIntensity;

  const TempoDitherWaveCard({
    super.key,
    required this.controller,
    required this.borderRadius,
    required this.child,
    this.autoTriggerOnMount = false,
    this.autoTriggerOrigin = const Offset(0.5, 0.85),
    this.autoTriggerPalette = TempoDitherWavePalette.workoutIgnite,
    this.autoTriggerDuration = const Duration(milliseconds: 820),
    this.autoTriggerIntensity = 1.0,
  });

  @override
  State<TempoDitherWaveCard> createState() => _TempoDitherWaveCardState();
}

class _TempoDitherWaveCardState extends State<TempoDitherWaveCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim;
  ui.FragmentProgram? _program;
  _DitherWaveTrigger? _active;
  int _lastHandledToken = 0;

  @override
  void initState() {
    super.initState();
    _anim = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    )..addStatusListener(_onAnimStatus);
    _program = TempoDitherWaveShaderCache.program;
    if (_program == null) {
      TempoDitherWaveShaderCache.load().then((prog) {
        if (prog != null && mounted) {
          setState(() => _program = prog);
        }
      });
    }
    widget.controller.addListener(_onTrigger);

    if (widget.autoTriggerOnMount) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        widget.controller.trigger(
          origin: widget.autoTriggerOrigin,
          palette: widget.autoTriggerPalette,
          duration: widget.autoTriggerDuration,
          intensity: widget.autoTriggerIntensity,
        );
      });
    }
  }

  @override
  void didUpdateWidget(covariant TempoDitherWaveCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onTrigger);
      widget.controller.addListener(_onTrigger);
      _lastHandledToken = widget.controller.triggerCount;
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onTrigger);
    widget.controller._setAnimating(false);
    _anim.removeStatusListener(_onAnimStatus);
    _anim.dispose();
    super.dispose();
  }

  void _onAnimStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed ||
        status == AnimationStatus.dismissed) {
      widget.controller._setAnimating(false);
    }
  }

  void _onTrigger() {
    if (!mounted) return;
    final trig = widget.controller._latestTrigger;
    if (trig == null || trig.token == _lastHandledToken) return;
    _lastHandledToken = trig.token;

    final appearance = TempoAppearanceService.instance.value;
    final reduced = appearance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    if (!appearance.ditherWaves) {
      widget.controller._setAnimating(false);
      return;
    }

    _active = trig;
    final baseDuration = reduced
        ? const Duration(milliseconds: 220)
        : TempoAnimationSpeedService.instance.scale(trig.duration);
    _anim.duration = baseDuration;
    widget.controller._setAnimating(true);
    setState(() {});
    _anim.forward(from: 0.0);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          KeyedSubtree(
            key: const ValueKey<String>('dither_wave_child'),
            child: widget.child,
          ),
          Positioned.fill(
            key: const ValueKey<String>('dither_wave_overlay'),
            child: IgnorePointer(
              child: RepaintBoundary(
                child: CustomPaint(
                  painter: _DitherWaveOverlayPainter(
                    animation: _anim,
                    controller: widget.controller,
                    program: _program,
                    trigger: _active,
                    borderRadius: widget.borderRadius,
                    dpr: dpr,
                    isDark: c.isDark,
                    reducedMotion: reduced,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DitherWaveOverlayPainter extends CustomPainter {
  final Animation<double> animation;
  final TempoDitherWaveController controller;
  final ui.FragmentProgram? program;
  final _DitherWaveTrigger? trigger;
  final double borderRadius;
  final double dpr;
  final bool isDark;
  final bool reducedMotion;

  _DitherWaveOverlayPainter({
    required this.animation,
    required this.controller,
    required this.program,
    required this.trigger,
    required this.borderRadius,
    required this.dpr,
    required this.isDark,
    required this.reducedMotion,
  }) : super(repaint: animation);

  @override
  void paint(Canvas canvas, Size size) {
    final t = animation.value;
    final trig = trigger ?? controller._latestTrigger;
    if (trig == null || t <= 0.001 || t >= 0.999 || size.isEmpty) return;

    if (reducedMotion) {
      // Crisp, subtle accent border pulse under Reduce Animation
      final pulse = math.sin(t * math.pi).clamp(0.0, 1.0);
      final rrect = RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(borderRadius),
      );
      canvas.drawRRect(
        rrect.deflate(0.9),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.8
          ..color = trig.palette.leading
              .withValues(alpha: (isDark ? 0.65 : 0.48) * pulse),
      );
      return;
    }

    final prog = program;
    if (prog != null) {
      final shader = prog.fragmentShader();
      // Uniform layout matching shaders/dither_waves.frag (18 floats)
      shader.setFloat(0, size.width);
      shader.setFloat(1, size.height);
      shader.setFloat(2, t);
      shader.setFloat(3, trig.origin.dx);
      shader.setFloat(4, trig.origin.dy);
      shader.setFloat(5, borderRadius);
      shader.setFloat(6, 3.8);
      shader.setFloat(7, trig.palette.leading.r);
      shader.setFloat(8, trig.palette.leading.g);
      shader.setFloat(9, trig.palette.leading.b);
      shader.setFloat(10, trig.palette.crest.r);
      shader.setFloat(11, trig.palette.crest.g);
      shader.setFloat(12, trig.palette.crest.b);
      shader.setFloat(13, trig.palette.trailing.r);
      shader.setFloat(14, trig.palette.trailing.g);
      shader.setFloat(15, trig.palette.trailing.b);
      shader.setFloat(16, isDark ? 1.0 : 0.0);
      shader.setFloat(17, trig.intensity);
      shader.setFloat(18, 0.0); // Mode 0.0: rounded card sweep

      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
      return;
    }

    // Lightweight Canvas fallback (used in headless flutter_test or while shader loads)
    _paintFallbackDitherWave(canvas, size, t, trig);
  }

  void _paintFallbackDitherWave(
    Canvas canvas,
    Size size,
    double t,
    _DitherWaveTrigger trig,
  ) {
    final eased = 1.0 - math.pow(1.0 - t, 2.35).toDouble();
    final life = (t / 0.10).clamp(0.0, 1.0) *
        (1.0 - ((t - 0.76) / 0.24).clamp(0.0, 1.0));
    if (life <= 0.005) return;

    final origin = Offset(
      size.width * trig.origin.dx,
      size.height * trig.origin.dy,
    );
    final maxDist = math.max(
      math.max(origin.distance, (Offset(size.width, 0) - origin).distance),
      math.max(
        (Offset(0, size.height) - origin).distance,
        (Offset(size.width, size.height) - origin).distance,
      ),
    );
    final waveRadius = maxDist * (-0.15 + 1.40 * eased);
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(borderRadius),
    );

    canvas.save();
    canvas.clipRRect(rrect);

    const cell = 6.0;
    final cols = (size.width / cell).ceil();
    final rows = (size.height / cell).ceil();
    final paint = Paint()..style = PaintingStyle.fill;

    for (int y = 0; y < rows; y++) {
      for (int x = 0; x < cols; x++) {
        final cx = (x + 0.5) * cell;
        final cy = (y + 0.5) * cell;
        final dist = (Offset(cx, cy) - origin).distance;
        final delta = (dist - waveRadius) / math.max(maxDist, 1.0);
        final env = math.exp(-math.pow(delta / 0.20, 2));
        final bayer = (((x & 1) * 2 + (y & 1) * 3 - 4 * (x & 1) * (y & 1)) / 4.0);
        if (env * life * 1.15 > bayer) {
          final mixT = (0.5 - delta * 2.0).clamp(0.0, 1.0);
          final col = mixT < 0.5
              ? Color.lerp(trig.palette.leading, trig.palette.crest, mixT * 2)!
              : Color.lerp(
                  trig.palette.crest,
                  trig.palette.trailing,
                  (mixT - 0.5) * 2,
                )!;
          paint.color = col.withValues(
            alpha: (env * life * (isDark ? 0.72 : 0.48) * trig.intensity)
                .clamp(0.0, 1.0),
          );
          canvas.drawRect(Rect.fromLTWH(x * cell, y * cell, cell - 0.8, cell - 0.8), paint);
        }
      }
    }

    canvas.drawRRect(
      rrect.deflate(0.9),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..color = trig.palette.crest.withValues(
          alpha: (life * (isDark ? 0.75 : 0.55) * trig.intensity).clamp(0.0, 1.0),
        ),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DitherWaveOverlayPainter oldDelegate) =>
      oldDelegate.program != program ||
      oldDelegate.trigger != trigger ||
      oldDelegate.borderRadius != borderRadius ||
      oldDelegate.dpr != dpr ||
      oldDelegate.isDark != isDark ||
      oldDelegate.reducedMotion != reducedMotion;
}

/// Shared bottom-to-top undulating wave height calculation matching
/// `shaders/dither_waves.frag` (mode `1.0`) so [TempoDitherWipeClipper] and
/// [TempoDitherScreenWipe] stay 100% locked across every 120Hz frame.
double computeTempoDitherWipeWaveY({
  required double xNorm,
  required double height,
  required double progress,
}) {
  final t = progress.clamp(0.0, 1.0);
  final eased = 1.0 - math.pow(1.0 - t, 1.85).toDouble();
  final baseY = ui.lerpDouble(height * 1.12, -height * 0.16, eased)!;
  final waveAmp = math.sin(t * math.pi);
  final undulation =
      (math.sin(xNorm * 2.0 * math.pi * 1.35 + t * 5.2) * 18.0 +
              math.cos(xNorm * 2.0 * math.pi * 2.50 - t * 3.8) * 9.0) *
          waveAmp;
  return baseY + undulation;
}

/// Clips an outgoing full-screen overlay (e.g. `GO` countdown) from bottom to
/// top along the exact undulating wave curve of [TempoDitherScreenWipe],
/// revealing the live Workout screen cleanly underneath with zero `Opacity`
/// around `BackdropFilter`.
class TempoDitherWipeClipper extends CustomClipper<Path> {
  final double progress;

  const TempoDitherWipeClipper({required this.progress});

  @override
  Path getClip(Size size) {
    final t = progress.clamp(0.0, 1.0);
    if (t <= 0.001) {
      return Path()..addRect(Offset.zero & size);
    }
    if (t >= 0.999) {
      return Path();
    }
    const samples = 36;
    final path = Path()
      ..moveTo(0, 0)
      ..lineTo(size.width, 0);
    for (int i = samples; i >= 0; i--) {
      final xNorm = i / samples;
      final y = computeTempoDitherWipeWaveY(
        xNorm: xNorm,
        height: size.height,
        progress: t,
      ).clamp(-size.height * 0.2, size.height * 1.15);
      path.lineTo(xNorm * size.width, y);
    }
    path.close();
    return path;
  }

  @override
  bool shouldReclip(covariant TempoDitherWipeClipper oldClipper) =>
      oldClipper.progress != progress;
}

/// Full-screen bottom-to-top multicolored 8x8 Bayer Dither Wave curtain wipe
/// rendered directly over the rising edge of [TempoDitherWipeClipper].
class TempoDitherScreenWipe extends StatefulWidget {
  final Animation<double> progress;
  final TempoDitherWavePalette palette;
  final double intensity;

  const TempoDitherScreenWipe({
    super.key,
    required this.progress,
    this.palette = TempoDitherWavePalette.workoutIgnite,
    this.intensity = 1.0,
  });

  @override
  State<TempoDitherScreenWipe> createState() => _TempoDitherScreenWipeState();
}

class _TempoDitherScreenWipeState extends State<TempoDitherScreenWipe> {
  ui.FragmentProgram? _program;

  @override
  void initState() {
    super.initState();
    _program = TempoDitherWaveShaderCache.program;
    if (_program == null) {
      TempoDitherWaveShaderCache.load().then((prog) {
        if (prog != null && mounted) {
          setState(() => _program = prog);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _DitherScreenWipePainter(
            progress: widget.progress,
            program: _program,
            palette: widget.palette,
            isDark: c.isDark,
            intensity: widget.intensity,
          ),
          size: Size.infinite,
        ),
      ),
    );
  }
}

class _DitherScreenWipePainter extends CustomPainter {
  final Animation<double> progress;
  final ui.FragmentProgram? program;
  final TempoDitherWavePalette palette;
  final bool isDark;
  final double intensity;

  _DitherScreenWipePainter({
    required this.progress,
    required this.program,
    required this.palette,
    required this.isDark,
    required this.intensity,
  }) : super(repaint: progress);

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress.value;
    if (t <= 0.001 || t >= 0.999 || size.isEmpty) return;

    final prog = program;
    if (prog != null) {
      final shader = prog.fragmentShader();
      shader.setFloat(0, size.width);
      shader.setFloat(1, size.height);
      shader.setFloat(2, t);
      shader.setFloat(3, 0.5);
      shader.setFloat(4, 1.0);
      shader.setFloat(5, 0.0);
      shader.setFloat(6, 4.5);
      shader.setFloat(7, palette.leading.r);
      shader.setFloat(8, palette.leading.g);
      shader.setFloat(9, palette.leading.b);
      shader.setFloat(10, palette.crest.r);
      shader.setFloat(11, palette.crest.g);
      shader.setFloat(12, palette.crest.b);
      shader.setFloat(13, palette.trailing.r);
      shader.setFloat(14, palette.trailing.g);
      shader.setFloat(15, palette.trailing.b);
      shader.setFloat(16, isDark ? 1.0 : 0.0);
      shader.setFloat(17, intensity);
      shader.setFloat(18, 1.0); // Mode 1.0: full-screen bottom-to-top wipe

      canvas.drawRect(Offset.zero & size, Paint()..shader = shader);
      return;
    }

    // Lightweight Canvas fallback for headless widget tests
    const cell = 10.0;
    final cols = (size.width / cell).ceil();
    final rows = (size.height / cell).ceil();
    final paint = Paint()..style = PaintingStyle.fill;
    final life = (t / 0.06).clamp(0.0, 1.0) *
        (1.0 - ((t - 0.86) / 0.14).clamp(0.0, 1.0));
    if (life <= 0.005) return;

    for (int x = 0; x < cols; x++) {
      final xNorm = ((x + 0.5) * cell / size.width).clamp(0.0, 1.0);
      final waveY = computeTempoDitherWipeWaveY(
        xNorm: xNorm,
        height: size.height,
        progress: t,
      );
      final minRow = ((waveY - size.height * 0.18) / cell).floor().clamp(0, rows);
      final maxRow = ((waveY + size.height * 0.26) / cell).ceil().clamp(0, rows);
      for (int y = minRow; y < maxRow; y++) {
        final cy = (y + 0.5) * cell;
        final dy = (cy - waveY) / math.max(size.height, 1.0);
        final env = math.exp(-math.pow(dy / (dy < 0 ? 0.08 : 0.14), 2));
        final bayer = (((x & 1) * 2 + (y & 1) * 3 - 4 * (x & 1) * (y & 1)) / 4.0);
        if (env * life * 1.25 > bayer) {
          final mixT = (0.4 + dy * 3.0).clamp(0.0, 1.0);
          final col = mixT < 0.5
              ? Color.lerp(palette.leading, palette.crest, mixT * 2)!
              : Color.lerp(palette.crest, palette.trailing, (mixT - 0.5) * 2)!;
          paint.color = col.withValues(
            alpha: (env * life * (isDark ? 0.90 : 0.80) * intensity).clamp(0.0, 1.0),
          );
          canvas.drawRect(
            Rect.fromLTWH(x * cell, y * cell, cell - 1.0, cell - 1.0),
            paint,
          );
        }
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DitherScreenWipePainter oldDelegate) =>
      oldDelegate.program != program ||
      oldDelegate.palette != palette ||
      oldDelegate.isDark != isDark ||
      oldDelegate.intensity != intensity;
}
