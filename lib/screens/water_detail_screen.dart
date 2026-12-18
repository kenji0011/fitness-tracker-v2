import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/goal_completion_service.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/ios_popover_menu.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_metric_date_selector.dart';
import '../widgets/tempo_mi_metric_scaffold.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_toast.dart';
import 'about_metric_screen.dart';
import 'history_calendar_screen.dart';

/// Hydration / Water Intake detail page unified onto Tempo's Mi Fitness layout
/// (`Latest | Week | M`, borderless hero + bar chart, Daily/Weekly/Monthly
/// summary card, Quick Add card, full-screen About water page, and Data source).
class WaterDetailScreen extends StatefulWidget {
  const WaterDetailScreen({super.key});

  @override
  State<WaterDetailScreen> createState() => _WaterDetailScreenState();
}

class _WaterDetailScreenState extends State<WaterDetailScreen> {
  static const Color _waterBlue = Color(0xFF38BDF8);

  final TempoRustDb _db = TempoRustDb.instance;
  final GlobalKey _moreButtonKey = GlobalKey();
  final GlobalKey _dateButtonKey = GlobalKey();

  int _selectedTab = 0; // 0 = Latest, 1 = Week, 2 = M
  DateTime _anchorDate = DateTime.now();
  List<BodyMetricPoint> _allPoints = [];
  int _goalMl = 2500;
  bool _loading = true;
  bool _quickAdding = false;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _anchorDate = DateTime(now.year, now.month, now.day);
    _load();
  }

  String _dayKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  Future<void> _load({bool showLoading = true}) async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (showLoading && _allPoints.isEmpty) {
      setState(() => _loading = true);
    }

    try {
      final results = await Future.wait([
        _db.getBodyMetricHistory(pid, 'water', limit: 2000),
        _db.getSetting('water_goal_ml_$pid'),
      ]);
      if (!mounted) return;

      final pts = (results[0] as List<BodyMetricPoint>)
        ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
      final savedGoal = int.tryParse((results[1] as String?) ?? '');

      setState(() {
        _allPoints = pts;
        _goalMl = (savedGoal != null && savedGoal >= 500 && savedGoal <= 10000)
            ? savedGoal
            : 2500;
        _loading = false;
      });
    } catch (e) {
      debugPrint('Failed to load water history: $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, double> get _dailyTotalsMap {
    final map = <String, double>{};
    for (final pt in _allPoints) {
      final k = _dayKey(pt.recordedAt.toLocal());
      map[k] = (map[k] ?? 0) + pt.value;
    }
    return map;
  }

  Future<void> _quickAddMl(int ml) async {
    if (_quickAdding) return;
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;

    HapticFeedback.lightImpact();
    setState(() => _quickAdding = true);
    final now = DateTime.now();
    try {
      await _db.logBodyMetric(
        profileId: pid,
        metricType: 'water',
        value: ml.toDouble(),
        recordedAt: DateTime(
          _anchorDate.year,
          _anchorDate.month,
          _anchorDate.day,
          now.hour,
          now.minute,
          now.second,
        ),
      );
      provider.notifyDataChanged();
      await _load(showLoading: false);
      if (mounted) {
        showTempoToast(context, '+$ml ml logged');
        if (_dayKey(_anchorDate) == TempoRustDb.todayKey()) {
          await GoalCompletionService.instance.checkAndCelebrate(
            context,
            profileId: pid,
          );
        }
      }
    } catch (e) {
      debugPrint('Failed to quick-add water: $e');
      if (mounted) {
        showTempoToast(context, 'Could not save water intake', isError: true);
      }
    } finally {
      if (mounted) setState(() => _quickAdding = false);
    }
  }

  Future<void> _pickAnchorDate() async {
    HapticFeedback.selectionClick();
    final recordedKeys = _allPoints
        .map((p) => _dayKey(p.recordedAt.toLocal()))
        .toSet();
    final result = await pushTempoMorphRoute<HistoryCalendarSelection>(
      context: context,
      sourceKey: _dateButtonKey,
      sourceBorderRadius: 14,
      builder: (_) => HistoryCalendarScreen(
        initialDate: _anchorDate,
        initialModeIndex: _selectedTab,
        recordedDateKeys: recordedKeys,
        showYearMode: false,
      ),
    );
    if (result != null && mounted) {
      setState(() {
        _anchorDate = DateTime(
          result.date.year,
          result.date.month,
          result.date.day,
        );
        _selectedTab = result.modeIndex.clamp(0, 2);
      });
    }
  }

  Future<void> _openAddCustomWaterSheet() async {
    final ctrl = TextEditingController(text: '250');
    DateTime selectedDate = _anchorDate;

    final savedMl = await showTempoSheet<int>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final mc = AppColors.of(ctx);
          void adjust(int delta) {
            HapticFeedback.selectionClick();
            final cur = int.tryParse(ctrl.text.trim()) ?? 250;
            ctrl.text = (cur + delta).clamp(50, 3000).toString();
            setModalState(() {});
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              math.max(
                    MediaQuery.viewInsetsOf(ctx).bottom,
                    MediaQuery.paddingOf(ctx).bottom,
                  ) +
                  24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: _waterBlue,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        CupertinoIcons.drop_fill,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Add water',
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 19.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.35,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: mc.searchBg,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: mc.cardBorder, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      TempoGlassCircleButton(
                        size: 50,
                        tooltip: 'Decrease water',
                        onPressed: () => adjust(-50),
                        icon: Icon(
                          CupertinoIcons.minus,
                          color: mc.textPrimary,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(
                              controller: ctrl,
                              textAlign: TextAlign.center,
                              keyboardType: TextInputType.number,
                              style: TextStyle(
                                color: mc.textPrimary,
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.7,
                                height: 1.05,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                              decoration: const InputDecoration(
                                isDense: true,
                                filled: false,
                                border: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                contentPadding:
                                    EdgeInsets.symmetric(vertical: 2),
                              ),
                            ),
                            Text(
                              'ml',
                              style: TextStyle(
                                color: mc.textTertiary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      TempoGlassCircleButton(
                        size: 50,
                        tooltip: 'Increase water',
                        onPressed: () => adjust(50),
                        icon: Icon(
                          CupertinoIcons.add,
                          color: mc.textPrimary,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                TempoMetricDateSelector(
                  selectedDate: selectedDate,
                  accentColor: _waterBlue,
                  onDateChanged: (d) => setModalState(() => selectedDate = d),
                ),
                const SizedBox(height: 18),
                TempoBouncyButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    final val = int.tryParse(ctrl.text.trim());
                    if (val == null || val < 50 || val > 5000) {
                      showTempoToast(
                        ctx,
                        'Enter an amount between 50 and 5,000 ml',
                        isError: true,
                      );
                      return;
                    }
                    Navigator.of(ctx).pop(val);
                  },
                  child: const Text('Save water'),
                ),
              ],
            ),
          );
        },
      ),
    );

    ctrl.dispose();
    if (savedMl != null && mounted) {
      final provider = context.read<ActiveProfileProvider>();
      final pid = provider.activeProfileId;
      if (pid == null) return;
      final now = DateTime.now();
      try {
        await _db.logBodyMetric(
          profileId: pid,
          metricType: 'water',
          value: savedMl.toDouble(),
          recordedAt: DateTime(
            selectedDate.year,
            selectedDate.month,
            selectedDate.day,
            now.hour,
            now.minute,
            now.second,
          ),
        );
        provider.notifyDataChanged();
        if (mounted && _dayKey(selectedDate) != _dayKey(_anchorDate)) {
          setState(
            () => _anchorDate = DateTime(
              selectedDate.year,
              selectedDate.month,
              selectedDate.day,
            ),
          );
        }
        await _load(showLoading: false);
        if (mounted) {
          showTempoToast(context, '+$savedMl ml logged');
          if (_dayKey(selectedDate) == TempoRustDb.todayKey()) {
            await GoalCompletionService.instance.checkAndCelebrate(
              context,
              profileId: pid,
            );
          }
        }
      } catch (e) {
        debugPrint('Failed to save custom water intake: $e');
        if (mounted) {
          showTempoToast(context, 'Could not save water intake', isError: true);
        }
      }
    }
  }

  Future<void> _openGoalSheet() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;
    int tempGoal = _goalMl;

    final saved = await showTempoSheet<int>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final mc = AppColors.of(ctx);
          void adjust(int delta) {
            HapticFeedback.selectionClick();
            setModalState(() {
              tempGoal = (tempGoal + delta).clamp(1000, 5000);
            });
          }

          return Padding(
            padding: EdgeInsets.fromLTRB(
              22,
              10,
              22,
              MediaQuery.paddingOf(ctx).bottom + 24,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: const BoxDecoration(
                        color: _waterBlue,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        CupertinoIcons.drop_fill,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Daily water goal',
                            style: TextStyle(
                              color: mc.textPrimary,
                              fontSize: 19.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.35,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Steady daily hydration supports recovery and focus.',
                            style: TextStyle(
                              color: mc.textSecondary,
                              fontSize: 12.5,
                              height: 1.3,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: mc.searchBg,
                    borderRadius: BorderRadius.circular(32),
                    border: Border.all(color: mc.cardBorder, width: 0.8),
                  ),
                  child: Row(
                    children: [
                      TempoGlassCircleButton(
                        size: 50,
                        tooltip: 'Decrease water goal',
                        onPressed: () => adjust(-250),
                        icon: Icon(
                          CupertinoIcons.minus,
                          color: mc.textPrimary,
                          size: 20,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              NumberFormat('#,###').format(tempGoal),
                              style: TextStyle(
                                color: mc.textPrimary,
                                fontSize: 30,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.7,
                                height: 1.05,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            Text(
                              'ml / day',
                              style: TextStyle(
                                color: mc.textTertiary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      TempoGlassCircleButton(
                        size: 50,
                        tooltip: 'Increase water goal',
                        onPressed: () => adjust(250),
                        icon: Icon(
                          CupertinoIcons.add,
                          color: mc.textPrimary,
                          size: 20,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                TempoBouncyButton(
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    Navigator.of(ctx).pop(tempGoal);
                  },
                  child: const Text('Save goal'),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (saved != null && mounted) {
      await _db.setSetting('water_goal_ml_$pid', '$saved');
      if (!mounted) return;
      setState(() => _goalMl = saved);
      showTempoToast(context, 'Water goal updated');
    }
  }

  void _openHistorySheet() {
    HapticFeedback.selectionClick();
    final history = _allPoints.reversed.toList();
    showTempoSheet<void>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        return SizedBox(
          height: MediaQuery.sizeOf(ctx).height * 0.62,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Text(
                  'Water records',
                  style: TextStyle(
                    color: mc.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Divider(height: 1, color: mc.divider),
              Expanded(
                child: history.isEmpty
                    ? Center(
                        child: Text(
                          'No water logs yet. Tap +250 ml to start.',
                          style: TextStyle(
                            color: mc.textSecondary,
                            fontSize: 14,
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: EdgeInsets.fromLTRB(
                          20,
                          16,
                          20,
                          MediaQuery.paddingOf(ctx).bottom + 20,
                        ),
                        itemCount: history.length,
                        separatorBuilder: (_, __) => Padding(
                          padding: const EdgeInsets.symmetric(vertical: 10),
                          child: Divider(height: 1, color: mc.divider),
                        ),
                        itemBuilder: (_, i) {
                          final pt = history[i];
                          return Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      DateFormat('MMMM d, yyyy')
                                          .format(pt.recordedAt.toLocal()),
                                      style: TextStyle(
                                        color: mc.textPrimary,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      DateFormat('h:mm a')
                                          .format(pt.recordedAt.toLocal()),
                                      style: TextStyle(
                                        color: mc.textTertiary,
                                        fontSize: 12.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Text(
                                '+${NumberFormat('#,###').format(pt.value.round())} ml',
                                style: TextStyle(
                                  color: mc.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openMoreMenu() {
    HapticFeedback.selectionClick();
    showTempoPopoverMenu(
      context: context,
      anchorKey: _moreButtonKey,
      anchorIcon: CupertinoIcons.add,
      actions: [
        TempoPopoverAction(
          label: 'Add data',
          onTap: _openAddCustomWaterSheet,
        ),
        TempoPopoverAction(
          label: 'Daily goal',
          onTap: _openGoalSheet,
        ),
        TempoPopoverAction(
          label: 'View records',
          onTap: _openHistorySheet,
        ),
      ],
    );
  }

  ({
    String heroValue,
    String heroUnit,
    String heroSubtitle,
    List<TempoMiChartBar> bars,
    List<({int index, String label})> xAxisTicks,
    List<TempoMiSummaryItem> summaryItems,
    double defaultMaxY,
  }) _buildPeriodData() {
    final fmt = NumberFormat('#,###');
    final periodLabel = miFormatPeriodLabel(_anchorDate, _selectedTab);
    final dailyTotals = _dailyTotalsMap;

    if (_selectedTab == 0) {
      // Latest: 24 hourly buckets for anchorDate
      final targetKey = _dayKey(_anchorDate);
      final hourly = List<double>.filled(24, 0.0);
      double total = 0;
      for (final pt in _allPoints) {
        final local = pt.recordedAt.toLocal();
        if (_dayKey(local) == targetKey) {
          hourly[local.hour.clamp(0, 23)] += pt.value;
          total += pt.value;
        }
      }
      final bars = List<TempoMiChartBar>.generate(24, (h) {
        final v = hourly[h];
        final hh = h.toString().padLeft(2, '0');
        final nextHh = ((h + 1) % 24).toString().padLeft(2, '0');
        return TempoMiChartBar(
          value: v,
          xLabel: '$hh:00',
          inspectSubtitle: '$hh:00 - $nextHh:00',
          inspectValue: '${fmt.format(v.round())} ml',
        );
      });
      final totalInt = total.round();
      final pct = _goalMl > 0 ? ((totalInt / _goalMl) * 100).round() : 0;
      return (
        heroValue: fmt.format(totalInt),
        heroUnit: 'ml',
        heroSubtitle: periodLabel,
        bars: bars,
        xAxisTicks: const [
          (index: 0, label: '00:00'),
          (index: 6, label: '06:00'),
          (index: 12, label: '12:00'),
          (index: 18, label: '18:00'),
          (index: 23, label: '24:00'),
        ],
        summaryItems: [
          TempoMiSummaryItem(
            value: fmt.format(totalInt),
            unit: 'ml',
            label: 'Total',
          ),
          TempoMiSummaryItem(
            value: fmt.format(_goalMl),
            unit: 'ml',
            label: 'Daily goal ($pct%)',
            showEditChevron: true,
            onTap: _openGoalSheet,
          ),
        ],
        defaultMaxY: math.max(500.0, (_goalMl / 4).roundToDouble()),
      );
    }

    if (_selectedTab == 1) {
      // Week: Mon..Sun
      final mon = miWeekStartMonday(_anchorDate);
      const dayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final bars = <TempoMiChartBar>[];
      double sum = 0;
      int loggedDays = 0;
      int goalDays = 0;
      for (int i = 0; i < 7; i++) {
        final d = mon.add(Duration(days: i));
        final v = dailyTotals[_dayKey(d)] ?? 0.0;
        sum += v;
        if (v > 0) loggedDays++;
        if (v >= _goalMl) goalDays++;
        bars.add(
          TempoMiChartBar(
            value: v,
            xLabel: dayLabels[i],
            inspectSubtitle: DateFormat('EEE, MMM d').format(d),
            inspectValue: '${fmt.format(v.round())} ml',
          ),
        );
      }
      final avg = loggedDays > 0 ? (sum / loggedDays).round() : 0;
      return (
        heroValue: fmt.format(sum.round()),
        heroUnit: 'ml',
        heroSubtitle: periodLabel,
        bars: bars,
        xAxisTicks: List.generate(7, (i) => (index: i, label: dayLabels[i])),
        summaryItems: [
          TempoMiSummaryItem(
            value: fmt.format(sum.round()),
            unit: 'ml',
            label: 'Total',
          ),
          TempoMiSummaryItem(
            value: fmt.format(avg),
            unit: 'ml',
            label: 'Average',
          ),
          TempoMiSummaryItem(
            value: '$goalDays/7',
            unit: 'days',
            label: 'Goal reached',
            showEditChevron: true,
            onTap: _openGoalSheet,
          ),
        ],
        defaultMaxY: _goalMl.toDouble(),
      );
    }

    // M: Calendar month
    final daysInMonth =
        DateUtils.getDaysInMonth(_anchorDate.year, _anchorDate.month);
    final bars = <TempoMiChartBar>[];
    double sum = 0;
    int loggedDays = 0;
    for (int d = 1; d <= daysInMonth; d++) {
      final date = DateTime(_anchorDate.year, _anchorDate.month, d);
      final v = dailyTotals[_dayKey(date)] ?? 0.0;
      sum += v;
      if (v > 0) loggedDays++;
      bars.add(
        TempoMiChartBar(
          value: v,
          xLabel: '$d',
          inspectSubtitle: DateFormat('MMM d, yyyy').format(date),
          inspectValue: '${fmt.format(v.round())} ml',
        ),
      );
    }
    final avg = loggedDays > 0 ? (sum / loggedDays).round() : 0;
    final ticks = <({int index, String label})>[
      for (final d in [1, 6, 11, 16, 21, 26])
        if (d <= daysInMonth) (index: d - 1, label: '$d'),
    ];
    return (
      heroValue: fmt.format(sum.round()),
      heroUnit: 'ml',
      heroSubtitle: periodLabel,
      bars: bars,
      xAxisTicks: ticks,
      summaryItems: [
        TempoMiSummaryItem(
          value: fmt.format(sum.round()),
          unit: 'ml',
          label: 'Total',
        ),
        TempoMiSummaryItem(
          value: fmt.format(avg),
          unit: 'ml',
          label: 'Average',
        ),
        TempoMiSummaryItem(
          value: fmt.format(_goalMl),
          unit: 'ml',
          label: 'Daily goal',
          showEditChevron: true,
          onTap: _openGoalSheet,
        ),
      ],
      defaultMaxY: _goalMl.toDouble(),
    );
  }

  Widget _buildQuickAddCard(AppColors c) {
    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: const BoxDecoration(
                  color: _waterBlue,
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  CupertinoIcons.drop_fill,
                  color: Colors.white,
                  size: 16,
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Text(
                  'Quick add',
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
              Text(
                DateFormat('MM/dd').format(_anchorDate),
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              for (final ml in [250, 500, 750]) ...[
                Expanded(
                  child: Material(
                    color: _waterBlue.withValues(
                      alpha: c.isDark ? 0.18 : 0.12,
                    ),
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _quickAdding ? null : () => _quickAddMl(ml),
                      child: SizedBox(
                        height: 44,
                        child: Center(
                          child: Text(
                            '+$ml ml',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _waterBlue,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              fontFeatures: [FontFeature.tabularFigures()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (ml != 750) const SizedBox(width: 10),
              ],
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profile = context.watch<ActiveProfileProvider>().activeProfile;
    final period = _buildPeriodData();

    return TempoMiMetricScaffold(
      title: 'Water',
      accentColor: _waterBlue,
      selectedTab: _selectedTab,
      onTabChanged: (idx) => setState(() => _selectedTab = idx),
      anchorDate: _anchorDate,
      dateButtonKey: _dateButtonKey,
      onPickDate: _pickAnchorDate,
      trailingActions: [
        TempoGlassCircleButton(
          key: _moreButtonKey,
          tooltip: 'Quick actions',
          icon: Icon(
            CupertinoIcons.add,
            size: 22,
            color: c.textPrimary,
          ),
          onPressed: _openMoreMenu,
        ),
      ],
      heroValue: period.heroValue,
      heroUnit: period.heroUnit,
      heroSubtitle: period.heroSubtitle,
      bars: period.bars,
      xAxisTicks: period.xAxisTicks,
      defaultMaxY: period.defaultMaxY,
      summaryItems: period.summaryItems,
      extraCards: [_buildQuickAddCard(c)],
      aboutContent: AboutMetricContent.water,
      dataSourceLabel: miResolveDataSourceLabel(profile?.displayName),
      loading: _loading,
    );
  }
}
