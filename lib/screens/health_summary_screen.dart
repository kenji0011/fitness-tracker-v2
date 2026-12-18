import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../services/active_profile_provider.dart';
import '../services/health_trend_engine.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/health_trend_charts.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import 'metric_detail_screen.dart';
import 'sleep_detail_screen.dart';
import 'water_detail_screen.dart';
import 'weight_detail_screen.dart';

/// Mi Fitness-inspired Health Summary screen powered 100% offline by
/// [HealthTrendEngine] over real local SQLite data.
class HealthSummaryScreen extends StatefulWidget {
  final HealthSummaryReport? initialReport;

  const HealthSummaryScreen({super.key, this.initialReport});

  @override
  State<HealthSummaryScreen> createState() => _HealthSummaryScreenState();
}

class _HealthSummaryScreenState extends State<HealthSummaryScreen> {
  final TempoRustDb _db = TempoRustDb.instance;
  HealthSummaryReport? _report;
  bool _loading = true;
  bool _showAllHighlights = false;

  @override
  void initState() {
    super.initState();
    if (widget.initialReport != null) {
      _report = widget.initialReport;
      _loading = false;
    } else {
      _refresh();
    }
  }

  Future<void> _refresh() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null || pid.isEmpty) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    try {
      final report = await HealthTrendEngine.analyzeProfile(_db, pid);
      if (!mounted) return;
      setState(() {
        _report = report;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Failed to compute health summary: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  void _openMetricTrend(
    HealthTrendMetric metric,
    MetricTrendDetail detail,
    BuildContext sourceContext,
  ) {
    HapticFeedback.selectionClick();
    pushTempoMorphRoute<void>(
      context: context,
      sourceContext: sourceContext,
      sourceBorderRadius: 24,
      builder: (_) => MetricTrendDetailScreen(detail: detail),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final report = _report;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            // Centered top bar
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TempoGlassCircleButton(
                        tooltip: 'Back',
                        icon: TempoBackChevron(color: c.textPrimary, size: 22),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 58),
                      child: Text(
                        'Health summary',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Expanded(
              child: _loading && report == null
                  ? Center(child: CupertinoActivityIndicator(color: c.accent))
                  : RefreshIndicator(
                      color: c.accent,
                      onRefresh: _refresh,
                      child: _buildBody(context, c, report),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(
    BuildContext context,
    AppColors c,
    HealthSummaryReport? report,
  ) {
    if (report == null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 40),
        children: [
          AppleCard(
            borderRadius: 24,
            padding: const EdgeInsets.all(22),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'No health history yet',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'Log steps, workouts, sleep, water, or weight to unlock offline trend analysis.',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 14,
                    height: 1.45,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    final highlights = report.highlights;
    final visibleHighlights = _showAllHighlights || highlights.length <= 4
        ? highlights
        : highlights.take(4).toList();

    return ListView(
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        4,
        16,
        MediaQuery.paddingOf(context).bottom + 36,
      ),
      children: [
        // 1. Overview Card
        _OverviewSummaryCard(report: report),
        const SizedBox(height: 14),

        // 2. Detected Change Cards (Pay attention / Not bad)
        if (report.changes.isNotEmpty) ...[
          for (final change in report.changes) ...[
            Builder(
              builder: (cardCtx) {
                final detail = report.detailByMetric[change.metric];
                return _ChangeTrendCard(
                  change: change,
                  onTap: detail != null
                      ? () => _openMetricTrend(change.metric, detail, cardCtx)
                      : null,
                );
              },
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 6),
        ],

        // 3. Highlights Summary Section
        if (highlights.isNotEmpty) ...[
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Highlights summary',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 17.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.25,
                    ),
                  ),
                ),
                if (highlights.length > 4)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _showAllHighlights = !_showAllHighlights);
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _showAllHighlights ? 'Less' : 'All',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            _showAllHighlights
                                ? CupertinoIcons.chevron_up
                                : CupertinoIcons.chevron_right,
                            size: 14,
                            color: c.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          for (final item in visibleHighlights) ...[
            Builder(
              builder: (cardCtx) {
                final detail = report.detailByMetric[item.metric];
                return _HighlightMetricCard(
                  item: item,
                  onTap: detail != null
                      ? () => _openMetricTrend(item.metric, detail, cardCtx)
                      : null,
                );
              },
            ),
            const SizedBox(height: 12),
          ],
        ],

        // 4. Honest offline footer note
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 6, 6, 4),
          child: Text(
            'Today\'s incomplete data is excluded from trend analysis. Insights are computed offline from your local Tempo logs.',
            style: TextStyle(
              color: c.textTertiary,
              fontSize: 12,
              height: 1.45,
            ),
          ),
        ),
      ],
    );
  }
}

class _OverviewSummaryCard extends StatelessWidget {
  final HealthSummaryReport report;

  const _OverviewSummaryCard({required this.report});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final updatedStr = DateFormat('MM/dd HH:mm').format(report.updatedAt);

    if (report.isBuildingBaseline) {
      final days = report.trackedDaysCount.clamp(0, 4);
      return AppleCard(
        borderRadius: 24,
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: const Color(0xFF4F7CFF).withValues(
                      alpha: c.isDark ? 0.22 : 0.14,
                    ),
                    shape: BoxShape.circle,
                  ),
                  child: const Icon(
                    CupertinoIcons.chart_bar_alt_fill,
                    color: Color(0xFF4F7CFF),
                    size: 18,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Building trends',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.3,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.searchBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '$days/4 days',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              'Log at least 4 days of activity, sleep, water, or weight to start detecting trend shifts. Full monthly comparisons unlock at 14 days.',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Updated $updatedStr',
              style: TextStyle(
                color: c.textTertiary,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      );
    }

    final changeWord = report.totalChanges == 1 ? 'change' : 'changes';
    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                '${report.totalChanges}',
                style: TextStyle(
                  color: const Color(0xFF5B6CF9),
                  fontSize: 34,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -1.0,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  changeWord,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  'Updated $updatedStr',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 12,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          if (report.totalChanges == 0)
            Text(
              'All tracked metrics stayed steady over your recent baseline (${report.trackedDaysCount} days recorded).',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13.5,
                height: 1.45,
              ),
            )
          else
            Row(
              children: [
                Expanded(
                  child: _OverviewCountPill(
                    count: report.attentionCount,
                    label: report.attentionCount == 1
                        ? 'item needs attention'
                        : 'items need attention',
                    color: const Color(0xFFFF7A30),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _OverviewCountPill(
                    count: report.positiveCount,
                    label: report.positiveCount == 1
                        ? 'item is good'
                        : 'items are good',
                    color: const Color(0xFF34C759),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}

class _OverviewCountPill extends StatelessWidget {
  final int count;
  final String label;
  final Color color;

  const _OverviewCountPill({
    required this.count,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.14 : 0.09),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              '$count $label',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChangeTrendCard extends StatelessWidget {
  final TrendChangeItem change;
  final VoidCallback? onTap;

  const _ChangeTrendCard({required this.change, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isAttention = change.status == TrendStatus.attention;
    final badgeColor =
        isAttention ? const Color(0xFFFF7A30) : const Color(0xFF34C759);
    final unit = change.unit;
    final weightUnit = unit == 'lb' ? 'lb' : 'kg';

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: change.metric.accentColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  change.metric.icon,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  change.metric.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: c.isDark ? 0.2 : 0.13),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  change.badgeText,
                  style: TextStyle(
                    color: badgeColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 15,
                  color: c.textTertiary,
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Text(
            change.headline,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.25,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            change.detailText,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 13.5,
              height: 1.4,
            ),
          ),
          const SizedBox(height: 14),
          TrendShiftComparisonChart(
            accentColor: change.metric.accentColor,
            chartKind: change.metric.chartKind,
            baselinePoints: change.baselinePoints,
            recentPoints: change.recentPoints,
            baselineAverage: change.baselineAverage,
            recentAverage: change.recentAverage,
            baselineValueText: change.metric.formatValue(
              change.baselineAverage,
              weightUnit: weightUnit,
            ),
            recentValueText: change.metric.formatValue(
              change.recentAverage,
              weightUnit: weightUnit,
            ),
            unit: unit,
            baselineCaption: change.baselineLabel,
            recentCaption: change.recentLabel,
            autoScaleMin: change.metric == HealthTrendMetric.weight ||
                change.metric == HealthTrendMetric.sleep,
          ),
        ],
      ),
    );
  }
}

class _HighlightMetricCard extends StatelessWidget {
  final MetricHighlightItem item;
  final VoidCallback? onTap;

  const _HighlightMetricCard({required this.item, this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(18),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: item.metric.accentColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  item.metric.icon,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  item.metric.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              if (onTap != null)
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 15,
                  color: c.textTertiary,
                ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                flex: 3,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        item.formattedAverage,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.7,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      item.unit,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    item.windowLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            item.subtitle,
            style: TextStyle(
              color: c.textTertiary,
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          if (item.chartKind == HighlightChartKind.bar)
            HighlightBaselineBarChart(
              accentColor: item.metric.accentColor,
              points: item.points,
              averageValue: item.averageValue,
            )
          else
            HighlightBaselineLineChart(
              accentColor: item.metric.accentColor,
              points: item.points,
              averageValue: item.averageValue,
              autoScaleMin: true,
            ),
        ],
      ),
    );
  }
}

/// Per-metric Monthly + Six-Month Trend Detail screen matching Mi Fitness's
/// Steps/Sleep/Calories trend breakdown with honest 3-point Note footer.
class MetricTrendDetailScreen extends StatelessWidget {
  final MetricTrendDetail detail;

  const MetricTrendDetailScreen({super.key, required this.detail});

  void _openMetricScreen(BuildContext context) {
    HapticFeedback.selectionClick();
    Widget? dest;
    switch (detail.metric) {
      case HealthTrendMetric.steps:
        dest = const MetricDetailScreen(kind: TempoMetricKind.steps);
        break;
      case HealthTrendMetric.calories:
        dest = const MetricDetailScreen(kind: TempoMetricKind.calories);
        break;
      case HealthTrendMetric.activeTime:
        dest = const MetricDetailScreen(kind: TempoMetricKind.minutes);
        break;
      case HealthTrendMetric.sleep:
        dest = const SleepDetailScreen();
        break;
      case HealthTrendMetric.water:
        dest = const WaterDetailScreen();
        break;
      case HealthTrendMetric.weight:
        dest = const WeightDetailScreen();
        break;
      case HealthTrendMetric.trainingVolume:
        dest = const MetricDetailScreen(kind: TempoMetricKind.minutes);
        break;
    }
    pushTempoMorphRoute<void>(
      context: context,
      builder: (_) => dest!,
    );
  }

  Widget _statusChip(AppColors c, TrendStatus status) {
    final (label, color) = switch (status) {
      TrendStatus.attention => ('Pay attention', const Color(0xFFFF7A30)),
      TrendStatus.positive => ('Not bad', const Color(0xFF34C759)),
      TrendStatus.neutral => ('Steady', c.textSecondary),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.2 : 0.13),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final metric = detail.metric;
    final weightUnit = detail.unit == 'lb' ? 'lb' : 'kg';
    final autoScale = metric == HealthTrendMetric.weight ||
        metric == HealthTrendMetric.sleep;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TempoGlassCircleButton(
                        tooltip: 'Back',
                        icon: TempoBackChevron(color: c.textPrimary, size: 22),
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 58),
                      child: Text(
                        metric.shortTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  16,
                  4,
                  16,
                  MediaQuery.paddingOf(context).bottom + 36,
                ),
                children: [
                  // Monthly Trend Card
                  AppleCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Monthly Trend',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.25,
                                ),
                              ),
                            ),
                            _statusChip(c, detail.monthlyStatus),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          detail.monthlyHeadline,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          detail.monthlyNarrative,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        TrendShiftComparisonChart(
                          accentColor: metric.accentColor,
                          chartKind: metric.chartKind,
                          baselinePoints: detail.monthlyBaselinePoints,
                          recentPoints: detail.monthlyRecentPoints,
                          baselineAverage: detail.monthlyBaselineAvg,
                          recentAverage: detail.monthlyRecentAvg,
                          baselineValueText: metric.formatValue(
                            detail.monthlyBaselineAvg,
                            weightUnit: weightUnit,
                          ),
                          recentValueText: metric.formatValue(
                            detail.monthlyRecentAvg,
                            weightUnit: weightUnit,
                          ),
                          unit: detail.unit,
                          baselineCaption: detail.monthlyBaselineLabel,
                          recentCaption: detail.monthlyRecentLabel,
                          height: 146,
                          autoScaleMin: autoScale,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Six-Month Trend Card
                  AppleCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Six-Month Trend',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.25,
                                ),
                              ),
                            ),
                            _statusChip(c, detail.sixMonthStatus),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Text(
                          detail.sixMonthHeadline,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          detail.sixMonthNarrative,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13.5,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 14),
                        if (detail.sixMonthBaselineWeeks.isNotEmpty ||
                            detail.sixMonthRecentWeeks.isNotEmpty)
                          TrendShiftComparisonChart(
                            accentColor: metric.accentColor,
                            chartKind: metric.chartKind,
                            baselinePoints: detail.sixMonthBaselineWeeks,
                            recentPoints: detail.sixMonthRecentWeeks,
                            baselineAverage: detail.sixMonthBaselineAvg,
                            recentAverage: detail.sixMonthRecentAvg,
                            baselineValueText: metric.formatValue(
                              detail.sixMonthBaselineAvg,
                              weightUnit: weightUnit,
                            ),
                            recentValueText: metric.formatValue(
                              detail.sixMonthRecentAvg,
                              weightUnit: weightUnit,
                            ),
                            unit: detail.unit,
                            baselineCaption:
                                detail.sixMonthBaselineWeeks.isNotEmpty
                                    ? 'Earlier weeks'
                                    : 'Baseline',
                            recentCaption: detail.sixMonthRecentWeeks.isNotEmpty
                                ? 'Recent weeks'
                                : 'Recent',
                            height: 146,
                            autoScaleMin: autoScale,
                          )
                        else
                          Container(
                            height: 96,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: c.searchBg,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Text(
                              'Keep logging to plot your multi-week curve',
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 13,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),

                  // Open full metric page row
                  AppleCard(
                    borderRadius: 22,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 18,
                      vertical: 16,
                    ),
                    onTap: () => _openMetricScreen(context),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: metric.accentColor,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            metric.icon,
                            color: Colors.white,
                            size: 16,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Open ${metric.shortTitle} history',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Icon(
                          CupertinoIcons.chevron_right,
                          size: 16,
                          color: c.textTertiary,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),

                  // 3-point Note footer (matching Mi Fitness reference)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Note:',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '1. Data for the current day is incomplete and therefore excluded from the trend analysis.',
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '2. Full monthly and six-month change detection requires at least 14 days of history. Profiles with 4–13 logged days display early rolling comparisons with exact window labels.',
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '3. All trend calculations run locally on your device for personal fitness reference only and do not constitute medical advice.',
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
