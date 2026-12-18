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
import 'about_metric_screen.dart';
import 'history_calendar_screen.dart';

/// Sleep detail screen unified onto Tempo's Mi Fitness metric layout
/// (`Latest | Week | M`, borderless hero + bar chart, Daily/Weekly/Monthly
/// summary card, full-screen About sleep page, and Data source card).
class SleepDetailScreen extends StatefulWidget {
  const SleepDetailScreen({super.key});

  @override
  State<SleepDetailScreen> createState() => _SleepDetailScreenState();
}

class _SleepDetailScreenState extends State<SleepDetailScreen> {
  static const Color _sleepPurple = Color(0xFF6B63F6);

  final TempoRustDb _db = TempoRustDb.instance;
  final GlobalKey _moreButtonKey = GlobalKey();
  final GlobalKey _dateButtonKey = GlobalKey();

  int _selectedTab = 0; // 0 = Latest, 1 = Week, 2 = M
  DateTime _anchorDate = DateTime.now();
  List<BodyMetricPoint> _allPoints = [];
  double _goalHours = 8.0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _anchorDate = DateTime(now.year, now.month, now.day);
    _load();
  }

  String _dayKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  Future<void> _load() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (_allPoints.isEmpty) setState(() => _loading = true);

    final results = await Future.wait([
      _db.getBodyMetricHistory(pid, 'sleep', limit: 365),
      _db.getSetting('sleep_goal_hrs_$pid'),
    ]);
    if (!mounted) return;

    final pts = (results[0] as List<BodyMetricPoint>)
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final savedGoal = double.tryParse((results[1] as String?) ?? '');

    setState(() {
      _allPoints = pts;
      _goalHours = (savedGoal != null && savedGoal >= 4.0 && savedGoal <= 12.0)
          ? savedGoal
          : 8.0;
      _loading = false;
    });
  }

  Map<String, BodyMetricPoint> get _latestByDay {
    final map = <String, BodyMetricPoint>{};
    for (final p in _allPoints) {
      map[_dayKey(p.recordedAt.toLocal())] = p;
    }
    return map;
  }

  double _currentSleep(LocalProfile? profile) {
    final exact = _latestByDay[_dayKey(_anchorDate)];
    if (exact != null) return exact.value;
    if (_allPoints.isEmpty) return profile?.sleepHours ?? 0.0;
    return 0.0;
  }

  String _sleepLevel(double hrs) {
    if (hrs <= 0) return '--';
    if (hrs < 6.0) return 'Short';
    if (hrs < 7.0) return 'Fair';
    if (hrs <= 9.0) return 'Optimal';
    return 'Long';
  }

  String _sleepAdvice(double hrs) {
    if (hrs <= 0) {
      return 'Log your nightly sleep to track recovery quality and consistency over time.';
    }
    if (hrs < 6.0) {
      return 'Under 6 hours can slow muscle recovery and focus. Aim for an earlier wind-down tonight.';
    }
    if (hrs < 7.0) {
      return 'Slightly below optimal recovery. Adding 30–60 minutes helps boost energy and training output.';
    }
    if (hrs <= 9.0) {
      return 'Great recovery window. Maintaining a steady sleep schedule supports peak performance.';
    }
    return 'Extended sleep can reflect deep recovery after heavy training or accumulated fatigue.';
  }

  String _formatHoursMinutes(double hrs) {
    final totalMins = (hrs * 60).round();
    final h = totalMins ~/ 60;
    final m = totalMins % 60;
    if (m == 0) return '${h}h';
    return '${h}h ${m}m';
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

  Future<void> _openAddSleepSheet() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    final profile = context.read<ActiveProfileProvider>().activeProfile;
    if (pid == null) return;

    double initialVal = _currentSleep(profile);
    if (initialVal <= 0) initialVal = _goalHours;

    final ctrl = TextEditingController(text: initialVal.toStringAsFixed(1));
    DateTime selectedDate = _anchorDate;

    final saved = await showTempoSheet<bool>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final mc = AppColors.of(ctx);
            void adjust(double delta) {
              HapticFeedback.selectionClick();
              final cur = double.tryParse(ctrl.text.trim()) ?? initialVal;
              final next = (cur + delta).clamp(0.5, 16.0);
              ctrl.text = next.toStringAsFixed(1);
              setModalState(() {});
            }

            return Padding(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                MediaQuery.viewInsetsOf(ctx).bottom + 24,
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
                          color: _sleepPurple,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          CupertinoIcons.bed_double_fill,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Add sleep',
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
                          tooltip: 'Decrease sleep',
                          onPressed: () => adjust(-0.5),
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
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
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
                                'hrs',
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
                          tooltip: 'Increase sleep',
                          onPressed: () => adjust(0.5),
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
                    accentColor: _sleepPurple,
                    onDateChanged: (d) =>
                        setModalState(() => selectedDate = d),
                  ),
                  const SizedBox(height: 18),
                  TempoBouncyButton(
                    onPressed: () async {
                      HapticFeedback.lightImpact();
                      final val = double.tryParse(ctrl.text.trim());
                      if (val == null || val < 0.5 || val > 24.0) return;
                      final now = DateTime.now();
                      final recorded = DateTime(
                        selectedDate.year,
                        selectedDate.month,
                        selectedDate.day,
                        now.hour,
                        now.minute,
                      );
                      await _db.logBodyMetric(
                        profileId: pid,
                        metricType: 'sleep',
                        value: val,
                        recordedAt: recorded,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    },
                    child: const Text('Save sleep'),
                  ),
                ],
              ),
            );
          },
        );
      },
    );

    ctrl.dispose();
    if (saved == true && mounted) {
      await context.read<ActiveProfileProvider>().refreshProfiles();
      await _load();
      if (mounted && _dayKey(selectedDate) == TempoRustDb.todayKey()) {
        await GoalCompletionService.instance.checkAndCelebrate(
          context,
          profileId: pid,
        );
      }
    }
  }

  Future<void> _openSleepGoalSheet() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;
    double tempGoal = _goalHours;

    final saved = await showTempoSheet<double>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final mc = AppColors.of(ctx);
          void adjust(double delta) {
            HapticFeedback.selectionClick();
            setModalState(() {
              tempGoal = (tempGoal + delta).clamp(4.0, 12.0);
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
                        color: _sleepPurple,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        CupertinoIcons.moon_stars_fill,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Sleep goal',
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
                        tooltip: 'Decrease sleep goal',
                        onPressed: () => adjust(-0.5),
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
                              tempGoal.toStringAsFixed(1),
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
                              'hrs / night',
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
                        tooltip: 'Increase sleep goal',
                        onPressed: () => adjust(0.5),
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
      await _db.setSetting('sleep_goal_hrs_$pid', saved.toStringAsFixed(1));
      if (!mounted) return;
      setState(() => _goalHours = saved);
    }
  }

  void _openSleepQualityPopup(double currentHours) {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    showTempoSheet<void>(
      context: context,
      backgroundColor: c.isDark ? const Color(0xFF141416) : c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        return Padding(
          padding: EdgeInsets.fromLTRB(
            22,
            10,
            22,
            MediaQuery.paddingOf(ctx).bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          currentHours > 0
                              ? _formatHoursMinutes(currentHours)
                              : '--',
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 28,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Duration',
                          style: TextStyle(
                            color: mc.textTertiary,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(
                    width: 1,
                    height: 42,
                    margin: const EdgeInsets.symmetric(horizontal: 18),
                    color: mc.divider,
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _sleepLevel(currentHours),
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 26,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Recovery',
                          style: TextStyle(
                            color: mc.textTertiary,
                            fontSize: 13.5,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Divider(height: 1, color: mc.divider),
              const SizedBox(height: 14),
              Text(
                _sleepAdvice(currentHours),
                style: TextStyle(
                  color: mc.textSecondary,
                  fontSize: 14,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 18),
              TempoLiquidButton(
                primary: false,
                height: 48,
                borderRadius: 999,
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(
                  'Close',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  void _openRecordsSheet() {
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
                  'Sleep records',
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
                          'No sleep logs yet. Tap + to add a night.',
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
                                child: Text(
                                  DateFormat('MMMM d, yyyy')
                                      .format(pt.recordedAt.toLocal()),
                                  style: TextStyle(
                                    color: mc.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '${pt.value.toStringAsFixed(1)} hrs',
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
          onTap: _openAddSleepSheet,
        ),
        TempoPopoverAction(
          label: 'Sleep goal',
          onTap: _openSleepGoalSheet,
        ),
        TempoPopoverAction(
          label: 'View records',
          onTap: _openRecordsSheet,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profile = context.watch<ActiveProfileProvider>().activeProfile;
    final dayMap = _latestByDay;

    late final List<TempoMiChartBar> bars;
    late final List<({int index, String label})> xTicks;
    late final String heroVal;
    late final List<TempoMiSummaryItem> summaryItems;

    if (_selectedTab == 0) {
      final anchorKey = _dayKey(_anchorDate);
      final hourly = List<double>.filled(24, 0);
      for (final p in _allPoints) {
        final local = p.recordedAt.toLocal();
        if (_dayKey(local) == anchorKey) {
          hourly[local.hour] = p.value;
        }
      }
      final curHrs = _currentSleep(profile);
      bars = List.generate(24, (h) {
        final hh = h.toString().padLeft(2, '0');
        final v = hourly[h];
        return TempoMiChartBar(
          value: v,
          xLabel: '$hh:00',
          inspectSubtitle:
              '${DateFormat('MM/dd/yyyy').format(_anchorDate)} · $hh:00',
          inspectValue: v > 0 ? v.toStringAsFixed(1) : '0.0',
        );
      });
      xTicks = const [
        (index: 0, label: '00:00'),
        (index: 6, label: '06:00'),
        (index: 12, label: '12:00'),
        (index: 18, label: '18:00'),
        (index: 24, label: '24:00'),
      ];
      heroVal = curHrs > 0 ? curHrs.toStringAsFixed(1) : '0.0';
      summaryItems = [
        TempoMiSummaryItem(
          value: curHrs > 0 ? curHrs.toStringAsFixed(1) : '--',
          unit: 'hrs',
          label: 'Duration',
          showInfoIcon: true,
          onTap: () => _openSleepQualityPopup(curHrs),
        ),
        TempoMiSummaryItem(
          value: _goalHours.toStringAsFixed(1),
          unit: 'hrs',
          label: 'Sleep goal',
          showEditChevron: true,
          onTap: _openSleepGoalSheet,
        ),
      ];
    } else {
      final List<DateTime> dates;
      if (_selectedTab == 1) {
        final mon = miWeekStartMonday(_anchorDate);
        dates = List.generate(7, (i) => mon.add(Duration(days: i)));
        const wkLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
        xTicks = List.generate(7, (i) => (index: i, label: wkLabels[i]));
      } else {
        final daysInMonth =
            DateUtils.getDaysInMonth(_anchorDate.year, _anchorDate.month);
        dates = List.generate(
          daysInMonth,
          (i) => DateTime(_anchorDate.year, _anchorDate.month, i + 1),
        );
        xTicks = [
          const (index: 0, label: '1'),
          const (index: 7, label: '8'),
          const (index: 14, label: '15'),
          const (index: 21, label: '22'),
          (index: daysInMonth - 1, label: '$daysInMonth'),
        ];
      }

      bars = [];
      double sum = 0;
      int logged = 0;
      for (final d in dates) {
        final v = dayMap[_dayKey(d)]?.value ?? 0;
        if (v > 0) {
          sum += v;
          logged++;
        }
        bars.add(
          TempoMiChartBar(
            value: v,
            xLabel: _selectedTab == 1 ? DateFormat('EEE').format(d) : '${d.day}',
            inspectSubtitle: DateFormat('MM/dd/yyyy').format(d),
            inspectValue: v > 0 ? v.toStringAsFixed(1) : '0.0',
          ),
        );
      }

      final avg = logged > 0 ? sum / logged : 0.0;
      heroVal = avg > 0 ? avg.toStringAsFixed(1) : '0.0';
      summaryItems = [
        TempoMiSummaryItem(
          value: avg > 0 ? avg.toStringAsFixed(1) : '--',
          unit: 'hrs',
          label: 'Average',
        ),
        TempoMiSummaryItem(
          value: '$logged',
          unit: logged == 1 ? 'night' : 'nights',
          label: 'Nights logged',
        ),
      ];
    }

    return TempoMiMetricScaffold(
      title: 'Sleep',
      accentColor: _sleepPurple,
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
      heroValue: heroVal,
      heroUnit: 'hrs',
      heroSubtitle: miFormatPeriodLabel(_anchorDate, _selectedTab),
      bars: bars,
      xAxisTicks: xTicks,
      integerYAxis: false,
      defaultMaxY: 10,
      summaryItems: summaryItems,
      aboutContent: AboutMetricContent.sleep,
      dataSourceLabel: miResolveDataSourceLabel(profile?.displayName),
      loading: _loading,
    );
  }
}
