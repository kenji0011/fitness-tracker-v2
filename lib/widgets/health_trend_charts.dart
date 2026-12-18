import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/health_trend_engine.dart';
import '../theme/app_colors.dart';

/// Refined Mi Fitness-style split baseline vs. recent trend comparison chart.
/// Features a softly recessed chart well, subtle recent-window tint, gradient
/// capsule bars (or ringed spline curve for continuous metrics), right-aligned
/// compact scale labels, and crisp stepped average comparison lines.
class TrendShiftComparisonChart extends StatelessWidget {
  final Color accentColor;
  final HighlightChartKind chartKind;
  final List<TrendDataPoint> baselinePoints;
  final List<TrendDataPoint> recentPoints;
  final double baselineAverage;
  final double recentAverage;
  final String baselineValueText;
  final String recentValueText;
  final String unit;
  final String baselineCaption;
  final String recentCaption;
  final double height;
  final bool autoScaleMin;

  const TrendShiftComparisonChart({
    super.key,
    required this.accentColor,
    required this.chartKind,
    required this.baselinePoints,
    required this.recentPoints,
    required this.baselineAverage,
    required this.recentAverage,
    required this.baselineValueText,
    required this.recentValueText,
    required this.unit,
    required this.baselineCaption,
    required this.recentCaption,
    this.height = 148,
    this.autoScaleMin = false,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final allPts = [...baselinePoints, ...recentPoints];
    final startLabel =
        allPts.isNotEmpty ? DateFormat('MMM d').format(allPts.first.date) : '';
    final splitLabel = recentPoints.isNotEmpty
        ? DateFormat('MMM d').format(recentPoints.first.date)
        : '';
    final endLabel =
        allPts.isNotEmpty ? DateFormat('MMM d').format(allPts.last.date) : '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Top split tabular averages (baseline neutral | recent accent)
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          baselineValueText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (unit.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Text(
                          unit,
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: c.isDark
                              ? Colors.white.withValues(alpha: 0.34)
                              : const Color(0xFFB5BAC6),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          baselineCaption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Flexible(
                        child: Text(
                          recentValueText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accentColor,
                            fontSize: 21,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.5,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      if (unit.isNotEmpty) ...[
                        const SizedBox(width: 4),
                        Text(
                          unit,
                          style: TextStyle(
                            color: accentColor.withValues(alpha: 0.85),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: accentColor,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          recentCaption,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),

        // Soft recessed chart well
        Container(
          padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
          decoration: BoxDecoration(
            color: c.searchBg.withValues(alpha: c.isDark ? 0.56 : 0.62),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              RepaintBoundary(
                child: SizedBox(
                  height: height,
                  width: double.infinity,
                  child: CustomPaint(
                    painter: _TrendShiftPainter(
                      accentColor: accentColor,
                      mutedBarColor: c.isDark
                          ? Colors.white.withValues(alpha: 0.28)
                          : const Color(0xFFBFC5D2),
                      gridColor: c.isDark
                          ? Colors.white.withValues(alpha: 0.08)
                          : Colors.black.withValues(alpha: 0.07),
                      labelColor: c.textTertiary,
                      dotCoreColor: c.card,
                      chartKind: chartKind,
                      baselineValues:
                          baselinePoints.map((p) => p.value).toList(),
                      recentValues: recentPoints.map((p) => p.value).toList(),
                      baselineAverage: baselineAverage,
                      recentAverage: recentAverage,
                      autoScaleMin: autoScaleMin,
                    ),
                  ),
                ),
              ),
              if (startLabel.isNotEmpty) ...[
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 32),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        startLabel,
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                      if (splitLabel.isNotEmpty &&
                          splitLabel != startLabel &&
                          splitLabel != endLabel)
                        Text(
                          splitLabel,
                          style: TextStyle(
                            color: accentColor.withValues(alpha: 0.85),
                            fontSize: 10.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      Text(
                        endLabel,
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _TrendShiftPainter extends CustomPainter {
  final Color accentColor;
  final Color mutedBarColor;
  final Color gridColor;
  final Color labelColor;
  final Color dotCoreColor;
  final HighlightChartKind chartKind;
  final List<double> baselineValues;
  final List<double> recentValues;
  final double baselineAverage;
  final double recentAverage;
  final bool autoScaleMin;

  const _TrendShiftPainter({
    required this.accentColor,
    required this.mutedBarColor,
    required this.gridColor,
    required this.labelColor,
    required this.dotCoreColor,
    required this.chartKind,
    required this.baselineValues,
    required this.recentValues,
    required this.baselineAverage,
    required this.recentAverage,
    required this.autoScaleMin,
  });

  String _compactTick(double v) {
    if (v >= 10000) return '${(v / 1000).toStringAsFixed(0)}k';
    if (v >= 1000) {
      final k = v / 1000;
      return k == k.roundToDouble() ? '${k.toInt()}k' : '${k.toStringAsFixed(1)}k';
    }
    if (autoScaleMin) return v.toStringAsFixed(1);
    return v.round().toString();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final all = [...baselineValues, ...recentValues];
    if (all.isEmpty) return;

    const topPad = 10.0;
    const bottomPad = 4.0;
    const yAxisW = 32.0;
    final plotW = math.max(20.0, size.width - yAxisW);
    final chartH = math.max(12.0, size.height - topPad - bottomPad);
    final plotRect = Rect.fromLTWH(0, topPad, plotW, chartH);

    double rawMin = all.reduce(math.min);
    double rawMax = all.reduce(math.max);
    rawMax = math.max(rawMax, math.max(baselineAverage, recentAverage));
    if (rawMax <= 0) rawMax = 1.0;

    final minY = autoScaleMin
        ? math.max(0.0, rawMin - (rawMax - rawMin) * 0.25 - 0.5)
        : 0.0;
    final maxY = rawMax + (rawMax - minY) * 0.16 + (autoScaleMin ? 0.5 : 0.0);
    final spanY = math.max(0.001, maxY - minY);

    double yFor(double v) {
      final norm = ((v - minY) / spanY).clamp(0.0, 1.0);
      return topPad + chartH * (1.0 - norm);
    }

    final totalCount = all.length;
    final baseCount = baselineValues.length;
    final stepX = totalCount > 1 ? plotW / totalCount : plotW;
    final splitX = baseCount > 0 ? baseCount * stepX : 0.0;

    // Soft highlight wash behind recent comparison window
    if (recentValues.isNotEmpty) {
      final recentBg = RRect.fromRectAndRadius(
        Rect.fromLTRB(splitX, topPad, plotW, topPad + chartH),
        const Radius.circular(8),
      );
      canvas.drawRRect(
        recentBg,
        Paint()..color = accentColor.withValues(alpha: 0.065),
      );
    }

    // Dotted horizontal gridlines + right scale ticks
    final guidePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.9;
    for (int i = 0; i < 3; i++) {
      final frac = i / 2.0;
      final y = topPad + chartH * (1.0 - frac);
      if (i == 0) {
        canvas.drawLine(Offset(0, y), Offset(plotW, y), guidePaint);
      } else {
        _drawDashedLine(canvas, Offset(0, y), Offset(plotW, y), guidePaint, 3, 4);
      }

      final tickVal = minY + frac * spanY;
      final tp = TextPainter(
        text: TextSpan(
          text: _compactTick(tickVal),
          style: TextStyle(
            color: labelColor,
            fontSize: 10,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: yAxisW - 4);
      tp.paint(
        canvas,
        Offset(
          plotW + 6,
          (y - tp.height / 2).clamp(0.0, size.height - tp.height),
        ),
      );
    }

    if (chartKind == HighlightChartKind.bar) {
      final barW = (stepX * 0.58).clamp(4.0, 14.0);
      for (int i = 0; i < totalCount; i++) {
        final v = all[i];
        if (v <= 0) continue;
        final isRecent = i >= baseCount;
        final cx = i * stepX + stepX / 2;
        final topY = yFor(v);
        final barRect = Rect.fromLTRB(
          cx - barW / 2,
          topY,
          cx + barW / 2,
          plotRect.bottom,
        );
        final rrect = RRect.fromRectAndCorners(
          barRect,
          topLeft: Radius.circular(barW / 2),
          topRight: Radius.circular(barW / 2),
          bottomLeft: const Radius.circular(2),
          bottomRight: const Radius.circular(2),
        );

        final Paint barPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: isRecent
                ? [accentColor, accentColor.withValues(alpha: 0.72)]
                : [mutedBarColor, mutedBarColor.withValues(alpha: 0.58)],
          ).createShader(barRect);
        canvas.drawRRect(rrect, barPaint);
      }
    } else {
      final pts = List<Offset>.generate(
        totalCount,
        (i) => Offset(i * stepX + stepX / 2, yFor(all[i])),
      );

      for (int i = 0; i < pts.length - 1; i++) {
        final isRecentSeg = i >= baseCount - 1 && i + 1 >= baseCount;
        final linePaint = Paint()
          ..color = isRecentSeg ? accentColor : mutedBarColor
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round;
        canvas.drawLine(pts[i], pts[i + 1], linePaint);
      }

      for (int i = 0; i < pts.length; i++) {
        final isRecent = i >= baseCount;
        final r = totalCount > 20 ? 3.0 : 4.0;
        final col = isRecent ? accentColor : mutedBarColor;
        canvas.drawCircle(pts[i], r, Paint()..color = col);
        canvas.drawCircle(pts[i], r * 0.45, Paint()..color = dotCoreColor);
      }
    }

    // Subtle vertical divider at split
    if (baseCount > 0 && recentValues.isNotEmpty) {
      _drawDashedLine(
        canvas,
        Offset(splitX, topPad),
        Offset(splitX, plotRect.bottom),
        Paint()
          ..color = accentColor.withValues(alpha: 0.35)
          ..strokeWidth = 1.1,
        3.5,
        3.5,
      );
    }

    // Stepped baseline vs recent average lines
    if (baseCount > 0 && baselineAverage > 0) {
      final yBase = yFor(baselineAverage);
      _drawDashedLine(
        canvas,
        Offset(0, yBase),
        Offset(math.max(0.0, splitX - 2), yBase),
        Paint()
          ..color = mutedBarColor
          ..strokeWidth = 1.8,
        4.5,
        3.5,
      );
    }
    if (recentValues.isNotEmpty && recentAverage > 0) {
      final yRec = yFor(recentAverage);
      final startX = baseCount > 0 ? splitX + 2 : 0.0;
      canvas.drawLine(
        Offset(startX, yRec),
        Offset(plotW, yRec),
        Paint()
          ..color = accentColor
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset start,
    Offset end,
    Paint paint, [
    double dash = 4.0,
    double gap = 3.5,
  ]) {
    final dx = end.dx - start.dx;
    final dy = end.dy - start.dy;
    final len = math.sqrt(dx * dx + dy * dy);
    if (len <= 0) return;
    final ux = dx / len;
    final uy = dy / len;
    double dist = 0;
    while (dist < len) {
      final next = math.min(dist + dash, len);
      canvas.drawLine(
        Offset(start.dx + ux * dist, start.dy + uy * dist),
        Offset(start.dx + ux * next, start.dy + uy * next),
        paint,
      );
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _TrendShiftPainter old) {
    return old.accentColor != accentColor ||
        old.mutedBarColor != mutedBarColor ||
        old.baselineAverage != baselineAverage ||
        old.recentAverage != recentAverage ||
        old.baselineValues.length != baselineValues.length ||
        old.recentValues.length != recentValues.length;
  }
}

/// Refined Highlights Summary vertical bar chart inside a recessed well with
/// gradient capsule bars, subtle dotted gridlines, and dashed average indicator.
class HighlightBaselineBarChart extends StatelessWidget {
  final Color accentColor;
  final List<TrendDataPoint> points;
  final double averageValue;
  final double height;

  const HighlightBaselineBarChart({
    super.key,
    required this.accentColor,
    required this.points,
    required this.averageValue,
    this.height = 104,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final firstLabel =
        points.isNotEmpty ? DateFormat('MMM d').format(points.first.date) : '';
    final lastLabel =
        points.isNotEmpty ? DateFormat('MMM d').format(points.last.date) : '';

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
      decoration: BoxDecoration(
        color: c.searchBg.withValues(alpha: c.isDark ? 0.56 : 0.62),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RepaintBoundary(
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: CustomPaint(
                painter: _HighlightBarPainter(
                  accentColor: accentColor,
                  gridColor: c.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.07),
                  labelColor: c.textTertiary,
                  values: points.map((p) => p.value).toList(),
                  averageValue: averageValue,
                ),
              ),
            ),
          ),
          if (firstLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 28),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    firstLabel,
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    lastLabel,
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HighlightBarPainter extends CustomPainter {
  final Color accentColor;
  final Color gridColor;
  final Color labelColor;
  final List<double> values;
  final double averageValue;

  const _HighlightBarPainter({
    required this.accentColor,
    required this.gridColor,
    required this.labelColor,
    required this.values,
    required this.averageValue,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const topPad = 8.0;
    const bottomPad = 3.0;
    const avgTagW = 28.0;
    final plotW = math.max(20.0, size.width - avgTagW);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);
    final maxV = math.max(
      1.0,
      math.max(values.reduce(math.max), averageValue) * 1.18,
    );

    double yFor(double v) =>
        topPad + chartH * (1.0 - (v / maxV).clamp(0.0, 1.0));

    // Subtle mid + base guide lines
    final basePaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.9;
    canvas.drawLine(
      Offset(0, topPad + chartH),
      Offset(plotW, topPad + chartH),
      basePaint,
    );
    double gx = 0;
    final midY = topPad + chartH * 0.5;
    while (gx < plotW) {
      canvas.drawLine(
        Offset(gx, midY),
        Offset(math.min(gx + 3, plotW), midY),
        basePaint,
      );
      gx += 7;
    }

    final n = values.length;
    final stepX = plotW / n;
    final barW = (stepX * 0.56).clamp(3.8, 12.0);

    for (int i = 0; i < n; i++) {
      final v = values[i];
      if (v <= 0) continue;
      final cx = i * stepX + stepX / 2;
      final topY = yFor(v);
      final rect = Rect.fromLTRB(
        cx - barW / 2,
        topY,
        cx + barW / 2,
        topPad + chartH,
      );
      final aboveAvg = averageValue <= 0 || v >= averageValue * 0.95;
      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: aboveAvg
              ? [accentColor, accentColor.withValues(alpha: 0.70)]
              : [
                  accentColor.withValues(alpha: 0.55),
                  accentColor.withValues(alpha: 0.30),
                ],
        ).createShader(rect);

      canvas.drawRRect(
        RRect.fromRectAndCorners(
          rect,
          topLeft: Radius.circular(barW / 2),
          topRight: Radius.circular(barW / 2),
          bottomLeft: const Radius.circular(1.5),
          bottomRight: const Radius.circular(1.5),
        ),
        paint,
      );
    }

    // Dotted average line + compact "Avg" tag
    if (averageValue > 0) {
      final yAvg = yFor(averageValue);
      final dashPaint = Paint()
        ..color = accentColor.withValues(alpha: 0.8)
        ..strokeWidth = 1.5;
      double x = 0;
      while (x < plotW) {
        canvas.drawLine(
          Offset(x, yAvg),
          Offset(math.min(x + 4, plotW), yAvg),
          dashPaint,
        );
        x += 7.5;
      }
      final tp = TextPainter(
        text: TextSpan(
          text: 'Avg',
          style: TextStyle(
            color: accentColor,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: avgTagW);
      tp.paint(
        canvas,
        Offset(
          plotW + 5,
          (yAvg - tp.height / 2).clamp(0.0, size.height - tp.height),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HighlightBarPainter old) {
    return old.accentColor != accentColor ||
        old.averageValue != averageValue ||
        old.values.length != values.length;
  }
}

/// Refined Highlights Summary smooth spline + ringed dot chart inside a recessed
/// well (used for continuous physiological metrics like Sleep & Weight).
class HighlightBaselineLineChart extends StatelessWidget {
  final Color accentColor;
  final List<TrendDataPoint> points;
  final double averageValue;
  final double height;
  final bool autoScaleMin;

  const HighlightBaselineLineChart({
    super.key,
    required this.accentColor,
    required this.points,
    required this.averageValue,
    this.height = 104,
    this.autoScaleMin = true,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final firstLabel =
        points.isNotEmpty ? DateFormat('MMM d').format(points.first.date) : '';
    final lastLabel =
        points.isNotEmpty ? DateFormat('MMM d').format(points.last.date) : '';

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 10, 10),
      decoration: BoxDecoration(
        color: c.searchBg.withValues(alpha: c.isDark ? 0.56 : 0.62),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RepaintBoundary(
            child: SizedBox(
              height: height,
              width: double.infinity,
              child: CustomPaint(
                painter: _HighlightLinePainter(
                  accentColor: accentColor,
                  gridColor: c.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.07),
                  dotCoreColor: c.card,
                  values: points.map((p) => p.value).toList(),
                  averageValue: averageValue,
                  autoScaleMin: autoScaleMin,
                ),
              ),
            ),
          ),
          if (firstLabel.isNotEmpty) ...[
            const SizedBox(height: 8),
            Padding(
              padding: const EdgeInsets.only(right: 28),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    firstLabel,
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    lastLabel,
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _HighlightLinePainter extends CustomPainter {
  final Color accentColor;
  final Color gridColor;
  final Color dotCoreColor;
  final List<double> values;
  final double averageValue;
  final bool autoScaleMin;

  const _HighlightLinePainter({
    required this.accentColor,
    required this.gridColor,
    required this.dotCoreColor,
    required this.values,
    required this.averageValue,
    required this.autoScaleMin,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const topPad = 10.0;
    const bottomPad = 6.0;
    const avgTagW = 28.0;
    final plotW = math.max(20.0, size.width - avgTagW);
    final chartH = math.max(10.0, size.height - topPad - bottomPad);

    final rawMin = values.reduce(math.min);
    final rawMax = math.max(values.reduce(math.max), averageValue);
    final minY = autoScaleMin
        ? math.max(0.0, rawMin - (rawMax - rawMin) * 0.25 - 0.5)
        : 0.0;
    final maxY = rawMax + (rawMax - minY) * 0.15 + 0.5;
    final spanY = math.max(0.001, maxY - minY);

    double yFor(double v) {
      final norm = ((v - minY) / spanY).clamp(0.0, 1.0);
      return topPad + chartH * (1.0 - norm);
    }

    canvas.drawLine(
      Offset(0, topPad + chartH),
      Offset(plotW, topPad + chartH),
      Paint()
        ..color = gridColor
        ..strokeWidth = 0.9,
    );

    final n = values.length;
    final pts = List<Offset>.generate(n, (i) {
      final x = n == 1 ? plotW / 2 : (i / (n - 1)) * plotW;
      return Offset(x, yFor(values[i]));
    });

    if (pts.length >= 2) {
      final linePath = Path()..moveTo(pts.first.dx, pts.first.dy);
      for (int i = 0; i < pts.length - 1; i++) {
        final p0 = pts[i];
        final p1 = pts[i + 1];
        final midX = (p0.dx + p1.dx) * 0.5;
        linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
      }

      final areaPath = Path.from(linePath)
        ..lineTo(pts.last.dx, topPad + chartH)
        ..lineTo(pts.first.dx, topPad + chartH)
        ..close();

      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accentColor.withValues(alpha: 0.22),
              accentColor.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(0, topPad, plotW, chartH)),
      );

      canvas.drawPath(
        linePath,
        Paint()
          ..color = accentColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    final dotR = n > 18 ? 2.8 : 3.8;
    for (final p in pts) {
      canvas.drawCircle(p, dotR, Paint()..color = accentColor);
      canvas.drawCircle(p, dotR * 0.48, Paint()..color = dotCoreColor);
    }

    if (averageValue > 0) {
      final yAvg = yFor(averageValue);
      final dashPaint = Paint()
        ..color = accentColor.withValues(alpha: 0.78)
        ..strokeWidth = 1.4;
      double x = 0;
      while (x < plotW) {
        canvas.drawLine(
          Offset(x, yAvg),
          Offset(math.min(x + 4, plotW), yAvg),
          dashPaint,
        );
        x += 7.5;
      }
      final tp = TextPainter(
        text: TextSpan(
          text: 'Avg',
          style: TextStyle(
            color: accentColor,
            fontSize: 10,
            fontWeight: FontWeight.w700,
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: avgTagW);
      tp.paint(
        canvas,
        Offset(
          plotW + 5,
          (yAvg - tp.height / 2).clamp(0.0, size.height - tp.height),
        ),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HighlightLinePainter old) {
    return old.accentColor != accentColor ||
        old.averageValue != averageValue ||
        old.values.length != values.length;
  }
}
