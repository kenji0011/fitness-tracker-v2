import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import '../theme/app_typography.dart';

/// Restrained uppercase tracked section eyebrow (optional numeric index such as
/// `01 — OVERVIEW` and optional trailing widget) inspired by quiet editorial
/// minimalism while staying native to Tempo's iOS 27 / HyperOS 3 layout grid.
class TempoSectionEyebrow extends StatelessWidget {
  final String label;
  final String? indexPrefix;
  final Widget? trailing;
  final EdgeInsetsGeometry padding;

  const TempoSectionEyebrow({
    super.key,
    required this.label,
    this.indexPrefix,
    this.trailing,
    this.padding = const EdgeInsets.fromLTRB(4, 0, 4, 8),
  });

  @override
  Widget build(BuildContext context) {
    final t = TempoTypography.of(context);
    final text = indexPrefix != null
        ? '${indexPrefix!.toUpperCase()} — ${label.toUpperCase()}'
        : label.toUpperCase();

    return Padding(
      padding: padding,
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: t.microLabel,
            ),
          ),
          if (trailing != null) ...[
            const SizedBox(width: 8),
            trailing!,
          ],
        ],
      ),
    );
  }
}

/// Single stat cell for [TempoHairlineStatGrid].
class TempoStatCell {
  final String label;
  final String value;
  final String? unit;
  final Color? valueColor;

  const TempoStatCell({
    required this.label,
    required this.value,
    this.unit,
    this.valueColor,
  });
}

/// Hairline-divided 2- or 3-column stat strip ("the dividers are the design").
///
/// Replaces nested grey boxes inside cards with crisp `1px` `c.divider` rules,
/// uppercase tracked micro-labels, and tabular values.
class TempoHairlineStatGrid extends StatelessWidget {
  final List<TempoStatCell> cells;
  final bool showTopHairline;
  final bool showBottomHairline;
  final EdgeInsetsGeometry cellPadding;

  const TempoHairlineStatGrid({
    super.key,
    required this.cells,
    this.showTopHairline = true,
    this.showBottomHairline = true,
    this.cellPadding = const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
  });

  @override
  Widget build(BuildContext context) {
    if (cells.isEmpty) return const SizedBox.shrink();
    final c = AppColors.of(context);
    final t = TempoTypography(c);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showTopHairline) Divider(height: 1, thickness: 0.8, color: c.divider),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (int i = 0; i < cells.length; i++) ...[
                if (i > 0)
                  VerticalDivider(
                    width: 1,
                    thickness: 0.8,
                    indent: 8,
                    endIndent: 8,
                    color: c.divider,
                  ),
                Expanded(
                  child: Padding(
                    padding: cellPadding,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                cells[i].value,
                                style: t.statValue.copyWith(
                                  color: cells[i].valueColor ?? c.textPrimary,
                                ),
                              ),
                              if (cells[i].unit != null &&
                                  cells[i].unit!.isNotEmpty) ...[
                                const SizedBox(width: 3),
                                Text(
                                  cells[i].unit!,
                                  style: t.metricUnit.copyWith(fontSize: 12),
                                ),
                              ],
                            ],
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          cells[i].label.toUpperCase(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: t.microLabel.copyWith(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
        if (showBottomHairline)
          Divider(height: 1, thickness: 0.8, color: c.divider),
      ],
    );
  }
}

/// High-contrast inverted monochrome chip (`c.textPrimary` fill + `c.card` ink)
/// for quiet editorial emphasis that never competes with Tempo Orange CTAs.
class TempoInvertedPill extends StatelessWidget {
  final String label;
  final IconData? icon;
  final EdgeInsetsGeometry padding;

  const TempoInvertedPill({
    super.key,
    required this.label,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final t = TempoTypography(c);

    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: c.textPrimary,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: 13, color: c.card),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.invertedChip,
          ),
        ],
      ),
    );
  }
}

/// Ultra-subtle radial-masked halftone dot field ("seasoning, not wallpaper").
/// Place behind at most 1 focal hero per screen (e.g., Summary Activity Rings
/// or Journey/Workout Hero Deck). Zero `saveLayer` overhead on Impeller.
class TempoSubtleHalftoneOverlay extends StatelessWidget {
  final double cellSize;
  final double dotRadius;
  final double opacity;
  final Alignment center;
  final Color? color;
  final bool elliptical;
  final double radiusFactor;
  final Color? ambientGlowColor;
  final double ambientGlowAlpha;

  const TempoSubtleHalftoneOverlay({
    super.key,
    this.cellSize = 9.0,
    this.dotRadius = 1.0,
    this.opacity = 1.0,
    this.center = Alignment.center,
    this.color,
    this.elliptical = false,
    this.radiusFactor = 0.56,
    this.ambientGlowColor,
    this.ambientGlowAlpha = 0.0,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _HalftoneFieldPainter(
            isDark: c.isDark,
            cellSize: cellSize,
            dotRadius: dotRadius,
            opacity: opacity,
            center: center,
            color: color,
            elliptical: elliptical,
            radiusFactor: radiusFactor,
            ambientGlowColor: ambientGlowColor,
            ambientGlowAlpha: ambientGlowAlpha,
          ),
        ),
      ),
    );
  }
}

class _HalftoneFieldPainter extends CustomPainter {
  final bool isDark;
  final double cellSize;
  final double dotRadius;
  final double opacity;
  final Alignment center;
  final Color? color;
  final bool elliptical;
  final double radiusFactor;
  final Color? ambientGlowColor;
  final double ambientGlowAlpha;

  const _HalftoneFieldPainter({
    required this.isDark,
    required this.cellSize,
    required this.dotRadius,
    required this.opacity,
    required this.center,
    required this.color,
    required this.elliptical,
    required this.radiusFactor,
    required this.ambientGlowColor,
    required this.ambientGlowAlpha,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || opacity <= 0.005) return;
    final origin = center.alongSize(size);
    final rx = elliptical
        ? size.width * radiusFactor
        : math.min(size.width, size.height) * radiusFactor;
    final ry = elliptical
        ? size.height * radiusFactor
        : math.min(size.width, size.height) * radiusFactor;
    if (rx <= 1 || ry <= 1) return;

    // Optional whisper-soft radial ambient glow behind the dot matrix
    if (ambientGlowColor != null && ambientGlowAlpha > 0.002) {
      final glowRadius = math.max(rx, ry) * 0.92;
      final glowRect = Rect.fromCircle(center: origin, radius: glowRadius);
      final glowPaint = Paint()
        ..shader = RadialGradient(
          colors: [
            ambientGlowColor!.withValues(
              alpha: ambientGlowAlpha * opacity.clamp(0.0, 1.0),
            ),
            ambientGlowColor!.withValues(
              alpha: ambientGlowAlpha * 0.36 * opacity.clamp(0.0, 1.0),
            ),
            ambientGlowColor!.withValues(alpha: 0.0),
          ],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(glowRect);
      canvas.drawRect(Offset.zero & size, glowPaint);
    }

    final baseColor =
        color ?? (isDark ? const Color(0xFFFFFFFF) : const Color(0xFF1C1C1E));
    final peakAlpha = (isDark ? 0.14 : 0.10) * opacity.clamp(0.0, 1.0);
    final paint = Paint()..isAntiAlias = true;

    final startX = (origin.dx - rx).clamp(0.0, size.width);
    final endX = (origin.dx + rx).clamp(0.0, size.width);
    final startY = (origin.dy - ry).clamp(0.0, size.height);
    final endY = (origin.dy + ry).clamp(0.0, size.height);

    final firstCol = (startX / cellSize).floor();
    final lastCol = (endX / cellSize).ceil();
    final firstRow = (startY / cellSize).floor();
    final lastRow = (endY / cellSize).ceil();

    final invRx = 1.0 / rx;
    final invRy = 1.0 / ry;

    for (int row = firstRow; row <= lastRow; row++) {
      final y = row * cellSize + cellSize * 0.5;
      final ny = (y - origin.dy) * invRy;
      final ny2 = ny * ny;
      if (ny2 >= 1.0) continue;
      for (int col = firstCol; col <= lastCol; col++) {
        final x = col * cellSize + cellSize * 0.5;
        final nx = (x - origin.dx) * invRx;
        final distSq = nx * nx + ny2;
        if (distSq >= 1.0) continue;
        // Smooth radial/elliptical falloff so dots dissolve into the canvas edge
        final t = 1.0 - math.sqrt(distSq);
        final alpha = peakAlpha * t * t;
        if (alpha < 0.008) continue;
        paint.color = baseColor.withValues(alpha: alpha);
        canvas.drawCircle(Offset(x, y), dotRadius, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _HalftoneFieldPainter oldDelegate) =>
      oldDelegate.isDark != isDark ||
      oldDelegate.cellSize != cellSize ||
      oldDelegate.dotRadius != dotRadius ||
      oldDelegate.opacity != opacity ||
      oldDelegate.center != center ||
      oldDelegate.color != color ||
      oldDelegate.elliptical != elliptical ||
      oldDelegate.radiusFactor != radiusFactor ||
      oldDelegate.ambientGlowColor != ambientGlowColor ||
      oldDelegate.ambientGlowAlpha != ambientGlowAlpha;
}

/// Restrained 1-directional fade-up settle (`+10dp → 0`, no bounce), honoring
/// `MediaQuery.disableAnimationsOf(context)` so screens render complete when still.
class TempoEntranceFadeUp extends StatefulWidget {
  final Widget child;
  final int staggerIndex;
  final Duration duration;

  const TempoEntranceFadeUp({
    super.key,
    required this.child,
    this.staggerIndex = 0,
    this.duration = const Duration(milliseconds: 300),
  });

  @override
  State<TempoEntranceFadeUp> createState() => _TempoEntranceFadeUpState();
}

class _TempoEntranceFadeUpState extends State<TempoEntranceFadeUp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    final curved = CurvedAnimation(
      parent: _controller,
      curve: const Cubic(0.16, 1.0, 0.3, 1.0),
    );
    _opacity = curved;
    _slide = Tween<Offset>(
      begin: const Offset(0, 0.03),
      end: Offset.zero,
    ).animate(curved);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1.0;
      return;
    }
    final delayMs = (widget.staggerIndex * 45).clamp(0, 180);
    if (delayMs == 0) {
      _controller.forward();
    } else {
      Future<void>.delayed(Duration(milliseconds: delayMs), () {
        if (mounted) _controller.forward();
      });
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) {
      return widget.child;
    }
    return FadeTransition(
      opacity: _opacity,
      child: SlideTransition(
        position: _slide,
        child: widget.child,
      ),
    );
  }
}
