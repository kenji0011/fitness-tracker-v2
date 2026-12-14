import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_colors.dart';
import 'liquid_glass_surface.dart';

abstract final class NutritionColors {
  static const Color protein = Color(0xFFFF6A24);
  static const Color carbs = Color(0xFF38BDF8);
  static const Color fat = Color(0xFFF59E0B);
  static const Color fasting = Color(0xFF6B63F6);
  static const Color goalHit = Color(0xFF34C759);
}

/// Concentric 3-ring macro gauge (Protein / Carbs / Fat) for the 7-day
/// nutrition calendar strip and compact previews. Pure Impeller CustomPainter.
class MiniMacroRings extends StatelessWidget {
  final double proteinProgress;
  final double carbsProgress;
  final double fatProgress;
  final double size;

  const MiniMacroRings({
    super.key,
    required this.proteinProgress,
    required this.carbsProgress,
    required this.fatProgress,
    this.size = 34,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _MiniMacroRingsPainter(
          protein: proteinProgress.clamp(0.0, 1.0),
          carbs: carbsProgress.clamp(0.0, 1.0),
          fat: fatProgress.clamp(0.0, 1.0),
          isDark: c.isDark,
        ),
      ),
    );
  }
}

class _MiniMacroRingsPainter extends CustomPainter {
  final double protein;
  final double carbs;
  final double fat;
  final bool isDark;

  const _MiniMacroRingsPainter({
    required this.protein,
    required this.carbs,
    required this.fat,
    required this.isDark,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final maxR = math.min(size.width, size.height) / 2.0;
    final stroke = (maxR * 0.19).clamp(2.0, 4.2);
    final gap = stroke * 1.38;

    final rings = [
      (maxR - stroke * 0.6, protein, NutritionColors.protein),
      (maxR - stroke * 0.6 - gap, carbs, NutritionColors.carbs),
      (maxR - stroke * 0.6 - gap * 2, fat, NutritionColors.fat),
    ];

    for (final (radius, frac, color) in rings) {
      if (radius <= 1.5) continue;
      final trackPaint = Paint()
        ..color = color.withValues(alpha: isDark ? 0.22 : 0.16)
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round;
      canvas.drawCircle(center, radius, trackPaint);

      if (frac > 0.01) {
        final arcPaint = Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round;
        final rect = Rect.fromCircle(center: center, radius: radius);
        canvas.drawArc(
          rect,
          -math.pi / 2,
          math.pi * 2 * frac.clamp(0.02, 1.0),
          false,
          arcPaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _MiniMacroRingsPainter oldDelegate) =>
      oldDelegate.protein != protein ||
      oldDelegate.carbs != carbs ||
      oldDelegate.fat != fat ||
      oldDelegate.isDark != isDark;
}

/// Sleek 28-bar vertical tick meter for daily calorie adherence.
class CalorieTickMeter extends StatelessWidget {
  final double progress;
  final Color activeColor;
  final double height;
  final int tickCount;

  const CalorieTickMeter({
    super.key,
    required this.progress,
    required this.activeColor,
    this.height = 30,
    this.tickCount = 28,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _CalorieTickMeterPainter(
          progress: progress.clamp(0.0, 1.0),
          activeColor: activeColor,
          inactiveColor: c.isDark
              ? Colors.white.withValues(alpha: 0.11)
              : Colors.black.withValues(alpha: 0.08),
          tickCount: tickCount,
        ),
      ),
    );
  }
}

class _CalorieTickMeterPainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color inactiveColor;
  final int tickCount;

  const _CalorieTickMeterPainter({
    required this.progress,
    required this.activeColor,
    required this.inactiveColor,
    required this.tickCount,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (tickCount <= 0 || size.width <= 0) return;
    final step = size.width / tickCount;
    final barW = (step * 0.44).clamp(2.2, 5.0);
    final filledCount = (progress * tickCount).round().clamp(0, tickCount);
    final activePaint = Paint()..color = activeColor;
    final inactivePaint = Paint()..color = inactiveColor;

    for (int i = 0; i < tickCount; i++) {
      final isActive = i < filledCount;
      final isMajor = i % 7 == 0 || i == tickCount - 1;
      final hFactor = isMajor ? 1.0 : 0.78;
      final barH = size.height * hFactor;
      final left = i * step + (step - barW) / 2.0;
      final top = size.height - barH;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(left, top, barW, barH),
          Radius.circular(barW / 2),
        ),
        isActive ? activePaint : inactivePaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CalorieTickMeterPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

/// Semicircular 0–100 Nutrition Score gauge matching Phase 1's Strength Score.
class NutritionScoreGauge extends StatelessWidget {
  final int score;
  final String label;

  const NutritionScoreGauge({
    super.key,
    required this.score,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final color = score >= 80
        ? NutritionColors.goalHit
        : (score >= 45 ? c.accent : c.textTertiary);

    return SizedBox(
      width: 110,
      height: 68,
      child: Stack(
        alignment: Alignment.bottomCenter,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _SemiArcGaugePainter(
                progress: (score / 100.0).clamp(0.0, 1.0),
                activeColor: color,
                trackColor: c.isDark
                    ? Colors.white.withValues(alpha: 0.12)
                    : Colors.black.withValues(alpha: 0.08),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '$score',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.6,
                    height: 1.0,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SemiArcGaugePainter extends CustomPainter {
  final double progress;
  final Color activeColor;
  final Color trackColor;

  const _SemiArcGaugePainter({
    required this.progress,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = 8.0;
    final radius = math.min(size.width / 2.0, size.height) - stroke * 0.8;
    if (radius <= 4) return;
    final center = Offset(size.width / 2.0, size.height - stroke * 0.5);
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round,
    );

    if (progress > 0.01) {
      canvas.drawArc(
        rect,
        math.pi,
        math.pi * progress,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SemiArcGaugePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}

/// Individual macro Bento card (Protein / Carbs / Fat) with circular ring.
class MacroRingBentoCard extends StatelessWidget {
  final String label;
  final double grams;
  final int targetGrams;
  final Color color;

  const MacroRingBentoCard({
    super.key,
    required this.label,
    required this.grams,
    required this.targetGrams,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final safeTarget = math.max(1, targetGrams);
    final progress = (grams / safeTarget).clamp(0.0, 1.0);
    final diff = targetGrams - grams.round();
    final statusText = diff >= 0 ? '${diff}g left' : '${diff.abs()}g over';

    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        children: [
          SizedBox(
            width: 56,
            height: 56,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Positioned.fill(
                  child: CustomPaint(
                    painter: _SingleRingPainter(
                      progress: progress,
                      color: color,
                      trackColor: color.withValues(
                        alpha: c.isDark ? 0.20 : 0.14,
                      ),
                      strokeWidth: 5.5,
                    ),
                  ),
                ),
                Text(
                  '${grams.round()}g',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            label,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            statusText,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: diff < 0 ? c.moveRed : c.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SingleRingPainter extends CustomPainter {
  final double progress;
  final Color color;
  final Color trackColor;
  final double strokeWidth;

  const _SingleRingPainter({
    required this.progress,
    required this.color,
    required this.trackColor,
    required this.strokeWidth,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (math.min(size.width, size.height) - strokeWidth) / 2.0;
    if (radius <= 2) return;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    if (progress > 0.005) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        math.pi * 2 * progress.clamp(0.015, 1.0),
        false,
        Paint()
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SingleRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.color != color ||
      oldDelegate.trackColor != trackColor;
}

/// Compact 3-bar macro progress visualizer for the Summary dashboard tile.
class SummaryMacroBarCluster extends StatelessWidget {
  final double proteinProgress;
  final double carbsProgress;
  final double fatProgress;
  final int proteinG;
  final int carbsG;
  final int fatG;

  const SummaryMacroBarCluster({
    super.key,
    required this.proteinProgress,
    required this.carbsProgress,
    required this.fatProgress,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _barRow('P', proteinProgress, proteinG, NutritionColors.protein, c),
        const SizedBox(height: 5),
        _barRow('C', carbsProgress, carbsG, NutritionColors.carbs, c),
        const SizedBox(height: 5),
        _barRow('F', fatProgress, fatG, NutritionColors.fat, c),
      ],
    );
  }

  Widget _barRow(
    String code,
    double frac,
    int grams,
    Color color,
    AppColors c,
  ) {
    return Row(
      children: [
        SizedBox(
          width: 13,
          child: Text(
            code,
            style: TextStyle(
              color: color,
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        const SizedBox(width: 5),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 5.5,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: color.withValues(alpha: c.isDark ? 0.20 : 0.14),
                  ),
                  FractionallySizedBox(
                    alignment: Alignment.centerLeft,
                    widthFactor: frac.clamp(0.0, 1.0),
                    child: ColoredBox(color: color),
                  ),
                ],
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 30,
          child: Text(
            '${grams}g',
            textAlign: TextAlign.right,
            style: TextStyle(
              color: c.textTertiary,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}

/// Panoramic 240° open horseshoe arc gauge for Intermittent Fasting.
/// Displays live tabular elapsed/target timer, metabolic phase badge, and
/// subtle perimeter stage ticks (0h · 4h · 12h · 16h · Target).
class FastingArcGauge extends StatelessWidget {
  final double progress;
  final bool isActive;
  final bool goalReached;
  final String timeLabel;
  final String stageLabel;
  final int targetHours;

  const FastingArcGauge({
    super.key,
    required this.progress,
    required this.isActive,
    required this.goalReached,
    required this.timeLabel,
    required this.stageLabel,
    required this.targetHours,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final activeColor = goalReached
        ? (c.isDark ? NutritionColors.goalHit : const Color(0xFF1F9D4A))
        : (isActive ? NutritionColors.fasting : c.textTertiary);

    return SizedBox(
      width: 224,
      height: 162,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: CustomPaint(
              painter: _FastingArcGaugePainter(
                progress: progress.clamp(0.0, 1.0),
                isActive: isActive,
                activeColor: activeColor,
                trackColor: c.isDark
                    ? Colors.white.withValues(alpha: 0.09)
                    : Colors.black.withValues(alpha: 0.065),
                tickColor: c.isDark
                    ? Colors.white.withValues(alpha: 0.22)
                    : Colors.black.withValues(alpha: 0.16),
                targetHours: targetHours,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 26),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  timeLabel,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.9,
                    height: 1.05,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: isActive
                        ? activeColor.withValues(alpha: c.isDark ? 0.20 : 0.12)
                        : c.searchBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    stageLabel,
                    style: TextStyle(
                      color: isActive ? activeColor : c.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _FastingArcGaugePainter extends CustomPainter {
  final double progress;
  final bool isActive;
  final Color activeColor;
  final Color trackColor;
  final Color tickColor;
  final int targetHours;

  const _FastingArcGaugePainter({
    required this.progress,
    required this.isActive,
    required this.activeColor,
    required this.trackColor,
    required this.tickColor,
    required this.targetHours,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 240° sweep centered upward: starts at 150° (5π/6), sweeps +240° (4π/3)
    const startAngle = math.pi * 5 / 6;
    const sweepAngle = math.pi * 4 / 3;
    const strokeWidth = 11.0;

    final radius = math.min(size.width * 0.44, size.height * 0.60);
    final center = Offset(size.width * 0.5, size.height * 0.62);
    final rect = Rect.fromCircle(center: center, radius: radius);

    // Outer subtle milestone ticks (0h, 4h, 12h, 16h, target)
    final milestoneFracs = <double>[
      0.0,
      (4.0 / targetHours).clamp(0.0, 1.0),
      (12.0 / targetHours).clamp(0.0, 1.0),
      if (targetHours > 16) (16.0 / targetHours).clamp(0.0, 1.0),
      1.0,
    ];
    final tickPaint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.6;
    for (final f in milestoneFracs) {
      final angle = startAngle + sweepAngle * f;
      final hit = isActive && progress >= f - 0.005;
      tickPaint.color = hit ? activeColor : tickColor;
      final p1 = Offset(
        center.dx + math.cos(angle) * (radius + strokeWidth * 0.5 + 4),
        center.dy + math.sin(angle) * (radius + strokeWidth * 0.5 + 4),
      );
      final p2 = Offset(
        center.dx + math.cos(angle) * (radius + strokeWidth * 0.5 + 8.5),
        center.dy + math.sin(angle) * (radius + strokeWidth * 0.5 + 8.5),
      );
      canvas.drawLine(p1, p2, tickPaint);
    }

    // Background track
    canvas.drawArc(
      rect,
      startAngle,
      sweepAngle,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );

    // Active progress arc + glowing tip dot
    if (isActive && progress > 0.004) {
      final activeSweep = sweepAngle * progress.clamp(0.02, 1.0);
      canvas.drawArc(
        rect,
        startAngle,
        activeSweep,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );

      final tipAngle = startAngle + activeSweep;
      final tip = Offset(
        center.dx + math.cos(tipAngle) * radius,
        center.dy + math.sin(tipAngle) * radius,
      );
      canvas.drawCircle(
        tip,
        3.2,
        Paint()..color = Colors.white.withValues(alpha: 0.92),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _FastingArcGaugePainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.isActive != isActive ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.targetHours != targetHours;
}
