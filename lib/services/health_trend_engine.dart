import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/local_profile.dart';
import 'tempo_rust_db.dart';

/// Metrics analyzed by Tempo's offline [HealthTrendEngine].
/// Strictly limited to real on-device metrics stored in local SQLite —
/// zero synthetic or watch-only sensor placeholders.
enum HealthTrendMetric {
  steps,
  calories,
  activeTime,
  sleep,
  water,
  weight,
  trainingVolume,
}

enum TrendStatus { attention, positive, neutral }

enum HighlightChartKind { bar, line }

extension HealthTrendMetricMeta on HealthTrendMetric {
  String get title => switch (this) {
        HealthTrendMetric.steps => 'Steps',
        HealthTrendMetric.calories => 'Average daily calorie burn',
        HealthTrendMetric.activeTime => 'Active time',
        HealthTrendMetric.sleep => 'Main sleep duration',
        HealthTrendMetric.water => 'Daily hydration',
        HealthTrendMetric.weight => 'Body weight',
        HealthTrendMetric.trainingVolume => 'Weekly training volume',
      };

  String get shortTitle => switch (this) {
        HealthTrendMetric.steps => 'Steps',
        HealthTrendMetric.calories => 'Calories',
        HealthTrendMetric.activeTime => 'Active time',
        HealthTrendMetric.sleep => 'Sleep',
        HealthTrendMetric.water => 'Water',
        HealthTrendMetric.weight => 'Weight',
        HealthTrendMetric.trainingVolume => 'Workouts',
      };

  Color get accentColor => switch (this) {
        HealthTrendMetric.steps => const Color(0xFF4ADE80),
        HealthTrendMetric.calories => const Color(0xFFFF6D3B),
        HealthTrendMetric.activeTime => const Color(0xFF38BDF8),
        HealthTrendMetric.sleep => const Color(0xFF6B63F6),
        HealthTrendMetric.water => const Color(0xFF0EA5E9),
        HealthTrendMetric.weight => const Color(0xFF4FD065),
        HealthTrendMetric.trainingVolume => const Color(0xFFFF9F0A),
      };

  IconData get icon => switch (this) {
        HealthTrendMetric.steps => Icons.directions_walk_rounded,
        HealthTrendMetric.calories => CupertinoIcons.flame_fill,
        HealthTrendMetric.activeTime => CupertinoIcons.stopwatch_fill,
        HealthTrendMetric.sleep => CupertinoIcons.moon_fill,
        HealthTrendMetric.water => CupertinoIcons.drop_fill,
        HealthTrendMetric.weight => CupertinoIcons.gauge,
        HealthTrendMetric.trainingVolume => Icons.fitness_center_rounded,
      };

  HighlightChartKind get chartKind => switch (this) {
        HealthTrendMetric.sleep || HealthTrendMetric.weight =>
          HighlightChartKind.line,
        _ => HighlightChartKind.bar,
      };

  String unitLabel({String weightUnit = 'kg'}) => switch (this) {
        HealthTrendMetric.steps => 'steps',
        HealthTrendMetric.calories => 'kcal',
        HealthTrendMetric.activeTime => 'min',
        HealthTrendMetric.sleep => 'h',
        HealthTrendMetric.water => 'ml',
        HealthTrendMetric.weight => weightUnit,
        HealthTrendMetric.trainingVolume => 'sessions',
      };

  String formatValue(double value, {String weightUnit = 'kg'}) {
    final intFmt = NumberFormat('#,###');
    return switch (this) {
      HealthTrendMetric.steps => intFmt.format(value.round()),
      HealthTrendMetric.calories => intFmt.format(value.round()),
      HealthTrendMetric.activeTime => intFmt.format(value.round()),
      HealthTrendMetric.sleep => value.toStringAsFixed(1),
      HealthTrendMetric.water => intFmt.format(value.round()),
      HealthTrendMetric.weight => value.toStringAsFixed(1),
      HealthTrendMetric.trainingVolume => value.toStringAsFixed(1),
    };
  }
}

@immutable
class TrendDataPoint {
  final DateTime date;
  final double value;

  const TrendDataPoint({required this.date, required this.value});
}

@immutable
class TrendChangeItem {
  final HealthTrendMetric metric;
  final TrendStatus status;
  final String headline;
  final String detailText;
  final double baselineAverage;
  final double recentAverage;
  final String baselineLabel;
  final String recentLabel;
  final List<TrendDataPoint> baselinePoints;
  final List<TrendDataPoint> recentPoints;
  final double deltaPercent;
  final String unit;
  final bool isEarlyWindow;

  const TrendChangeItem({
    required this.metric,
    required this.status,
    required this.headline,
    required this.detailText,
    required this.baselineAverage,
    required this.recentAverage,
    required this.baselineLabel,
    required this.recentLabel,
    required this.baselinePoints,
    required this.recentPoints,
    required this.deltaPercent,
    required this.unit,
    required this.isEarlyWindow,
  });

  String get badgeText => switch (status) {
        TrendStatus.attention => 'Pay attention',
        TrendStatus.positive => 'Not bad',
        TrendStatus.neutral => 'Steady',
      };
}

@immutable
class MetricHighlightItem {
  final HealthTrendMetric metric;
  final double averageValue;
  final String formattedAverage;
  final String unit;
  final String windowLabel;
  final String subtitle;
  final HighlightChartKind chartKind;
  final List<TrendDataPoint> points;
  final int loggedDaysCount;

  const MetricHighlightItem({
    required this.metric,
    required this.averageValue,
    required this.formattedAverage,
    required this.unit,
    required this.windowLabel,
    required this.subtitle,
    required this.chartKind,
    required this.points,
    required this.loggedDaysCount,
  });
}

@immutable
class MetricTrendDetail {
  final HealthTrendMetric metric;
  final String unit;
  final TrendChangeItem? monthlyChange;
  final List<TrendDataPoint> monthlyBaselinePoints;
  final List<TrendDataPoint> monthlyRecentPoints;
  final double monthlyBaselineAvg;
  final double monthlyRecentAvg;
  final String monthlyBaselineLabel;
  final String monthlyRecentLabel;
  final String monthlyHeadline;
  final String monthlyNarrative;
  final TrendStatus monthlyStatus;

  final List<TrendDataPoint> sixMonthBaselineWeeks;
  final List<TrendDataPoint> sixMonthRecentWeeks;
  final double sixMonthBaselineAvg;
  final double sixMonthRecentAvg;
  final String sixMonthHeadline;
  final String sixMonthNarrative;
  final TrendStatus sixMonthStatus;
  final int trackedDaysCount;

  const MetricTrendDetail({
    required this.metric,
    required this.unit,
    required this.monthlyChange,
    required this.monthlyBaselinePoints,
    required this.monthlyRecentPoints,
    required this.monthlyBaselineAvg,
    required this.monthlyRecentAvg,
    required this.monthlyBaselineLabel,
    required this.monthlyRecentLabel,
    required this.monthlyHeadline,
    required this.monthlyNarrative,
    required this.monthlyStatus,
    required this.sixMonthBaselineWeeks,
    required this.sixMonthRecentWeeks,
    required this.sixMonthBaselineAvg,
    required this.sixMonthRecentAvg,
    required this.sixMonthHeadline,
    required this.sixMonthNarrative,
    required this.sixMonthStatus,
    required this.trackedDaysCount,
  });
}

@immutable
class HealthSummaryReport {
  final List<TrendChangeItem> changes;
  final List<MetricHighlightItem> highlights;
  final Map<HealthTrendMetric, MetricTrendDetail> detailByMetric;
  final int attentionCount;
  final int positiveCount;
  final int trackedDaysCount;
  final DateTime updatedAt;
  final bool isBuildingBaseline;

  const HealthSummaryReport({
    required this.changes,
    required this.highlights,
    required this.detailByMetric,
    required this.attentionCount,
    required this.positiveCount,
    required this.trackedDaysCount,
    required this.updatedAt,
    required this.isBuildingBaseline,
  });

  int get totalChanges => changes.length;
}

/// 100% offline trend detection and health highlights engine inspired by
/// Mi Fitness Health Summary.
///
/// Key guarantees:
/// - Excludes incomplete current-day data from trend calculations.
/// - Zero fake sensor metrics; computes strictly from real SQLite data.
/// - Honest short-history bootstrapping:
///   - `>= 14` days: full monthly + up-to-26-week trend comparison.
///   - `4..13` days: early rolling shift detection with honest window labels.
///   - `< 4` days: calm baseline status (`Building trends · X/4 days logged`).
class HealthTrendEngine {
  HealthTrendEngine._();

  static const double _kgToLb = 2.20462262;

  static Future<HealthSummaryReport> analyzeProfile(
    TempoRustDb db,
    String profileId, {
    DateTime? now,
  }) async {
    final results = await Future.wait([
      db.getDailyActivityHistory(profileId, limit: 220),
      db.getBodyMetricHistory(profileId, 'sleep', limit: 220),
      db.getBodyMetricHistory(profileId, 'water', limit: 1500),
      db.getBodyMetricHistory(profileId, 'weight', limit: 220),
      db.getCompletedWorkouts(profileId, limit: 260),
      db.getSetting('weight_unit_$profileId'),
    ]);

    final activities = results[0] as List<LocalDailyActivity>;
    final sleepPoints = results[1] as List<BodyMetricPoint>;
    final waterPoints = results[2] as List<BodyMetricPoint>;
    final weightPoints = results[3] as List<BodyMetricPoint>;
    final workouts = results[4] as List<LocalCompletedWorkout>;
    final savedUnit = (results[5] as String?) == 'lb' ? 'lb' : 'kg';

    return computeReport(
      activities: activities,
      sleepPoints: sleepPoints,
      waterPoints: waterPoints,
      weightPoints: weightPoints,
      workouts: workouts,
      weightUnit: savedUnit,
      now: now,
    );
  }

  static HealthSummaryReport computeReport({
    required List<LocalDailyActivity> activities,
    required List<BodyMetricPoint> sleepPoints,
    required List<BodyMetricPoint> waterPoints,
    required List<BodyMetricPoint> weightPoints,
    required List<LocalCompletedWorkout> workouts,
    String weightUnit = 'kg',
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final today = DateTime(clock.year, clock.month, clock.day);
    final yesterday = today.subtract(const Duration(days: 1));
    final cutoff182 = yesterday.subtract(const Duration(days: 181));

    // Track unique calendar days (excluding today) that have any real data.
    final allTrackedDays = <String>{};

    // 1. Daily maps from LocalDailyActivity (strictly before today)
    final stepsByDay = <String, double>{};
    final caloriesByDay = <String, double>{};
    final activeByDay = <String, double>{};

    for (final a in activities) {
      final parsed = DateTime.tryParse(a.dateKey);
      if (parsed == null) continue;
      final d = DateTime(parsed.year, parsed.month, parsed.day);
      if (!d.isBefore(today) || d.isBefore(cutoff182)) continue;
      final k = _dayKey(d);
      if (a.steps > 0) {
        stepsByDay[k] = a.steps.toDouble();
        allTrackedDays.add(k);
      }
      if (a.calories > 0) {
        caloriesByDay[k] = a.calories.toDouble();
        allTrackedDays.add(k);
      }
      if (a.minutes > 0) {
        activeByDay[k] = a.minutes.toDouble();
        allTrackedDays.add(k);
      }
    }

    // 2. Sleep (latest entry per day, before today)
    final sleepByDay = <String, double>{};
    final sortedSleep = [...sleepPoints]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    for (final p in sortedSleep) {
      if (p.value <= 0) continue;
      final local = p.recordedAt.toLocal();
      final d = DateTime(local.year, local.month, local.day);
      if (!d.isBefore(today) || d.isBefore(cutoff182)) continue;
      final k = _dayKey(d);
      sleepByDay[k] = p.value;
      allTrackedDays.add(k);
    }

    // 3. Water (sum per day, before today)
    final waterByDay = <String, double>{};
    for (final p in waterPoints) {
      if (p.value <= 0) continue;
      final local = p.recordedAt.toLocal();
      final d = DateTime(local.year, local.month, local.day);
      if (!d.isBefore(today) || d.isBefore(cutoff182)) continue;
      final k = _dayKey(d);
      waterByDay[k] = (waterByDay[k] ?? 0.0) + p.value;
      allTrackedDays.add(k);
    }

    // 4. Weight (latest per day, before today, converted to display unit)
    final weightByDay = <String, double>{};
    final sortedWeight = [...weightPoints]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    for (final p in sortedWeight) {
      if (p.value <= 0) continue;
      final local = p.recordedAt.toLocal();
      final d = DateTime(local.year, local.month, local.day);
      if (!d.isBefore(today) || d.isBefore(cutoff182)) continue;
      final k = _dayKey(d);
      weightByDay[k] = weightUnit == 'lb' ? p.value * _kgToLb : p.value;
      allTrackedDays.add(k);
    }

    // 5. Workouts per day (for weekly training volume, before today)
    final workoutsByDay = <String, double>{};
    for (final w in workouts) {
      if (w.isCheated) continue;
      final local = w.completedAt.toLocal();
      final d = DateTime(local.year, local.month, local.day);
      if (!d.isBefore(today) || d.isBefore(cutoff182)) continue;
      final k = _dayKey(d);
      workoutsByDay[k] = (workoutsByDay[k] ?? 0.0) + 1.0;
      allTrackedDays.add(k);
    }

    final seriesByMetric = <HealthTrendMetric, Map<String, double>>{
      HealthTrendMetric.steps: stepsByDay,
      HealthTrendMetric.calories: caloriesByDay,
      HealthTrendMetric.activeTime: activeByDay,
      HealthTrendMetric.sleep: sleepByDay,
      HealthTrendMetric.water: waterByDay,
      HealthTrendMetric.weight: weightByDay,
      HealthTrendMetric.trainingVolume: workoutsByDay,
    };

    final trackedDaysCount = allTrackedDays.length;
    final isBuildingBaseline = trackedDaysCount < 4;

    final changes = <TrendChangeItem>[];
    final highlights = <MetricHighlightItem>[];
    final detailByMetric = <HealthTrendMetric, MetricTrendDetail>{};

    for (final metric in HealthTrendMetric.values) {
      final rawMap = seriesByMetric[metric]!;
      if (rawMap.isEmpty) continue;

      final unit = metric.unitLabel(weightUnit: weightUnit);
      final isWeeklyVolume = metric == HealthTrendMetric.trainingVolume;

      if (isWeeklyVolume) {
        final volResult = _analyzeWeeklyWorkouts(
          workoutsByDay: rawMap,
          yesterday: yesterday,
          unit: unit,
          allowChanges: !isBuildingBaseline,
        );
        if (volResult.highlight != null) highlights.add(volResult.highlight!);
        if (volResult.change != null) changes.add(volResult.change!);
        if (volResult.detail != null) {
          detailByMetric[metric] = volResult.detail!;
        }
        continue;
      }

      final analysis = _analyzeDailyMetric(
        metric: metric,
        dayMap: rawMap,
        yesterday: yesterday,
        unit: unit,
        weightUnit: weightUnit,
        allowChanges: !isBuildingBaseline,
      );
      if (analysis.highlight != null) highlights.add(analysis.highlight!);
      if (analysis.change != null) changes.add(analysis.change!);
      if (analysis.detail != null) {
        detailByMetric[metric] = analysis.detail!;
      }
    }

    // Sort changes: attention items first (most notable delta first), then positive.
    changes.sort((a, b) {
      if (a.status != b.status) {
        return a.status == TrendStatus.attention ? -1 : 1;
      }
      return b.deltaPercent.abs().compareTo(a.deltaPercent.abs());
    });

    final attentionCount =
        changes.where((c) => c.status == TrendStatus.attention).length;
    final positiveCount =
        changes.where((c) => c.status == TrendStatus.positive).length;

    return HealthSummaryReport(
      changes: changes,
      highlights: highlights,
      detailByMetric: detailByMetric,
      attentionCount: attentionCount,
      positiveCount: positiveCount,
      trackedDaysCount: trackedDaysCount,
      updatedAt: clock,
      isBuildingBaseline: isBuildingBaseline,
    );
  }

  static ({
    TrendChangeItem? change,
    MetricHighlightItem? highlight,
    MetricTrendDetail? detail,
  }) _analyzeDailyMetric({
    required HealthTrendMetric metric,
    required Map<String, double> dayMap,
    required DateTime yesterday,
    required String unit,
    required String weightUnit,
    required bool allowChanges,
  }) {
    final sortedKeys = dayMap.keys.toList()..sort();
    final allPoints = sortedKeys
        .map((k) => TrendDataPoint(date: DateTime.parse(k), value: dayMap[k]!))
        .toList();

    final cutoff30 = yesterday.subtract(const Duration(days: 29));
    final recent30 =
        allPoints.where((p) => !p.date.isBefore(cutoff30)).toList();
    final highlightPts = recent30.isNotEmpty
        ? recent30
        : allPoints.sublist(math.max(0, allPoints.length - 14));

    final highlightAvg = _mean(highlightPts.map((p) => p.value));
    final windowLabel = recent30.length >= 14
        ? '30-day average'
        : '${highlightPts.length}-day average';

    final highlight = MetricHighlightItem(
      metric: metric,
      averageValue: highlightAvg,
      formattedAverage: metric.formatValue(highlightAvg, weightUnit: weightUnit),
      unit: unit,
      windowLabel: windowLabel,
      subtitle:
          '${highlightPts.length} ${highlightPts.length == 1 ? 'day' : 'days'} logged',
      chartKind: metric.chartKind,
      points: highlightPts,
      loggedDaysCount: highlightPts.length,
    );

    // Build baseline vs recent split (Monthly if >=14 points in 30d, else Early rolling if >=4 points)
    List<TrendDataPoint> basePts = [];
    List<TrendDataPoint> recentPts = [];
    String baseLabel = 'Baseline average';
    String recentLabel = 'Recent average';
    bool isEarly = false;

    if (recent30.length >= 14) {
      final splitDate = yesterday.subtract(const Duration(days: 6));
      recentPts = recent30.where((p) => !p.date.isBefore(splitDate)).toList();
      basePts = recent30.where((p) => p.date.isBefore(splitDate)).toList();
      if (recentPts.length < 3) {
        final takeRecent = math.min(7, recent30.length ~/ 2);
        recentPts = recent30.sublist(recent30.length - takeRecent);
        basePts = recent30.sublist(0, recent30.length - takeRecent);
      }
      baseLabel = '${basePts.length}-day baseline';
      recentLabel = '${recentPts.length}-day average';
      isEarly = false;
    } else if (allPoints.length >= 4) {
      final takeRecent = math.max(2, (allPoints.length * 0.4).round());
      final clampedRecent = takeRecent.clamp(2, allPoints.length - 2);
      recentPts = allPoints.sublist(allPoints.length - clampedRecent);
      basePts = allPoints.sublist(0, allPoints.length - clampedRecent);
      baseLabel = '${basePts.length}-day average';
      recentLabel = '${recentPts.length}-day average';
      isEarly = true;
    }

    TrendChangeItem? change;
    double baseAvg = highlightAvg;
    double recentAvg = highlightAvg;
    TrendStatus monthlyStatus = TrendStatus.neutral;
    String monthlyHeadline = '${metric.shortTitle} is steady.';
    String monthlyNarrative =
        'Keep logging daily to unlock multi-week trend comparisons.';

    if (basePts.isNotEmpty && recentPts.isNotEmpty) {
      baseAvg = _mean(basePts.map((p) => p.value));
      recentAvg = _mean(recentPts.map((p) => p.value));
      final deltaPct =
          baseAvg > 0 ? ((recentAvg - baseAvg) / baseAvg) * 100.0 : 0.0;

      final evaluated = _evaluateShift(
        metric: metric,
        baseAvg: baseAvg,
        recentAvg: recentAvg,
        deltaPct: deltaPct,
        recentDays: recentPts.length,
        baseDays: basePts.length,
        unit: unit,
        weightUnit: weightUnit,
      );

      monthlyStatus = evaluated.status;
      monthlyHeadline = evaluated.headline;
      monthlyNarrative = evaluated.narrative;

      if (allowChanges && evaluated.status != TrendStatus.neutral) {
        change = TrendChangeItem(
          metric: metric,
          status: evaluated.status,
          headline: evaluated.headline,
          detailText: evaluated.narrative,
          baselineAverage: baseAvg,
          recentAverage: recentAvg,
          baselineLabel: baseLabel,
          recentLabel: recentLabel,
          baselinePoints: basePts,
          recentPoints: recentPts,
          deltaPercent: deltaPct,
          unit: unit,
          isEarlyWindow: isEarly,
        );
      }
    }

    // Build Six-Month weekly buckets (up to 26 weeks)
    final weeklySeries = _buildWeeklyAverages(allPoints);
    List<TrendDataPoint> sixBase = [];
    List<TrendDataPoint> sixRecent = [];
    double sixBaseAvg = highlightAvg;
    double sixRecentAvg = highlightAvg;
    TrendStatus sixStatus = TrendStatus.neutral;
    String sixHeadline = '${metric.shortTitle} long-term trend is building.';
    String sixNarrative =
        'At least 4 weeks of logged history are needed for six-month comparisons.';

    if (weeklySeries.length >= 4) {
      final int splitIdx = math.max<int>(
        2,
        weeklySeries.length - math.min<int>(4, weeklySeries.length ~/ 2),
      );
      sixBase = weeklySeries.sublist(0, splitIdx);
      sixRecent = weeklySeries.sublist(splitIdx);
      sixBaseAvg = _mean(sixBase.map((p) => p.value));
      sixRecentAvg = _mean(sixRecent.map((p) => p.value));
      final deltaPct = sixBaseAvg > 0
          ? ((sixRecentAvg - sixBaseAvg) / sixBaseAvg) * 100.0
          : 0.0;
      final eval6 = _evaluateShift(
        metric: metric,
        baseAvg: sixBaseAvg,
        recentAvg: sixRecentAvg,
        deltaPct: deltaPct,
        recentDays: sixRecent.length * 7,
        baseDays: sixBase.length * 7,
        unit: unit,
        weightUnit: weightUnit,
        isWeeklyTerm: true,
        recentWeeks: sixRecent.length,
        baseWeeks: sixBase.length,
      );
      sixStatus = eval6.status;
      sixHeadline = eval6.headline;
      sixNarrative = eval6.narrative;
    } else if (weeklySeries.isNotEmpty) {
      sixRecent = weeklySeries;
      sixRecentAvg = _mean(weeklySeries.map((p) => p.value));
      sixBaseAvg = sixRecentAvg;
    }

    final detail = MetricTrendDetail(
      metric: metric,
      unit: unit,
      monthlyChange: change,
      monthlyBaselinePoints: basePts,
      monthlyRecentPoints: recentPts.isNotEmpty ? recentPts : highlightPts,
      monthlyBaselineAvg: baseAvg,
      monthlyRecentAvg: recentAvg,
      monthlyBaselineLabel: baseLabel,
      monthlyRecentLabel: recentLabel,
      monthlyHeadline: monthlyHeadline,
      monthlyNarrative: monthlyNarrative,
      monthlyStatus: monthlyStatus,
      sixMonthBaselineWeeks: sixBase,
      sixMonthRecentWeeks: sixRecent,
      sixMonthBaselineAvg: sixBaseAvg,
      sixMonthRecentAvg: sixRecentAvg,
      sixMonthHeadline: sixHeadline,
      sixMonthNarrative: sixNarrative,
      sixMonthStatus: sixStatus,
      trackedDaysCount: allPoints.length,
    );

    return (change: change, highlight: highlight, detail: detail);
  }

  static ({
    TrendChangeItem? change,
    MetricHighlightItem? highlight,
    MetricTrendDetail? detail,
  }) _analyzeWeeklyWorkouts({
    required Map<String, double> workoutsByDay,
    required DateTime yesterday,
    required String unit,
    required bool allowChanges,
  }) {
    // Group workouts into ISO weeks (Monday start) across last 26 weeks
    final thisMonday = _weekStartMonday(yesterday);
    final weekTotals = <DateTime, double>{};
    for (final entry in workoutsByDay.entries) {
      final d = DateTime.parse(entry.key);
      final mon = _weekStartMonday(d);
      weekTotals[mon] = (weekTotals[mon] ?? 0.0) + entry.value;
    }
    if (weekTotals.isEmpty) {
      return (change: null, highlight: null, detail: null);
    }

    final earliestMon = weekTotals.keys.reduce((a, b) => a.isBefore(b) ? a : b);
    final weeks = <TrendDataPoint>[];
    var cursor = earliestMon;
    while (!cursor.isAfter(thisMonday)) {
      weeks.add(TrendDataPoint(date: cursor, value: weekTotals[cursor] ?? 0.0));
      cursor = cursor.add(const Duration(days: 7));
    }
    if (weeks.length > 26) {
      weeks.removeRange(0, weeks.length - 26);
    }

    final recentWindow =
        weeks.length > 8 ? weeks.sublist(weeks.length - 8) : weeks;
    final avgPerWeek = _mean(recentWindow.map((w) => w.value));

    final highlight = MetricHighlightItem(
      metric: HealthTrendMetric.trainingVolume,
      averageValue: avgPerWeek,
      formattedAverage: avgPerWeek.toStringAsFixed(1),
      unit: 'wk',
      windowLabel: '${recentWindow.length}-week average',
      subtitle:
          '${workoutsByDay.values.fold<double>(0, (a, b) => a + b).round()} sessions logged',
      chartKind: HighlightChartKind.bar,
      points: recentWindow,
      loggedDaysCount: workoutsByDay.length,
    );

    List<TrendDataPoint> baseWeeks = [];
    List<TrendDataPoint> recentWeeks = [];
    TrendChangeItem? change;
    double baseAvg = avgPerWeek;
    double recentAvg = avgPerWeek;
    TrendStatus status = TrendStatus.neutral;
    String headline = 'Weekly training volume is steady.';
    String narrative =
        'Complete workouts across 3+ weeks to compare your training volume.';

    if (weeks.length >= 3) {
      final takeRecent = math.min(2, weeks.length ~/ 2);
      recentWeeks = weeks.sublist(weeks.length - takeRecent);
      baseWeeks = weeks.sublist(0, weeks.length - takeRecent);
      baseAvg = _mean(baseWeeks.map((w) => w.value));
      recentAvg = _mean(recentWeeks.map((w) => w.value));
      final deltaPct =
          baseAvg > 0 ? ((recentAvg - baseAvg) / baseAvg) * 100.0 : 0.0;

      if (baseAvg > 0 && deltaPct >= 15.0 && recentAvg >= baseAvg + 0.5) {
        status = TrendStatus.positive;
        headline = 'Weekly training volume increased.';
        narrative =
            'Over the past ${recentWeeks.length} ${recentWeeks.length == 1 ? 'week' : 'weeks'} you averaged ${recentAvg.toStringAsFixed(1)} workouts/week, up from ${baseAvg.toStringAsFixed(1)}.';
      } else if (baseAvg > 0 && deltaPct <= -20.0 && baseAvg - recentAvg >= 0.5) {
        status = TrendStatus.attention;
        headline = 'Weekly training volume slowed down.';
        narrative =
            'Over the past ${recentWeeks.length} ${recentWeeks.length == 1 ? 'week' : 'weeks'} you averaged ${recentAvg.toStringAsFixed(1)} workouts/week, down from ${baseAvg.toStringAsFixed(1)}.';
      } else {
        status = TrendStatus.neutral;
        headline = 'Weekly training volume stayed consistent.';
        narrative =
            'You averaged ${recentAvg.toStringAsFixed(1)} sessions/week compared to ${baseAvg.toStringAsFixed(1)} previously.';
      }

      if (allowChanges && status != TrendStatus.neutral) {
        change = TrendChangeItem(
          metric: HealthTrendMetric.trainingVolume,
          status: status,
          headline: headline,
          detailText: narrative,
          baselineAverage: baseAvg,
          recentAverage: recentAvg,
          baselineLabel: 'Prior ${baseWeeks.length}w avg',
          recentLabel: 'Last ${recentWeeks.length}w avg',
          baselinePoints: baseWeeks,
          recentPoints: recentWeeks,
          deltaPercent: deltaPct,
          unit: unit,
          isEarlyWindow: weeks.length < 6,
        );
      }
    } else {
      recentWeeks = weeks;
    }

    final detail = MetricTrendDetail(
      metric: HealthTrendMetric.trainingVolume,
      unit: unit,
      monthlyChange: change,
      monthlyBaselinePoints: baseWeeks,
      monthlyRecentPoints: recentWeeks,
      monthlyBaselineAvg: baseAvg,
      monthlyRecentAvg: recentAvg,
      monthlyBaselineLabel:
          baseWeeks.isNotEmpty ? 'Prior ${baseWeeks.length}w avg' : 'Baseline',
      monthlyRecentLabel:
          recentWeeks.isNotEmpty ? 'Last ${recentWeeks.length}w avg' : 'Recent',
      monthlyHeadline: headline,
      monthlyNarrative: narrative,
      monthlyStatus: status,
      sixMonthBaselineWeeks: baseWeeks,
      sixMonthRecentWeeks: recentWeeks,
      sixMonthBaselineAvg: baseAvg,
      sixMonthRecentAvg: recentAvg,
      sixMonthHeadline: headline,
      sixMonthNarrative: narrative,
      sixMonthStatus: status,
      trackedDaysCount: workoutsByDay.length,
    );

    return (change: change, highlight: highlight, detail: detail);
  }

  static ({TrendStatus status, String headline, String narrative})
      _evaluateShift({
    required HealthTrendMetric metric,
    required double baseAvg,
    required double recentAvg,
    required double deltaPct,
    required int recentDays,
    required int baseDays,
    required String unit,
    required String weightUnit,
    bool isWeeklyTerm = false,
    int recentWeeks = 0,
    int baseWeeks = 0,
  }) {
    final baseStr = metric.formatValue(baseAvg, weightUnit: weightUnit);
    final recStr = metric.formatValue(recentAvg, weightUnit: weightUnit);
    final windowPhrase = isWeeklyTerm
        ? 'Over the past $recentWeeks ${recentWeeks == 1 ? 'week' : 'weeks'}'
        : 'Over the past $recentDays days';
    final priorPhrase = isWeeklyTerm
        ? 'the previous $baseWeeks ${baseWeeks == 1 ? 'week' : 'weeks'}'
        : 'the prior $baseDays days';

    switch (metric) {
      case HealthTrendMetric.sleep:
        if (recentAvg < 6.2 && deltaPct <= -8.0) {
          return (
            status: TrendStatus.attention,
            headline: 'Sleep duration shortened recently.',
            narrative:
                '$windowPhrase your main sleep averaged $recStr h, down from $baseStr h in $priorPhrase.',
          );
        }
        if (deltaPct <= -12.0) {
          return (
            status: TrendStatus.attention,
            headline: 'Sleep duration decreased.',
            narrative:
                '$windowPhrase you averaged $recStr h per night compared with $baseStr h in $priorPhrase.',
          );
        }
        if (recentAvg >= 7.0 && recentAvg <= 9.2 && deltaPct >= 7.0) {
          return (
            status: TrendStatus.positive,
            headline: 'Sleep duration improved.',
            narrative:
                '$windowPhrase your nightly sleep rose to $recStr h from $baseStr h in $priorPhrase.',
          );
        }
        return (
          status: TrendStatus.neutral,
          headline: 'Sleep duration stayed consistent.',
          narrative:
              '$windowPhrase you averaged $recStr h per night vs. $baseStr h in $priorPhrase.',
        );

      case HealthTrendMetric.weight:
        final diff = recentAvg - baseAvg;
        final absDiff = diff.abs();
        final significantThreshold = weightUnit == 'lb' ? 2.5 : 1.2;
        if (deltaPct.abs() >= 1.8 && absDiff >= significantThreshold) {
          final dir = diff > 0 ? 'increased' : 'decreased';
          final sign = diff > 0 ? '+' : '';
          return (
            status: TrendStatus.attention,
            headline: 'Body weight $dir recently.',
            narrative:
                '$windowPhrase your average weight shifted by $sign${diff.toStringAsFixed(1)} $unit (from $baseStr to $recStr $unit).',
          );
        }
        return (
          status: TrendStatus.neutral,
          headline: 'Body weight remained stable.',
          narrative:
              '$windowPhrase your weight averaged $recStr $unit vs. $baseStr $unit in $priorPhrase.',
        );

      case HealthTrendMetric.steps:
      case HealthTrendMetric.calories:
      case HealthTrendMetric.activeTime:
      case HealthTrendMetric.water:
      case HealthTrendMetric.trainingVolume:
        final label = metric.shortTitle;
        if (deltaPct <= -15.0) {
          return (
            status: TrendStatus.attention,
            headline: '$label decreased recently.',
            narrative:
                '$windowPhrase your daily average dropped to $recStr $unit from $baseStr $unit in $priorPhrase.',
          );
        }
        if (deltaPct >= 10.0) {
          return (
            status: TrendStatus.positive,
            headline: '$label increased recently.',
            narrative:
                '$windowPhrase your daily average climbed to $recStr $unit from $baseStr $unit in $priorPhrase.',
          );
        }
        return (
          status: TrendStatus.neutral,
          headline: '$label stayed consistent.',
          narrative:
              '$windowPhrase you averaged $recStr $unit/day compared with $baseStr $unit/day in $priorPhrase.',
        );
    }
  }

  static List<TrendDataPoint> _buildWeeklyAverages(
    List<TrendDataPoint> points,
  ) {
    if (points.isEmpty) return const [];
    final grouped = <DateTime, List<double>>{};
    for (final p in points) {
      final mon = _weekStartMonday(p.date);
      grouped.putIfAbsent(mon, () => []).add(p.value);
    }
    final keys = grouped.keys.toList()..sort();
    final weekly = keys
        .map((mon) => TrendDataPoint(date: mon, value: _mean(grouped[mon]!)))
        .toList();
    if (weekly.length > 26) {
      return weekly.sublist(weekly.length - 26);
    }
    return weekly;
  }

  static DateTime _weekStartMonday(DateTime date) {
    final day = DateTime(date.year, date.month, date.day);
    return day.subtract(Duration(days: day.weekday - 1));
  }

  static double _mean(Iterable<double> values) {
    double sum = 0;
    int count = 0;
    for (final v in values) {
      sum += v;
      count++;
    }
    return count == 0 ? 0.0 : sum / count;
  }

  static String _dayKey(DateTime d) => DateFormat('yyyy-MM-dd').format(d);
}
