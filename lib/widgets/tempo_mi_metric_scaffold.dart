import 'dart:math' as math;

import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../screens/about_metric_screen.dart';
import '../services/device_performance_service.dart';
import '../theme/app_colors.dart';
import 'bitchord_segmented_slider.dart';
import 'liquid_glass_surface.dart';
import 'tempo_morph_route.dart';
import 'tempo_sliver_header.dart';

/// Timeframe tabs standardized across all Tempo metric detail pages:
/// `0 = Latest`, `1 = Week`, `2 = M`.
const List<String> kTempoMiTimeframeTabs = ['Latest', 'Week', 'M'];

/// Returns the Monday (00:00) of the ISO week containing [date].
DateTime miWeekStartMonday(DateTime date) {
  final day = DateTime(date.year, date.month, date.day);
  return day.subtract(Duration(days: day.weekday - 1));
}

/// Formats the header/hero date label cleanly:
/// - Latest (`0`): `MMMM d, yyyy` (e.g., `December 18, 2026`)
/// - Week (`1`): `MMM d – d, yyyy` (same month) or `MMM d – MMM d, yyyy`
/// - M (`2`): `MMMM yyyy` (e.g., `December 2026`)
String miFormatPeriodLabel(DateTime anchorDate, int tabIndex) {
  final day = DateTime(anchorDate.year, anchorDate.month, anchorDate.day);
  if (tabIndex == 1) {
    final mon = miWeekStartMonday(day);
    final sun = mon.add(const Duration(days: 6));
    if (mon.year == sun.year && mon.month == sun.month) {
      return '${DateFormat('MMM d').format(mon)} – ${DateFormat('d, yyyy').format(sun)}';
    }
    return '${DateFormat('MMM d').format(mon)} – ${DateFormat('MMM d, yyyy').format(sun)}';
  }
  if (tabIndex == 2) {
    return DateFormat('MMMM yyyy').format(day);
  }
  return DateFormat('MMMM d, yyyy').format(day);
}

/// Returns the dynamic summary card title for [tabIndex].
String miSummaryTitleForTab(int tabIndex) {
  return switch (tabIndex) {
    1 => 'Weekly summary',
    2 => 'Monthly summary',
    _ => 'Daily summary',
  };
}

/// Resolves a Mi Fitness-style device label (`Ken ji's REDMI K90 Pro Max` or
/// `Athlete's Phone`) using the active profile name and detected Android hardware.
String miResolveDataSourceLabel(String? profileName) {
  final cleanName = (profileName ?? '').trim();
  final hw = DevicePerformanceService.instance.profile;
  final rawModel = hw.deviceModel.trim();
  final rawMfg = hw.manufacturer.trim();

  String deviceLabel;
  if (rawModel.isNotEmpty) {
    if (rawMfg.isNotEmpty &&
        !rawModel.toLowerCase().startsWith(rawMfg.toLowerCase())) {
      deviceLabel = '$rawMfg $rawModel';
    } else {
      deviceLabel = rawModel;
    }
  } else {
    deviceLabel = 'Phone';
  }

  if (cleanName.isEmpty) {
    return deviceLabel == 'Phone' ? 'This device' : deviceLabel;
  }
  final possessive = cleanName.endsWith('s') || cleanName.endsWith('S')
      ? "$cleanName'"
      : "$cleanName's";
  return '$possessive $deviceLabel';
}

/// Single bar entry in [TempoMiBarChart].
@immutable
class TempoMiChartBar {
  final double value;
  final String xLabel;
  final String inspectSubtitle;
  final String inspectValue;

  const TempoMiChartBar({
    required this.value,
    required this.xLabel,
    required this.inspectSubtitle,
    required this.inspectValue,
  });
}

/// Single metric cell inside [TempoMiSummaryCard].
@immutable
class TempoMiSummaryItem {
  final String value;
  final String unit;
  final String label;
  final bool showInfoIcon;
  final bool showEditChevron;
  final VoidCallback? onTap;

  const TempoMiSummaryItem({
    required this.value,
    required this.unit,
    required this.label,
    this.showInfoIcon = false,
    this.showEditChevron = false,
    this.onTap,
  });
}

/// Unified Mi Fitness-inspired metric detail layout shared across Steps,
/// Calories, Active time, Waist, Sleep, Water, and Weight.
class TempoMiMetricScaffold extends StatefulWidget {
  final String title;
  final Color accentColor;
  final int selectedTab;
  final ValueChanged<int> onTabChanged;
  final DateTime anchorDate;
  final GlobalKey dateButtonKey;
  final VoidCallback onPickDate;
  final List<Widget> trailingActions;

  final String heroValue;
  final String heroUnit;
  final String heroSubtitle;

  final List<TempoMiChartBar> bars;
  final List<({int index, String label})> xAxisTicks;
  final bool autoScaleMin;
  final bool integerYAxis;
  final double defaultMaxY;

  final List<TempoMiSummaryItem> summaryItems;
  final List<Widget> extraCards;
  final AboutMetricContent aboutContent;
  final String dataSourceLabel;
  final bool loading;

  const TempoMiMetricScaffold({
    super.key,
    required this.title,
    required this.accentColor,
    required this.selectedTab,
    required this.onTabChanged,
    required this.anchorDate,
    required this.dateButtonKey,
    required this.onPickDate,
    this.trailingActions = const [],
    required this.heroValue,
    required this.heroUnit,
    required this.heroSubtitle,
    required this.bars,
    required this.xAxisTicks,
    this.autoScaleMin = false,
    this.integerYAxis = true,
    this.defaultMaxY = 4,
    required this.summaryItems,
    this.extraCards = const [],
    required this.aboutContent,
    required this.dataSourceLabel,
    this.loading = false,
  });

  @override
  State<TempoMiMetricScaffold> createState() => _TempoMiMetricScaffoldState();
}

class _TempoMiMetricScaffoldState extends State<TempoMiMetricScaffold> {
  final GlobalKey _aboutCardKey = GlobalKey();
  int? _selectedBarIndex;

  @override
  void didUpdateWidget(covariant TempoMiMetricScaffold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedTab != widget.selectedTab ||
        oldWidget.anchorDate != widget.anchorDate ||
        oldWidget.bars.length != widget.bars.length) {
      _selectedBarIndex = null;
    }
  }

  void _openAbout() {
    HapticFeedback.selectionClick();
    pushTempoMorphRoute<void>(
      context: context,
      sourceKey: _aboutCardKey,
      sourceBorderRadius: 20,
      builder: (_) => AboutMetricScreen(content: widget.aboutContent),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final inspected = (_selectedBarIndex != null &&
            _selectedBarIndex! >= 0 &&
            _selectedBarIndex! < widget.bars.length)
        ? widget.bars[_selectedBarIndex!]
        : null;

    final displayValue = inspected?.inspectValue ?? widget.heroValue;
    final displaySubtitle = inspected?.inspectSubtitle ?? widget.heroSubtitle;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // 1. Header: Back | Centered Title + Tappable Date Range | Actions
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
              child: SizedBox(
                height: 50,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TempoGlassCircleButton(
                        icon: TempoBackChevron(color: c.textPrimary, size: 22),
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).pop(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 62),
                      child: GestureDetector(
                        key: widget.dateButtonKey,
                        behavior: HitTestBehavior.opaque,
                        onTap: widget.onPickDate,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.title,
                              textAlign: TextAlign.center,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 18,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.35,
                              ),
                            ),
                            const SizedBox(height: 1),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                // Mirrors the trailing 2px gap + 18px dropdown
                                // chevron so the date text itself sits visually
                                // centered directly beneath the title.
                                const SizedBox(width: 20),
                                Flexible(
                                  child: Text(
                                    miFormatPeriodLabel(
                                      widget.anchorDate,
                                      widget.selectedTab,
                                    ),
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 2),
                                Icon(
                                  Icons.arrow_drop_down_rounded,
                                  size: 18,
                                  color: c.textSecondary,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                    if (widget.trailingActions.isNotEmpty)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: widget.trailingActions,
                        ),
                      ),
                  ],
                ),
              ),
            ),

            // 2. 3-Tab Switcher: Latest | Week | M
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 18, 10),
              child: BitChordSegmentedSlider(
                labels: kTempoMiTimeframeTabs,
                selectedIndex: widget.selectedTab.clamp(0, 2),
                height: 42,
                onChanged: (idx) {
                  setState(() => _selectedBarIndex = null);
                  widget.onTabChanged(idx);
                },
              ),
            ),

            // 3. Scrollable Body: Borderless Hero + Centered Bar Chart + Cards
            Expanded(
              child: widget.loading
                  ? const Center(child: CupertinoActivityIndicator())
                  : ListView(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: EdgeInsets.fromLTRB(18, 6, 18, bottomPad + 28),
                      children: [
                        // Borderless Hero Readout aligned with centered chart inset
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.baseline,
                                textBaseline: TextBaseline.alphabetic,
                                children: [
                                  Flexible(
                                    child: Text(
                                      displayValue,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 34,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: -1.0,
                                        height: 1.08,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  if (widget.heroUnit.isNotEmpty) ...[
                                    const SizedBox(width: 6),
                                    Text(
                                      widget.heroUnit,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                              const SizedBox(height: 5),
                              Text(
                                displaySubtitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textTertiary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),

                        // Full-width borderless Mi Fitness bar chart
                        TempoMiBarChart(
                          bars: widget.bars,
                          xAxisTicks: widget.xAxisTicks,
                          accentColor: widget.accentColor,
                          selectedIndex: _selectedBarIndex,
                          autoScaleMin: widget.autoScaleMin,
                          integerYAxis: widget.integerYAxis,
                          defaultMaxY: widget.defaultMaxY,
                          onSelectBar: (idx) {
                            if (idx != _selectedBarIndex) {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedBarIndex = idx);
                            }
                          },
                        ),
                        const SizedBox(height: 18),

                        // Daily / Weekly / Monthly Summary Card
                        TempoMiSummaryCard(
                          title: miSummaryTitleForTab(widget.selectedTab),
                          accentColor: widget.accentColor,
                          items: widget.summaryItems,
                        ),

                        // Optional metric-specific cards (e.g. Live step counter, Water quick-add)
                        for (final card in widget.extraCards) ...[
                          const SizedBox(height: 12),
                          card,
                        ],

                        const SizedBox(height: 12),

                        // About / Learn more link card -> Full-screen AboutMetricScreen
                        TempoMiAboutLinkCard(
                          cardKey: _aboutCardKey,
                          label: widget.aboutContent.linkLabel,
                          onTap: _openAbout,
                        ),

                        const SizedBox(height: 12),

                        // Data source card
                        TempoMiDataSourceCard(
                          accentColor: widget.accentColor,
                          deviceLabel: widget.dataSourceLabel,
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

/// Mi Fitness-style rounded-top vertical bar chart with 4 faint horizontal
/// gridlines, right-aligned Y-axis ticks, and interactive tap/scrub inspection.
class TempoMiBarChart extends StatelessWidget {
  final List<TempoMiChartBar> bars;
  final List<({int index, String label})> xAxisTicks;
  final Color accentColor;
  final int? selectedIndex;
  final bool autoScaleMin;
  final bool integerYAxis;
  final double defaultMaxY;
  final ValueChanged<int?> onSelectBar;

  const TempoMiBarChart({
    super.key,
    required this.bars,
    required this.xAxisTicks,
    required this.accentColor,
    required this.selectedIndex,
    required this.autoScaleMin,
    required this.integerYAxis,
    required this.defaultMaxY,
    required this.onSelectBar,
  });

  static ({double minY, double maxY}) computeAxisBounds({
    required List<TempoMiChartBar> bars,
    required bool autoScaleMin,
    required double defaultMaxY,
    required bool integerYAxis,
  }) {
    final positives = bars.where((b) => b.value > 0).map((b) => b.value).toList();
    if (positives.isEmpty) {
      return (minY: 0, maxY: defaultMaxY <= 0 ? 4 : defaultMaxY);
    }

    final rawMax = positives.reduce(math.max);
    final rawMin = positives.reduce(math.min);

    if (autoScaleMin && rawMin > 0) {
      final span = math.max(rawMax - rawMin, rawMax * 0.04).clamp(1.0, 40.0);
      final pad = span * 0.45;
      final floorMin = math.max(0.0, (rawMin - pad).floorToDouble());
      final ceilMax = (rawMax + pad).ceilToDouble();
      final niceSpan = _niceStep((ceilMax - floorMin) / 4.0) * 4.0;
      return (minY: floorMin, maxY: floorMin + math.max(niceSpan, 4.0));
    }

    if (rawMax <= 4 && integerYAxis) {
      return (minY: 0, maxY: 4);
    }
    final step = _niceStep(rawMax / 4.0);
    final niceMax = step * 4.0;
    return (minY: 0, maxY: math.max(niceMax, defaultMaxY > 0 ? 1 : 4));
  }

  static double _niceStep(double rough) {
    if (rough <= 0) return 1;
    final exp = math.pow(10, (math.log(rough) / math.ln10).floor()).toDouble();
    final frac = rough / exp;
    final double niceFrac;
    if (frac <= 1.0) {
      niceFrac = 1.0;
    } else if (frac <= 1.2) {
      niceFrac = 1.2;
    } else if (frac <= 1.5) {
      niceFrac = 1.5;
    } else if (frac <= 2.0) {
      niceFrac = 2.0;
    } else if (frac <= 2.5) {
      niceFrac = 2.5;
    } else if (frac <= 3.0) {
      niceFrac = 3.0;
    } else if (frac <= 4.0) {
      niceFrac = 4.0;
    } else if (frac <= 5.0) {
      niceFrac = 5.0;
    } else if (frac <= 8.0) {
      niceFrac = 8.0;
    } else {
      niceFrac = 10.0;
    }
    return niceFrac * exp;
  }

  static String formatTick(double v, {required bool integerYAxis}) {
    if (v.abs() < 0.0001) return '0';
    if (integerYAxis || (v - v.roundToDouble()).abs() < 0.01) {
      return NumberFormat('#,###').format(v.round());
    }
    return v.toStringAsFixed(1);
  }

  int? _hitTestIndex(double localDx, double plotLeft, double plotWidth) {
    if (bars.isEmpty || plotWidth <= 0) return null;
    final relDx = localDx - plotLeft;
    if (relDx < 0 || relDx > plotWidth) return null;
    final idx =
        ((relDx / plotWidth) * bars.length).floor().clamp(0, bars.length - 1);
    return idx;
  }

  double _measureMaxYAxisLabelWidth(double minY, double maxY) {
    final range = math.max(0.0001, maxY - minY);
    double widest = 14.0;
    for (int i = 0; i <= 4; i++) {
      final tickText = formatTick(
        minY + (i / 4.0) * range,
        integerYAxis: integerYAxis,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: tickText,
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w500,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout();
      if (tp.width > widest) widest = tp.width;
    }
    return widest;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bounds = computeAxisBounds(
      bars: bars,
      autoScaleMin: autoScaleMin,
      defaultMaxY: defaultMaxY,
      integerYAxis: integerYAxis,
    );
    const xAxisHeight = 24.0;
    const chartHeight = 216.0;
    final maxTickWidth = _measureMaxYAxisLabelWidth(bounds.minY, bounds.maxY);
    final yAxisWidth = (maxTickWidth + 10.0).clamp(22.0, 44.0);
    // Center the visual chart block symmetrically inside the column width
    // by giving the left side a clean balanced inset matching the right gutter.
    final plotLeft = math.min(18.0, (yAxisWidth * 0.45).clamp(8.0, 18.0));

    return LayoutBuilder(
      builder: (context, constraints) {
        final plotWidth =
            math.max(60.0, constraints.maxWidth - plotLeft - yAxisWidth);

        void handleTouch(double dx, {bool toggleIfSame = false}) {
          final hit = _hitTestIndex(dx, plotLeft, plotWidth);
          if (hit == null) return;
          if (toggleIfSame && hit == selectedIndex) {
            onSelectBar(null);
          } else {
            onSelectBar(hit);
          }
        }

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) => handleTouch(d.localPosition.dx, toggleIfSame: true),
          onHorizontalDragStart: (d) => handleTouch(d.localPosition.dx),
          onHorizontalDragUpdate: (d) => handleTouch(d.localPosition.dx),
          child: SizedBox(
            height: chartHeight,
            width: constraints.maxWidth,
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _TempoMiBarChartPainter(
                  bars: bars,
                  xAxisTicks: xAxisTicks,
                  accentColor: accentColor,
                  selectedIndex: selectedIndex,
                  minY: bounds.minY,
                  maxY: bounds.maxY,
                  integerYAxis: integerYAxis,
                  plotLeft: plotLeft,
                  yAxisWidth: yAxisWidth,
                  xAxisHeight: xAxisHeight,
                  gridColor: c.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.07),
                  frameColor: c.isDark
                      ? Colors.white.withValues(alpha: 0.09)
                      : Colors.black.withValues(alpha: 0.08),
                  labelColor: c.textTertiary,
                  selectedLabelColor: c.textPrimary,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TempoMiBarChartPainter extends CustomPainter {
  final List<TempoMiChartBar> bars;
  final List<({int index, String label})> xAxisTicks;
  final Color accentColor;
  final int? selectedIndex;
  final double minY;
  final double maxY;
  final bool integerYAxis;
  final double plotLeft;
  final double yAxisWidth;
  final double xAxisHeight;
  final Color gridColor;
  final Color frameColor;
  final Color labelColor;
  final Color selectedLabelColor;

  _TempoMiBarChartPainter({
    required this.bars,
    required this.xAxisTicks,
    required this.accentColor,
    required this.selectedIndex,
    required this.minY,
    required this.maxY,
    required this.integerYAxis,
    required this.plotLeft,
    required this.yAxisWidth,
    required this.xAxisHeight,
    required this.gridColor,
    required this.frameColor,
    required this.labelColor,
    required this.selectedLabelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const topPad = 8.0;
    final plotWidth = math.max(1.0, size.width - plotLeft - yAxisWidth);
    final plotHeight = math.max(1.0, size.height - xAxisHeight - topPad);
    final plotRect = Rect.fromLTWH(plotLeft, topPad, plotWidth, plotHeight);

    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 0.8;

    final framePaint = Paint()
      ..color = frameColor
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;

    // Subtle outer plot border + 4 horizontal gridlines
    canvas.drawRect(plotRect, framePaint);

    final range = math.max(0.0001, maxY - minY);
    for (int i = 0; i <= 4; i++) {
      final frac = i / 4.0;
      final y = plotRect.bottom - frac * plotRect.height;
      if (i > 0 && i < 4) {
        canvas.drawLine(
          Offset(plotRect.left, y),
          Offset(plotRect.right, y),
          gridPaint,
        );
      }

      final tickVal = minY + frac * range;
      final tickText = TempoMiBarChart.formatTick(
        tickVal,
        integerYAxis: integerYAxis,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: tickText,
          style: TextStyle(
            color: labelColor,
            fontSize: 11,
            fontWeight: FontWeight.w500,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      )..layout(maxWidth: yAxisWidth - 6);
      tp.paint(
        canvas,
        Offset(
          plotRect.right + 8,
          (y - tp.height / 2).clamp(0.0, size.height - xAxisHeight - tp.height),
        ),
      );
    }

    // Bars
    if (bars.isNotEmpty) {
      final slotW = plotRect.width / bars.length;
      final double barW;
      if (bars.length <= 7) {
        barW = math.min(12.0, slotW * 0.28).clamp(5.0, 12.0);
      } else if (bars.length <= 24) {
        barW = math.min(5.0, slotW * 0.42).clamp(2.5, 5.0);
      } else {
        barW = math.min(5.5, slotW * 0.52).clamp(2.2, 5.5);
      }

      for (int i = 0; i < bars.length; i++) {
        final v = bars[i].value;
        if (v <= 0) continue;

        final norm = ((v - minY) / range).clamp(0.0, 1.0);
        final barH = math.max(3.5, norm * plotRect.height);
        final cx = plotRect.left + (i + 0.5) * slotW;
        final rect = Rect.fromLTWH(
          cx - barW / 2,
          plotRect.bottom - barH,
          barW,
          barH,
        );

        final isSelected = selectedIndex == i;
        final hasSelection = selectedIndex != null;
        final paint = Paint()
          ..color = hasSelection && !isSelected
              ? accentColor.withValues(alpha: 0.34)
              : accentColor
          ..style = PaintingStyle.fill;

        final radius = Radius.circular(barW * 0.5);
        canvas.drawRRect(
          RRect.fromRectAndCorners(
            rect,
            topLeft: radius,
            topRight: radius,
          ),
          paint,
        );

        if (isSelected) {
          final guidePaint = Paint()
            ..color = accentColor.withValues(alpha: 0.25)
            ..strokeWidth = 1.0;
          canvas.drawLine(
            Offset(cx, plotRect.top),
            Offset(cx, rect.top),
            guidePaint,
          );
        }
      }
    }

    // X-axis tick labels
    if (xAxisTicks.isNotEmpty && bars.isNotEmpty) {
      final slotW = plotRect.width / bars.length;
      final count = xAxisTicks.length;
      for (int t = 0; t < count; t++) {
        final tick = xAxisTicks[t];
        final isSelectedTick =
            selectedIndex != null && tick.index == selectedIndex;
        final tp = TextPainter(
          text: TextSpan(
            text: tick.label,
            style: TextStyle(
              color: isSelectedTick ? selectedLabelColor : labelColor,
              fontSize: 11.5,
              fontWeight: isSelectedTick ? FontWeight.w700 : FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          textDirection: ui.TextDirection.ltr,
        )..layout();

        double x;
        if (tick.index <= 0 && count <= 5 && bars.length > 7) {
          x = plotRect.left;
        } else if (tick.index >= bars.length && count <= 5 && bars.length > 7) {
          x = plotRect.right - tp.width;
        } else {
          final center = plotRect.left + (tick.index + 0.5) * slotW;
          x = (center - tp.width / 2)
              .clamp(plotRect.left, plotRect.right - tp.width);
        }
        tp.paint(canvas, Offset(x, plotRect.bottom + 8));
      }
    }
  }

  @override
  bool shouldRepaint(covariant _TempoMiBarChartPainter oldDelegate) {
    return oldDelegate.bars != bars ||
        oldDelegate.xAxisTicks != xAxisTicks ||
        oldDelegate.accentColor != accentColor ||
        oldDelegate.selectedIndex != selectedIndex ||
        oldDelegate.minY != minY ||
        oldDelegate.maxY != maxY ||
        oldDelegate.plotLeft != plotLeft ||
        oldDelegate.yAxisWidth != yAxisWidth ||
        oldDelegate.gridColor != gridColor ||
        oldDelegate.labelColor != labelColor;
  }
}

/// Mi Fitness Summary Card with colored circular eye badge, hairline divider,
/// and 2-column tabular metric grid.
class TempoMiSummaryCard extends StatelessWidget {
  final String title;
  final Color accentColor;
  final List<TempoMiSummaryItem> items;

  const TempoMiSummaryCard({
    super.key,
    required this.title,
    required this.accentColor,
    required this.items,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rows = <List<TempoMiSummaryItem>>[];
    for (int i = 0; i < items.length; i += 2) {
      rows.add(items.sublist(i, math.min(i + 2, items.length)));
    }

    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 32,
                height: 32,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.visibility_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.25,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 0.7, color: c.divider),
          const SizedBox(height: 16),
          for (int r = 0; r < rows.length; r++) ...[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: _SummaryMetricCell(item: rows[r][0])),
                const SizedBox(width: 14),
                Expanded(
                  child: rows[r].length > 1
                      ? _SummaryMetricCell(item: rows[r][1])
                      : const SizedBox.shrink(),
                ),
              ],
            ),
            if (r < rows.length - 1) const SizedBox(height: 18),
          ],
        ],
      ),
    );
  }
}

class _SummaryMetricCell extends StatelessWidget {
  final TempoMiSummaryItem item;

  const _SummaryMetricCell({required this.item});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final child = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            Flexible(
              child: Text(
                item.value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.6,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (item.unit.isNotEmpty) ...[
              const SizedBox(width: 4),
              Text(
                item.unit,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            if (item.showInfoIcon) ...[
              const SizedBox(width: 4),
              Icon(
                CupertinoIcons.info_circle,
                size: 14,
                color: c.textTertiary,
              ),
            ] else if (item.showEditChevron) ...[
              const SizedBox(width: 3),
              Icon(
                CupertinoIcons.chevron_right,
                size: 12.5,
                color: c.textTertiary,
              ),
            ],
          ],
        ),
      ],
    );

    if (item.onTap == null) return child;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: item.onTap,
      child: child,
    );
  }
}

/// Clean single-row navigation card (`About calories >`, `Learn more >`, etc.).
class TempoMiAboutLinkCard extends StatelessWidget {
  final GlobalKey? cardKey;
  final String label;
  final VoidCallback onTap;

  const TempoMiAboutLinkCard({
    super.key,
    this.cardKey,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      key: cardKey,
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AppleCard(
        borderRadius: 20,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 18),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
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
    );
  }
}

/// Mi Fitness Data Source card showing overlapping circles icon, aggregation
/// note, hairline divider, and device source row.
class TempoMiDataSourceCard extends StatelessWidget {
  final Color accentColor;
  final String deviceLabel;

  const TempoMiDataSourceCard({
    super.key,
    required this.accentColor,
    required this.deviceLabel,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accentColor,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: SizedBox(
                    width: 18,
                    height: 12,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned(
                          left: 1,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.72),
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                        Positioned(
                          right: 1,
                          child: Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              color: Colors.white,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Data source',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'The data in the chart are obtained by aggregation and calculation of data from the following sources',
                      style: TextStyle(
                        color: c.textTertiary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w400,
                        height: 1.35,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, thickness: 0.7, color: c.divider),
          const SizedBox(height: 14),
          Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: c.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.smartphone_rounded,
                  size: 18,
                  color: c.textPrimary,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  deviceLabel,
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
            ],
          ),
        ],
      ),
    );
  }
}
