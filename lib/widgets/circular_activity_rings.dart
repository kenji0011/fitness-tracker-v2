import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';

/// Concentric circular activity rings matching the Tempo circular ring logo,
/// with crisp vertical pinstripe tracks, animated rounded progress arcs, and
/// 12-o'clock starting cap icons.
///
/// Uses pure geometric `PathFillType.evenOdd` ring-band clipping (no `saveLayer`
/// / `BlendMode.dstIn`), guaranteeing razor-sharp concentric circles on
/// Vulkan, Metal, OpenGL ES, Skia, and Web.
class CircularActivityRings extends StatefulWidget {
  final double caloriesProgress; // 0.0 .. 1.0+
  final double stepsProgress; // 0.0 .. 1.0+
  final double minutesProgress; // 0.0 .. 1.0+
  final double size;
  final int? highlightedRing; // 0 = calories, 1 = steps, 2 = minutes
  final ValueChanged<int>? onRingTap;
  final bool? darkModeOverride;
  final bool showPinstripes;
  final bool showCapIcons;

  const CircularActivityRings({
    super.key,
    required this.caloriesProgress,
    required this.stepsProgress,
    required this.minutesProgress,
    this.size = 252,
    this.highlightedRing,
    this.onRingTap,
    this.darkModeOverride,
    this.showPinstripes = true,
    this.showCapIcons = true,
  });

  @override
  State<CircularActivityRings> createState() => _CircularActivityRingsState();
}

class _CircularActivityRingsState extends State<CircularActivityRings>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late Animation<double> _calAnim;
  late Animation<double> _stepAnim;
  late Animation<double> _minAnim;

  double _prevCal = 0;
  double _prevStep = 0;
  double _prevMin = 0;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    _setupAnimations();
    _controller.forward();
  }

  void _setupAnimations() {
    final curve = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    _calAnim = Tween<double>(
      begin: _prevCal,
      end: widget.caloriesProgress.clamp(0.0, 1.0),
    ).animate(curve);
    _stepAnim = Tween<double>(
      begin: _prevStep,
      end: widget.stepsProgress.clamp(0.0, 1.0),
    ).animate(curve);
    _minAnim = Tween<double>(
      begin: _prevMin,
      end: widget.minutesProgress.clamp(0.0, 1.0),
    ).animate(curve);
  }

  @override
  void didUpdateWidget(covariant CircularActivityRings oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.caloriesProgress != widget.caloriesProgress ||
        oldWidget.stepsProgress != widget.stepsProgress ||
        oldWidget.minutesProgress != widget.minutesProgress) {
      _prevCal = _calAnim.value;
      _prevStep = _stepAnim.value;
      _prevMin = _minAnim.value;
      _setupAnimations();
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _handleTapDown(TapDownDetails details) {
    if (widget.onRingTap == null) return;
    final center = Offset(widget.size / 2, widget.size / 2);
    final dist = (details.localPosition - center).distance;
    final unit = widget.size / 252.0;
    final rOuterInnerEdge = 90.0 * unit;
    final rMidInnerEdge = 62.0 * unit;
    int ring;
    if (dist >= rOuterInnerEdge) {
      ring = 0;
    } else if (dist >= rMidInnerEdge) {
      ring = 1;
    } else {
      ring = 2;
    }
    HapticFeedback.selectionClick();
    widget.onRingTap!(ring);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isDark = widget.darkModeOverride ?? c.isDark;
    return GestureDetector(
      onTapDown: _handleTapDown,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            return CustomPaint(
              size: Size(widget.size, widget.size),
              painter: _CircularRingsPainter(
                calProgress: _calAnim.value,
                stepProgress: _stepAnim.value,
                minProgress: _minAnim.value,
                isDark: isDark,
                highlightedRing: widget.highlightedRing,
                showPinstripes: widget.showPinstripes,
                showCapIcons: widget.showCapIcons,
              ),
            );
          },
        ),
      ),
    );
  }
}

class _CircularRingsPainter extends CustomPainter {
  final double calProgress;
  final double stepProgress;
  final double minProgress;
  final bool isDark;
  final int? highlightedRing;
  final bool showPinstripes;
  final bool showCapIcons;

  static const Color calColor = Color(0xFFF36432); // Flame Orange
  static const Color stepColor = Color(0xFFA6EB3C); // Lime Green
  static const Color minColor = Color(0xFF56B7FF); // Sky Blue

  const _CircularRingsPainter({
    required this.calProgress,
    required this.stepProgress,
    required this.minProgress,
    required this.isDark,
    this.highlightedRing,
    this.showPinstripes = true,
    this.showCapIcons = true,
  });

  /// Builds an exact hollow annular circular band using `PathFillType.evenOdd`
  /// (outer circle minus inner circle — zero blend-mode artifacts on Impeller).
  Path _circularRingBand(
    Offset center,
    double centerRadius,
    double strokeWidth,
  ) {
    final outerR = centerRadius + strokeWidth / 2;
    final innerR = (centerRadius - strokeWidth / 2).clamp(2.0, outerR - 1.0);
    return Path()
      ..fillType = PathFillType.evenOdd
      ..addOval(Rect.fromCircle(center: center, radius: outerR))
      ..addOval(Rect.fromCircle(center: center, radius: innerR));
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final unit = size.width / 252.0;

    // Balanced concentric circular ring proportions matching the Tempo logo
    final stroke = 22.0 * unit;
    final gap = 6.0 * unit;

    final rOuter = 104.0 * unit;
    final rMid = rOuter - stroke - gap; // 76.0
    final rInner = rMid - stroke - gap; // 48.0 (clean hollow center)

    final rings = [
      (
        radius: rOuter,
        progress: calProgress,
        color: calColor,
        icon: CupertinoIcons.flame_fill,
        index: 0,
      ),
      (
        radius: rMid,
        progress: stepProgress,
        color: stepColor,
        icon: Icons.directions_walk_rounded,
        index: 1,
      ),
      (
        radius: rInner,
        progress: minProgress,
        color: minColor,
        icon: CupertinoIcons.clock_fill,
        index: 2,
      ),
    ];

    const startAngle = -math.pi / 2; // 12 o'clock

    for (final ring in rings) {
      final isHighlighted =
          highlightedRing == null || highlightedRing == ring.index;
      final dimFactor = isHighlighted ? 1.0 : 0.42;

      final bandClip = _circularRingBand(center, ring.radius, stroke);

      // 1. Subtle tinted base track behind pinstripes
      final trackBasePaint = Paint()
        ..color = ring.color.withValues(
          alpha: (showPinstripes ? 0.08 : (isDark ? 0.24 : 0.18)) * dimFactor,
        )
        ..style = PaintingStyle.fill;
      canvas.drawPath(bandClip, trackBasePaint);

      // 2. Crisp vertical pinstripes cleanly clipped to the circular band
      if (showPinstripes) {
        canvas.save();
        canvas.clipPath(bandClip);
        final stripePaint = Paint()
          ..color = ring.color.withValues(
            alpha: (isDark ? 0.36 : 0.28) * dimFactor,
          )
          ..strokeWidth = 1.65 * unit
          ..style = PaintingStyle.stroke;

        final spacing = 5.0 * unit;
        for (double x = 0; x <= size.width; x += spacing) {
          canvas.drawLine(Offset(x, 0), Offset(x, size.height), stripePaint);
        }
        canvas.restore();
      }

      // 3. Vibrant filled progress arc starting at 12 o'clock clockwise
      final startPos = Offset(center.dx, center.dy - ring.radius);
      final clampedProg = ring.progress.clamp(0.0, 1.0);
      final activeColor = ring.color.withValues(alpha: dimFactor);

      if (clampedProg > 0.005) {
        final rect = Rect.fromCircle(center: center, radius: ring.radius);
        final sweepAngle = (math.pi * 2 * clampedProg).clamp(0.02, math.pi * 2);

        final glowPaint = Paint()
          ..color = activeColor.withValues(alpha: isDark ? 0.24 : 0.16)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke + 3.5 * unit
          ..strokeCap = StrokeCap.round
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4.5);
        canvas.drawArc(rect, startAngle, sweepAngle, false, glowPaint);

        final activePaint = Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(rect, startAngle, sweepAngle, false, activePaint);
      } else {
        // Zero progress: neat circular starting cap dot for the icon
        canvas.drawCircle(
          startPos,
          stroke * 0.5,
          Paint()
            ..color = activeColor
            ..style = PaintingStyle.fill,
        );
      }

      // 4. Starting cap icon seated right at 12 o'clock
      if (showCapIcons) {
        final useDarkInk = isDark || activeColor.computeLuminance() > 0.42;
        _drawCapIcon(
          canvas: canvas,
          center: startPos,
          icon: ring.icon,
          iconSize: stroke * 0.54,
          color: useDarkInk ? const Color(0xFF121214) : Colors.white,
        );
      }
    }
  }

  void _drawCapIcon({
    required Canvas canvas,
    required Offset center,
    required IconData icon,
    required double iconSize,
    required Color color,
  }) {
    final tp = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: iconSize,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
    )..layout();

    tp.paint(
      canvas,
      Offset(center.dx - tp.width / 2, center.dy - tp.height / 2),
    );
  }

  @override
  bool shouldRepaint(covariant _CircularRingsPainter oldDelegate) =>
      oldDelegate.calProgress != calProgress ||
      oldDelegate.stepProgress != stepProgress ||
      oldDelegate.minProgress != minProgress ||
      oldDelegate.isDark != isDark ||
      oldDelegate.highlightedRing != highlightedRing ||
      oldDelegate.showPinstripes != showPinstripes ||
      oldDelegate.showCapIcons != showCapIcons;
}

/// Ultra-lightweight concentric circular ring glyph for weekly strips
/// and monthly calendar grids (zero ticker overhead, crisp at 24-44px).
class MiniCircularActivityRings extends StatelessWidget {
  final double caloriesProgress;
  final double stepsProgress;
  final double minutesProgress;
  final double size;
  final bool? darkModeOverride;
  final bool muted;

  const MiniCircularActivityRings({
    super.key,
    required this.caloriesProgress,
    required this.stepsProgress,
    required this.minutesProgress,
    this.size = 30,
    this.darkModeOverride,
    this.muted = false,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = darkModeOverride ?? AppColors.of(context).isDark;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        size: Size.square(size),
        painter: _MiniCircularRingsPainter(
          calProgress: caloriesProgress.clamp(0.0, 1.0),
          stepProgress: stepsProgress.clamp(0.0, 1.0),
          minProgress: minutesProgress.clamp(0.0, 1.0),
          isDark: isDark,
          muted: muted,
        ),
      ),
    );
  }
}

class _MiniCircularRingsPainter extends CustomPainter {
  final double calProgress;
  final double stepProgress;
  final double minProgress;
  final bool isDark;
  final bool muted;

  const _MiniCircularRingsPainter({
    required this.calProgress,
    required this.stepProgress,
    required this.minProgress,
    required this.isDark,
    required this.muted,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final stroke = size.width * 0.11;
    final gap = size.width * 0.035;

    final rOuter = size.width * 0.42;
    final rMid = rOuter - stroke - gap;
    final rInner = (rMid - stroke - gap).clamp(2.5, rMid - 1.0);

    final rings = [
      (radius: rOuter, progress: calProgress, color: _CircularRingsPainter.calColor),
      (radius: rMid, progress: stepProgress, color: _CircularRingsPainter.stepColor),
      (radius: rInner, progress: minProgress, color: _CircularRingsPainter.minColor),
    ];

    const startAngle = -math.pi / 2;

    for (final ring in rings) {
      final rect = Rect.fromCircle(center: center, radius: ring.radius);
      final trackPaint = Paint()
        ..color = ring.color.withValues(
          alpha: muted ? 0.12 : (isDark ? 0.24 : 0.20),
        )
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke;
      canvas.drawCircle(center, ring.radius, trackPaint);

      if (ring.progress > 0.02) {
        final sweepAngle =
            (math.pi * 2 * ring.progress).clamp(0.08, math.pi * 2);
        final activePaint = Paint()
          ..color = ring.color.withValues(alpha: muted ? 0.35 : 1.0)
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round;
        canvas.drawArc(rect, startAngle, sweepAngle, false, activePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniCircularRingsPainter oldDelegate) =>
      oldDelegate.calProgress != calProgress ||
      oldDelegate.stepProgress != stepProgress ||
      oldDelegate.minProgress != minProgress ||
      oldDelegate.isDark != isDark ||
      oldDelegate.muted != muted;
}
