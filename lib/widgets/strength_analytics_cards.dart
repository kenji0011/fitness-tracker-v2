import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/muscle_recovery_service.dart';
import '../services/weight_unit_helper.dart';
import '../theme/app_colors.dart';
import 'liquid_glass_surface.dart';

/// Kabi-inspired Weekly Volume card featuring a crisp 7x6 pixel-matrix bar
/// chart and week-over-week volume delta, styled natively in Tempo Liquid Glass.
class WeeklyVolumeMatrixCard extends StatelessWidget {
  final StrengthAnalyticsSnapshot analytics;
  final String weightUnit;

  const WeeklyVolumeMatrixCard({
    super.key,
    required this.analytics,
    required this.weightUnit,
  });

  String _formatVolume(double kg) {
    final display = WeightUnitHelper.toDisplay(kg, weightUnit);
    return '${NumberFormat('#,##0').format(display.round())} $weightUnit';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final delta = analytics.weekDeltaKg;
    final hasPrev = analytics.previousWeekVolumeKg > 0;
    final deltaDisplay = WeightUnitHelper.toDisplay(delta.abs(), weightUnit);
    final deltaText = !hasPrev
        ? (analytics.weeklySessionCount == 1
            ? '1 session'
            : '${analytics.weeklySessionCount} sessions')
        : '${delta >= 0 ? '+' : '-'}${NumberFormat('#,##0').format(deltaDisplay.round())} $weightUnit vs last wk';
    const volumeGreen = Color(0xFF8FE032);

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Weekly Volume',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _formatVolume(analytics.weeklyVolumeKg),
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.8,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 5,
                ),
                decoration: BoxDecoration(
                  color: c.searchBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  deltaText,
                  style: TextStyle(
                    color: (!hasPrev && analytics.weeklySessionCount == 0)
                        ? c.textSecondary
                        : (delta >= 0 || !hasPrev
                            ? (c.isDark
                                ? const Color(0xFF34C759)
                                : const Color(0xFF17803D))
                            : (c.isDark
                                ? c.accent
                                : const Color(0xFFC2410C))),
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 7x6 Pixel-Matrix Bar Chart
          SizedBox(
            height: 88,
            width: double.infinity,
            child: CustomPaint(
              painter: _PixelMatrixBarPainter(
                values: analytics.dailyVolumeKg,
                activeColor: c.isDark ? volumeGreen : const Color(0xFF4CD964),
                inactiveColor: c.searchBg,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: analytics.dailyLabels
                .map(
                  (lbl) => Expanded(
                    child: Text(
                      lbl,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.textTertiary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    );
  }
}

class _PixelMatrixBarPainter extends CustomPainter {
  final List<double> values;
  final Color activeColor;
  final Color inactiveColor;

  const _PixelMatrixBarPainter({
    required this.values,
    required this.activeColor,
    required this.inactiveColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    const rows = 6;
    final cols = values.length;
    final maxVal = values.fold<double>(0.0, math.max);

    final colWidth = size.width / cols;
    final cellGapX = (colWidth * 0.24).clamp(4.0, 12.0);
    final cellW = (colWidth - cellGapX).clamp(6.0, 36.0);
    const cellGapY = 4.0;
    final cellH = ((size.height - (rows - 1) * cellGapY) / rows).clamp(4.0, 16.0);

    final activePaint = Paint()..color = activeColor;
    final inactivePaint = Paint()..color = inactiveColor;

    for (int col = 0; col < cols; col++) {
      final v = values[col];
      final filledRows = (maxVal <= 0 || v <= 0)
          ? 0
          : ((v / maxVal) * rows).ceil().clamp(1, rows);
      final left = col * colWidth + (colWidth - cellW) / 2;

      for (int row = 0; row < rows; row++) {
        // Draw bottom-to-top
        final bottomIdx = rows - 1 - row;
        final top = row * (cellH + cellGapY);
        final rect = Rect.fromLTWH(left, top, cellW, cellH);
        final rrect = RRect.fromRectAndRadius(rect, const Radius.circular(3.5));
        canvas.drawRRect(
          rrect,
          bottomIdx < filledRows ? activePaint : inactivePaint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PixelMatrixBarPainter oldDelegate) =>
      oldDelegate.values != values ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.inactiveColor != inactiveColor;
}

/// 2-Column Bento Row combining a glowing Tempo Orange Training Load spline
/// curve and a semicircular Strength Score (0–100) gauge.
class StrengthOverviewRow extends StatelessWidget {
  final StrengthAnalyticsSnapshot analytics;
  final String weightUnit;

  const StrengthOverviewRow({
    super.key,
    required this.analytics,
    required this.weightUnit,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final best1RmDisplay = analytics.bestEstimated1RmKg > 0
        ? WeightUnitHelper.format(
            analytics.bestEstimated1RmKg,
            weightUnit,
            decimals: 0,
          )
        : null;

    final hasLoadSubtitle = analytics.trainingLoadPoints.isNotEmpty;
    final hasAnySubtitle = hasLoadSubtitle || best1RmDisplay != null;

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Left: Training Load Spline Card
          Expanded(
            child: AppleCard(
              borderRadius: 24,
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Training Load',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hasAnySubtitle) ...[
                    const SizedBox(height: 2),
                    if (hasLoadSubtitle)
                      Text(
                        'Last ${analytics.trainingLoadPoints.length} ${analytics.trainingLoadPoints.length == 1 ? 'session' : 'sessions'}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    else
                      const SizedBox(height: 15),
                  ],
                  const Spacer(),
                  const SizedBox(height: 12),
                  if (analytics.trainingLoadPoints.length == 1)
                    SizedBox(
                      height: 84,
                      width: double.infinity,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            WeightUnitHelper.format(
                              analytics.trainingLoadPoints.first.loadKg,
                              weightUnit,
                              decimals: 0,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 26,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.6,
                              height: 1.0,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            '1 session logged',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    SizedBox(
                      height: 84,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _TrainingLoadSplinePainter(
                          points: analytics.trainingLoadPoints,
                          lineColor: c.accent,
                          trackColor: c.divider,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 12),

          // Right: Strength Score Semicircular Gauge Card
          Expanded(
            child: AppleCard(
              borderRadius: 24,
              padding: const EdgeInsets.fromLTRB(16, 15, 16, 15),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Strength Score',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (hasAnySubtitle) ...[
                    const SizedBox(height: 2),
                    if (best1RmDisplay != null)
                      Text(
                        'Best 1RM $best1RmDisplay',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      )
                    else
                      const SizedBox(height: 15),
                  ],
                  const Spacer(),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 84,
                    width: double.infinity,
                    child: Stack(
                      alignment: Alignment.bottomCenter,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _StrengthScoreGaugePainter(
                              score: analytics.strengthScore,
                              activeColor: c.accent,
                              trackColor: c.searchBg,
                            ),
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Text(
                            analytics.strengthScore > 0
                                ? '${analytics.strengthScore}'
                                : '--',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 30,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.8,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _TrainingLoadSplinePainter extends CustomPainter {
  final List<SessionLoadPoint> points;
  final Color lineColor;
  final Color trackColor;

  const _TrainingLoadSplinePainter({
    required this.points,
    required this.lineColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // Baseline reference
    canvas.drawLine(
      Offset(0, size.height - 6),
      Offset(size.width, size.height - 6),
      Paint()
        ..color = trackColor
        ..strokeWidth = 0.8,
    );

    if (points.isEmpty) {
      final flatY = size.height * 0.62;
      canvas.drawLine(
        Offset(4, flatY),
        Offset(size.width - 4, flatY),
        Paint()
          ..color = lineColor.withValues(alpha: 0.30)
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round,
      );
      return;
    }

    final maxLoad = points.fold<double>(1.0, (m, p) => math.max(m, p.loadKg));
    final minLoad = points.fold<double>(maxLoad, (m, p) => math.min(m, p.loadKg));
    final span = math.max(1.0, maxLoad - minLoad * 0.4);

    final coords = <Offset>[];
    final usableH = size.height - 18;
    for (int i = 0; i < points.length; i++) {
      final x = points.length == 1
          ? size.width * 0.5
          : 6.0 + (i / (points.length - 1)) * (size.width - 12.0);
      final norm = ((points[i].loadKg - minLoad * 0.4) / span).clamp(0.08, 1.0);
      final y = (size.height - 10) - norm * usableH;
      coords.add(Offset(x, y));
    }

    if (coords.length == 1) {
      canvas.drawCircle(coords.first, 4.5, Paint()..color = lineColor);
      return;
    }

    final linePath = Path()..moveTo(coords.first.dx, coords.first.dy);
    for (int i = 0; i < coords.length - 1; i++) {
      final p0 = coords[i];
      final p1 = coords[i + 1];
      final midX = (p0.dx + p1.dx) * 0.5;
      linePath.cubicTo(midX, p0.dy, midX, p1.dy, p1.dx, p1.dy);
    }

    // Soft area fill under spline
    final fillPath = Path.from(linePath)
      ..lineTo(coords.last.dx, size.height - 6)
      ..lineTo(coords.first.dx, size.height - 6)
      ..close();
    canvas.drawPath(
      fillPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            lineColor.withValues(alpha: 0.28),
            lineColor.withValues(alpha: 0.0),
          ],
        ).createShader(Offset.zero & size),
    );

    // Crisp Tempo Orange stroke
    canvas.drawPath(
      linePath,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Latest point beacon
    final last = coords.last;
    canvas.drawCircle(
      last,
      5.5,
      Paint()..color = lineColor.withValues(alpha: 0.25),
    );
    canvas.drawCircle(last, 3.4, Paint()..color = lineColor);
  }

  @override
  bool shouldRepaint(covariant _TrainingLoadSplinePainter oldDelegate) =>
      oldDelegate.points != points || oldDelegate.lineColor != lineColor;
}

class _StrengthScoreGaugePainter extends CustomPainter {
  final int score;
  final Color activeColor;
  final Color trackColor;

  const _StrengthScoreGaugePainter({
    required this.score,
    required this.activeColor,
    required this.trackColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeWidth = 10.0;
    final radius =
        math.min(size.width * 0.45, size.height - strokeWidth).clamp(24.0, 80.0);
    final center = Offset(size.width * 0.5, size.height - 8);
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawArc(
      rect,
      math.pi,
      math.pi,
      false,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth
        ..strokeCap = StrokeCap.round,
    );

    final pct = (score / 100.0).clamp(0.0, 1.0);
    if (pct > 0.01) {
      canvas.drawArc(
        rect,
        math.pi,
        math.pi * pct,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _StrengthScoreGaugePainter oldDelegate) =>
      oldDelegate.score != score ||
      oldDelegate.activeColor != activeColor ||
      oldDelegate.trackColor != trackColor;
}
