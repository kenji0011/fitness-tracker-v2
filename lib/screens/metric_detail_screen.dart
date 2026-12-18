import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/goal_completion_service.dart';
import '../services/step_counter_sync.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/ios_popover_menu.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/step_accuracy_warning_sheet.dart';
import '../widgets/tempo_dither_wave_overlay.dart';
import '../widgets/tempo_metric_date_selector.dart';
import '../widgets/tempo_mi_metric_scaffold.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_toast.dart';
import 'about_metric_screen.dart';
import 'history_calendar_screen.dart';

enum TempoMetricKind {
  waist,
  calories,
  steps,
  minutes,
  burn,
}

class _MetricPoint {
  final DateTime date;
  final double value;

  const _MetricPoint({required this.date, required this.value});
}

/// Unified Mi Fitness-inspired detail page for Calories, Steps, Active time,
/// Waist, and 7-Day Burn.
class MetricDetailScreen extends StatefulWidget {
  final TempoMetricKind kind;
  final DateTime? initialDate;

  const MetricDetailScreen({
    super.key,
    required this.kind,
    this.initialDate,
  });

  @override
  State<MetricDetailScreen> createState() => _MetricDetailScreenState();
}

class _MetricDetailScreenState extends State<MetricDetailScreen> {
  final TempoRustDb _db = TempoRustDb.instance;
  final GlobalKey _moreButtonKey = GlobalKey();
  final GlobalKey _dateButtonKey = GlobalKey();
  final TempoDitherWaveController _liveStepsWaveController =
      TempoDitherWaveController();

  int _selectedTab = 0; // 0 = Latest, 1 = Week, 2 = M
  late DateTime _anchorDate;
  List<_MetricPoint> _allPoints = [];
  List<int> _hourlySteps = List<int>.filled(24, 0);
  List<LocalCompletedWorkout> _workouts = [];
  double? _customWaistTargetCm;
  bool _liveStepsEnabled = false;
  bool _loading = true;

  String get _title {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return 'Waist';
      case TempoMetricKind.calories:
        return 'Calories';
      case TempoMetricKind.steps:
        return 'Steps';
      case TempoMetricKind.minutes:
        return 'Active time';
      case TempoMetricKind.burn:
        return '7-Day Burn';
    }
  }

  String get _unit {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return 'cm';
      case TempoMetricKind.calories:
      case TempoMetricKind.burn:
        return 'kcal';
      case TempoMetricKind.steps:
        return 'steps';
      case TempoMetricKind.minutes:
        return 'mins';
    }
  }

  Color get _badgeColor {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return const Color(0xFF3CC29E);
      case TempoMetricKind.calories:
        return const Color(0xFFF36432);
      case TempoMetricKind.steps:
        return const Color(0xFF93DC2A);
      case TempoMetricKind.minutes:
        return const Color(0xFF56B7FF);
      case TempoMetricKind.burn:
        return const Color(0xFFF39C2E);
    }
  }

  IconData get _badgeIcon {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return CupertinoIcons.resize_h;
      case TempoMetricKind.calories:
        return CupertinoIcons.flame_fill;
      case TempoMetricKind.steps:
        return Icons.directions_walk_rounded;
      case TempoMetricKind.minutes:
        return CupertinoIcons.clock_fill;
      case TempoMetricKind.burn:
        return CupertinoIcons.bolt_fill;
    }
  }

  AboutMetricContent get _aboutContent {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return AboutMetricContent.waist;
      case TempoMetricKind.calories:
      case TempoMetricKind.burn:
        return AboutMetricContent.calories;
      case TempoMetricKind.steps:
        return AboutMetricContent.steps;
      case TempoMetricKind.minutes:
        return AboutMetricContent.activeTime;
    }
  }

  bool get _isInteger => widget.kind != TempoMetricKind.waist;

  double get _stepSize {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return 0.5;
      case TempoMetricKind.calories:
      case TempoMetricKind.burn:
        return 50;
      case TempoMetricKind.steps:
        return 500;
      case TempoMetricKind.minutes:
        return 5;
    }
  }

  double get _minVal => widget.kind == TempoMetricKind.waist ? 40 : 1;

  double get _maxVal {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return 200;
      case TempoMetricKind.calories:
      case TempoMetricKind.burn:
        return 10000;
      case TempoMetricKind.steps:
        return 100000;
      case TempoMetricKind.minutes:
        return 600;
    }
  }

  @override
  void initState() {
    super.initState();
    final initial = widget.initialDate ?? DateTime.now();
    _anchorDate = DateTime(initial.year, initial.month, initial.day);
    if (widget.kind == TempoMetricKind.burn) {
      _selectedTab = 1; // Default to Week view for 7-Day Burn
    }
    _load();
  }

  @override
  void dispose() {
    _liveStepsWaveController.dispose();
    super.dispose();
  }

  String _dayKey(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  Future<void> _loadHourlyStepsForAnchor() async {
    if (widget.kind != TempoMetricKind.steps) return;
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;
    final buckets = await StepCounterSync.loadHourlySteps(
      db: _db,
      profileId: pid,
      dateKey: _dayKey(_anchorDate),
    );
    if (mounted) {
      setState(() => _hourlySteps = buckets);
    }
  }

  Future<void> _toggleLiveSteps(bool wantEnabled) async {
    final profileProvider = context.read<ActiveProfileProvider>();
    final pid = profileProvider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.selectionClick();

    if (wantEnabled && await StepCounterSync.shouldShowAccuracyWarning(pid)) {
      if (!mounted) return;
      final choice = await showStepAccuracyWarningSheet(context);
      if (!mounted || choice == null || !choice.proceed) return;
      if (choice.suppressForToday) {
        await StepCounterSync.dismissAccuracyWarningForToday(pid);
      }
    }

    final res = await StepCounterSync.requestAndToggleLiveSteps(pid, wantEnabled);
    if (!mounted) return;
    setState(() => _liveStepsEnabled = res.enabled);
    profileProvider.notifyDataChanged();
    if (res.enabled) {
      _liveStepsWaveController.trigger(
        origin: const Offset(0.88, 0.50),
        palette: TempoDitherWavePalette.liveCool,
        duration: const Duration(milliseconds: 760),
      );
      showTempoToast(context, 'Live step counter enabled');
    } else if (wantEnabled && res.deniedPermanently) {
      showTempoToast(
        context,
        'Enable Physical Activity in phone settings',
        isError: true,
      );
      await openAppSettings();
    } else if (wantEnabled) {
      showTempoToast(
        context,
        'Physical Activity permission is needed for live steps',
        isError: true,
      );
    } else {
      showTempoToast(context, 'Live step counter paused');
    }
  }

  Future<void> _load({bool showSpinner = true}) async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    if (showSpinner && _allPoints.isEmpty) {
      setState(() => _loading = true);
    }

    try {
      if (widget.kind == TempoMetricKind.waist) {
        final results = await Future.wait([
          _db.getBodyMetricHistory(pid, 'waist', limit: 365),
          _db.getSetting('waist_target_cm_$pid'),
        ]);
        if (!mounted) return;
        final pts = (results[0] as List<BodyMetricPoint>)
          ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
        setState(() {
          _allPoints = pts
              .map((p) => _MetricPoint(date: p.recordedAt.toLocal(), value: p.value))
              .toList();
          _customWaistTargetCm = double.tryParse((results[1] as String?) ?? '');
          _loading = false;
        });
      } else {
        final futures = <Future<dynamic>>[
          _db.getDailyActivityHistory(pid, limit: 365),
          if (widget.kind == TempoMetricKind.steps)
            StepCounterSync.isLiveEnabled(pid),
          if (widget.kind == TempoMetricKind.steps)
            StepCounterSync.loadHourlySteps(
              db: _db,
              profileId: pid,
              dateKey: _dayKey(_anchorDate),
            ),
          if (widget.kind == TempoMetricKind.calories ||
              widget.kind == TempoMetricKind.burn ||
              widget.kind == TempoMetricKind.minutes)
            _db.getCompletedWorkouts(pid, limit: 120),
        ];
        final results = await Future.wait(futures);
        if (!mounted) return;

        final list = (results[0] as List<LocalDailyActivity>)
          ..sort((a, b) => a.dateKey.compareTo(b.dateKey));
        final mapped = <_MetricPoint>[];
        for (final d in list) {
          final v = switch (widget.kind) {
            TempoMetricKind.steps => d.steps.toDouble(),
            TempoMetricKind.minutes => d.minutes.toDouble(),
            TempoMetricKind.calories || TempoMetricKind.burn => d.calories.toDouble(),
            TempoMetricKind.waist => 0.0,
          };
          if (v > 0) {
            mapped.add(_MetricPoint(date: d.date, value: v));
          }
        }

        setState(() {
          _allPoints = mapped;
          if (widget.kind == TempoMetricKind.steps) {
            _liveStepsEnabled = results[1] as bool;
            _hourlySteps = results[2] as List<int>;
          } else if (results.length > 1) {
            _workouts = results[1] as List<LocalCompletedWorkout>;
          }
          _loading = false;
        });
      }
    } catch (e) {
      debugPrint('Failed to load MetricDetailScreen (${widget.kind}): $e');
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, double> get _dailyValueMap {
    final map = <String, double>{};
    for (final p in _allPoints) {
      final k = _dayKey(p.date);
      if (widget.kind == TempoMetricKind.waist) {
        map[k] = p.value; // latest measurement on that day
      } else {
        map[k] = p.value;
      }
    }
    return map;
  }

  double _valueOnAnchorDay(LocalProfile? profile) {
    final k = _dayKey(_anchorDate);
    final exact = _dailyValueMap[k];
    if (exact != null) return exact;
    if (widget.kind == TempoMetricKind.waist) {
      final upTo = _allPoints.where((p) {
        final d = DateTime(p.date.year, p.date.month, p.date.day);
        return !d.isAfter(_anchorDate);
      }).toList();
      if (upTo.isNotEmpty) return upTo.last.value;
      return profile?.waistCm ?? 0;
    }
    return 0;
  }

  double _goalValue(LocalProfile? profile) {
    switch (widget.kind) {
      case TempoMetricKind.waist:
        return (_customWaistTargetCm != null && _customWaistTargetCm! > 0)
            ? _customWaistTargetCm!
            : 80.0;
      case TempoMetricKind.calories:
      case TempoMetricKind.burn:
        return (profile?.dailyCaloriesGoal ?? 600).toDouble();
      case TempoMetricKind.steps:
        return (profile?.dailyStepsGoal ?? 10000).toDouble();
      case TempoMetricKind.minutes:
        return (profile?.dailyMinutesGoal ?? 60).toDouble();
    }
  }

  double _strideMeters(LocalProfile? profile) {
    final hCm = profile?.heightCm ?? 0;
    if (hCm > 100 && hCm < 240) {
      return (hCm * 0.415) / 100.0;
    }
    return 0.74;
  }

  ({String value, String unit}) _formatDistanceFromSteps(
    double steps,
    LocalProfile? profile,
  ) {
    final meters = steps * _strideMeters(profile);
    if (meters < 1000) {
      return (value: meters.round().toString(), unit: 'm');
    }
    return (value: (meters / 1000.0).toStringAsFixed(2), unit: 'km');
  }

  String _formatVal(double v) {
    if (_isInteger) return NumberFormat('#,###').format(v.round());
    return v.toStringAsFixed(1);
  }

  ({
    List<TempoMiChartBar> bars,
    List<({int index, String label})> xTicks,
    String heroValue,
    List<TempoMiSummaryItem> summaryItems,
  }) _buildPeriodData(LocalProfile? profile) {
    final dailyMap = _dailyValueMap;
    final dayKey = _dayKey(_anchorDate);

    // ── LATEST (24 hourly buckets 00:00..24:00) ──────────────────────────
    if (_selectedTab == 0) {
      final hourly = List<double>.filled(24, 0);
      final dayTotal = _valueOnAnchorDay(profile);

      if (widget.kind == TempoMetricKind.steps) {
        int bucketSum = 0;
        for (int h = 0; h < 24; h++) {
          hourly[h] = _hourlySteps[h].toDouble();
          bucketSum += _hourlySteps[h];
        }
        // If total daily steps exceed recorded hourly buckets (e.g. manual log
        // or pre-upgrade steps), place the remainder in the current/midday slot.
        if (dayTotal > bucketSum) {
          final now = DateTime.now();
          final slot = (dayKey == _dayKey(now)) ? now.hour : 12;
          hourly[slot] += (dayTotal - bucketSum);
        }
      } else if (widget.kind == TempoMetricKind.waist) {
        for (final p in _allPoints) {
          if (_dayKey(p.date) == dayKey) {
            hourly[p.date.hour] = p.value;
          }
        }
      } else {
        double workoutSum = 0;
        for (final w in _workouts) {
          final local = w.completedAt.toLocal();
          if (_dayKey(local) != dayKey) continue;
          final v = widget.kind == TempoMetricKind.minutes
              ? (w.actualDurationSec / 60.0)
              : w.caloriesBurned.toDouble();
          if (v > 0) {
            hourly[local.hour] += v;
            workoutSum += v;
          }
        }
        if (dayTotal > workoutSum) {
          final now = DateTime.now();
          final slot = (dayKey == _dayKey(now)) ? now.hour : 12;
          hourly[slot] += (dayTotal - workoutSum);
        }
      }

      final bars = List.generate(24, (h) {
        final hh = h.toString().padLeft(2, '0');
        final nextHh = ((h + 1) % 24).toString().padLeft(2, '0');
        final v = hourly[h];
        return TempoMiChartBar(
          value: v,
          xLabel: '$hh:00',
          inspectSubtitle: '${DateFormat('MM/dd/yyyy').format(_anchorDate)} · $hh:00–$nextHh:00',
          inspectValue: v > 0 ? _formatVal(v) : '0',
        );
      });

      const ticks = [
        (index: 0, label: '00:00'),
        (index: 6, label: '06:00'),
        (index: 12, label: '12:00'),
        (index: 18, label: '18:00'),
        (index: 24, label: '24:00'),
      ];

      final goalVal = _goalValue(profile);
      final List<TempoMiSummaryItem> items;
      if (widget.kind == TempoMetricKind.steps) {
        final dist = _formatDistanceFromSteps(dayTotal, profile);
        items = [
          TempoMiSummaryItem(
            value: _formatVal(dayTotal),
            unit: 'steps',
            label: 'Steps',
          ),
          TempoMiSummaryItem(
            value: dist.value,
            unit: dist.unit,
            label: 'Distance',
            showInfoIcon: true,
            onTap: () => _showDistanceInfoSheet(profile),
          ),
        ];
      } else if (widget.kind == TempoMetricKind.waist) {
        items = [
          TempoMiSummaryItem(
            value: dayTotal > 0 ? _formatVal(dayTotal) : '--',
            unit: _unit,
            label: 'Latest',
          ),
          TempoMiSummaryItem(
            value: _formatVal(goalVal),
            unit: _unit,
            label: 'Target waist',
            showEditChevron: true,
            onTap: _openGoalSheet,
          ),
        ];
      } else {
        items = [
          TempoMiSummaryItem(
            value: _formatVal(dayTotal),
            unit: _unit,
            label: 'Total',
          ),
          TempoMiSummaryItem(
            value: _formatVal(goalVal),
            unit: _unit,
            label: 'Daily goal',
            showEditChevron: true,
            onTap: _openGoalSheet,
          ),
        ];
      }

      return (
        bars: bars,
        xTicks: ticks,
        heroValue: (widget.kind == TempoMetricKind.waist && dayTotal <= 0)
            ? '--'
            : _formatVal(dayTotal),
        summaryItems: items,
      );
    }

    // ── WEEK (Mon–Sun) or MONTH (Day 1..lastDay) ─────────────────────────
    final List<DateTime> dates;
    final List<({int index, String label})> xTicks;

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

    final bars = <TempoMiChartBar>[];
    final nonZeroValues = <double>[];
    double total = 0;

    for (final d in dates) {
      final v = dailyMap[_dayKey(d)] ?? 0;
      if (v > 0) {
        total += v;
        nonZeroValues.add(v);
      }
      bars.add(
        TempoMiChartBar(
          value: v,
          xLabel: _selectedTab == 1
              ? DateFormat('EEE').format(d)
              : '${d.day}',
          inspectSubtitle: DateFormat('MM/dd/yyyy').format(d),
          inspectValue: v > 0 ? _formatVal(v) : '0',
        ),
      );
    }

    final avg = nonZeroValues.isEmpty ? 0.0 : total / nonZeroValues.length;
    final List<TempoMiSummaryItem> items;
    final String heroVal;

    if (widget.kind == TempoMetricKind.steps) {
      heroVal = _formatVal(total);
      final totalDist = _formatDistanceFromSteps(total, profile);
      final avgDist = _formatDistanceFromSteps(avg, profile);
      items = [
        TempoMiSummaryItem(
          value: _formatVal(total),
          unit: 'steps',
          label: 'Total steps',
        ),
        TempoMiSummaryItem(
          value: totalDist.value,
          unit: totalDist.unit,
          label: 'Total distance',
          showInfoIcon: true,
          onTap: () => _showDistanceInfoSheet(profile),
        ),
        TempoMiSummaryItem(
          value: _formatVal(avg),
          unit: 'steps',
          label: 'Avg steps',
        ),
        TempoMiSummaryItem(
          value: avgDist.value,
          unit: avgDist.unit,
          label: 'Avg distance',
          showInfoIcon: true,
          onTap: () => _showDistanceInfoSheet(profile),
        ),
      ];
    } else if (widget.kind == TempoMetricKind.waist) {
      heroVal = nonZeroValues.isEmpty ? '--' : _formatVal(avg);
      final delta = nonZeroValues.length >= 2
          ? nonZeroValues.last - nonZeroValues.first
          : 0.0;
      final deltaStr = nonZeroValues.length >= 2
          ? '${delta > 0 ? '+' : ''}${delta.toStringAsFixed(1)}'
          : '0.0';
      items = [
        TempoMiSummaryItem(
          value: nonZeroValues.isEmpty ? '--' : _formatVal(avg),
          unit: _unit,
          label: 'Average',
        ),
        TempoMiSummaryItem(
          value: deltaStr,
          unit: _unit,
          label: 'Change',
        ),
      ];
    } else {
      heroVal = _formatVal(total);
      items = [
        TempoMiSummaryItem(
          value: _formatVal(total),
          unit: _unit,
          label: 'Total',
        ),
        TempoMiSummaryItem(
          value: _formatVal(avg),
          unit: _unit,
          label: 'Average',
        ),
      ];
    }

    return (
      bars: bars,
      xTicks: xTicks,
      heroValue: heroVal,
      summaryItems: items,
    );
  }

  void _showDistanceInfoSheet(LocalProfile? profile) {
    HapticFeedback.selectionClick();
    final stride = _strideMeters(profile);
    showTempoSheet<void>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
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
              Text(
                'Estimated distance',
                style: TextStyle(
                  color: mc.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                'Distance is estimated from your step count using a ${stride.toStringAsFixed(2)} m stride length${(profile?.heightCm ?? 0) > 100 ? ' calibrated to your height (${profile!.heightCm.round()} cm)' : ''}.',
                style: TextStyle(
                  color: mc.textSecondary,
                  fontSize: 14.5,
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
                  'Got it',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _pickAnchorDate() async {
    HapticFeedback.selectionClick();
    final recordedKeys = _allPoints.map((p) => _dayKey(p.date)).toSet();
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
      await _loadHourlyStepsForAnchor();
    }
  }

  Future<void> _openAddSheet() async {
    final profileProvider = context.read<ActiveProfileProvider>();
    final pid = profileProvider.activeProfileId;
    final profile = profileProvider.activeProfile;
    if (pid == null) return;

    double initVal = _valueOnAnchorDay(profile);
    if (initVal <= 0) {
      initVal = switch (widget.kind) {
        TempoMetricKind.waist => 78.0,
        TempoMetricKind.calories || TempoMetricKind.burn => 350.0,
        TempoMetricKind.steps => 5000.0,
        TempoMetricKind.minutes => 30.0,
      };
    }

    final result = await showTempoSheet<({double value, DateTime date})>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (_) => _AddMetricSheetBody(
        title: 'Add ${_title.toLowerCase()}',
        saveLabel: 'Save ${_title.toLowerCase()}',
        badgeIcon: _badgeIcon,
        badgeColor: _badgeColor,
        unit: _unit,
        initialValue: initVal,
        initialDate: _anchorDate,
        minVal: _minVal,
        maxVal: _maxVal,
        stepSize: _stepSize,
        isInteger: _isInteger,
      ),
    );

    if (result == null || !mounted) return;
    final val = result.value;
    final selectedDate = result.date;
    final now = DateTime.now();
    final recorded = DateTime(
      selectedDate.year,
      selectedDate.month,
      selectedDate.day,
      now.hour,
      now.minute,
    );
    final dateKey = _dayKey(selectedDate);

    try {
      if (widget.kind == TempoMetricKind.waist) {
        await _db.logBodyMetric(
          profileId: pid,
          metricType: 'waist',
          value: val,
          recordedAt: recorded,
        );
      } else if (widget.kind == TempoMetricKind.steps) {
        await _db.upsertDailyActivity(
          profileId: pid,
          dateKey: dateKey,
          steps: val.round(),
        );
      } else if (widget.kind == TempoMetricKind.minutes) {
        await _db.upsertDailyActivity(
          profileId: pid,
          dateKey: dateKey,
          minutes: val.round(),
        );
      } else {
        await _db.upsertDailyActivity(
          profileId: pid,
          dateKey: dateKey,
          calories: val.round(),
        );
      }
      if (!mounted) return;
      await profileProvider.refreshProfiles();
      await _load(showSpinner: false);
      if (mounted) {
        showTempoToast(context, '$_title saved');
        if (dateKey == TempoRustDb.todayKey()) {
          await GoalCompletionService.instance.checkAndCelebrate(
            context,
            profileId: pid,
          );
        }
      }
    } catch (e) {
      debugPrint('Failed to save metric (${widget.kind}): $e');
      if (mounted) {
        showTempoToast(context, 'Could not save $_title', isError: true);
      }
    }
  }

  Future<void> _openGoalSheet() async {
    final profileProvider = context.read<ActiveProfileProvider>();
    final pid = profileProvider.activeProfileId;
    final profile = profileProvider.activeProfile;
    if (pid == null) return;

    final currentGoal = _goalValue(profile);

    final savedVal = await showTempoSheet<double>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (_) => _GoalMetricSheetBody(
        title: widget.kind == TempoMetricKind.waist
            ? 'Target waist'
            : 'Daily ${_title.toLowerCase()} goal',
        subtitle: switch (widget.kind) {
          TempoMetricKind.waist =>
            'Set your target waist circumference to track body recomposition.',
          TempoMetricKind.steps =>
            'Consistent daily steps boost endurance and cardiovascular health.',
          TempoMetricKind.minutes =>
            'Aim for steady active minutes each day to build lasting momentum.',
          TempoMetricKind.calories || TempoMetricKind.burn =>
            'Set an achievable daily active energy target to keep your streak alive.',
        },
        badgeIcon: _badgeIcon,
        badgeColor: _badgeColor,
        unit: _unit,
        initialGoal: currentGoal,
        minVal: _minVal,
        maxVal: _maxVal,
        stepSize: _stepSize,
        isInteger: _isInteger,
      ),
    );

    if (savedVal == null || !mounted) return;
    if (widget.kind == TempoMetricKind.waist) {
      await _db.setSetting('waist_target_cm_$pid', savedVal.toStringAsFixed(1));
      if (!mounted) return;
      setState(() => _customWaistTargetCm = savedVal);
    } else if (widget.kind == TempoMetricKind.steps) {
      await profileProvider.updateActiveProfile(
        dailyStepsGoal: savedVal.round(),
      );
    } else if (widget.kind == TempoMetricKind.minutes) {
      await profileProvider.updateActiveProfile(
        dailyMinutesGoal: savedVal.round(),
      );
    } else {
      await profileProvider.updateActiveProfile(
        dailyCaloriesGoal: savedVal.round(),
      );
    }
    if (mounted) showTempoToast(context, 'Goal updated');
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
        final sheetH = MediaQuery.sizeOf(ctx).height * 0.62;
        return SizedBox(
          height: sheetH,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 10, 20, 12),
                child: Text(
                  '$_title records',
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
                          'No records yet. Tap + to add an entry.',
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
                                  DateFormat('MMMM d, yyyy').format(pt.date),
                                  style: TextStyle(
                                    color: mc.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                              Text(
                                '${_formatVal(pt.value)} $_unit',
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
          onTap: _openAddSheet,
        ),
        TempoPopoverAction(
          label: widget.kind == TempoMetricKind.waist
              ? 'Target waist'
              : 'Daily goal',
          onTap: _openGoalSheet,
        ),
        TempoPopoverAction(
          label: 'View records',
          onTap: _openRecordsSheet,
        ),
      ],
    );
  }

  Widget _buildLiveStepsCard(AppColors c) {
    return TempoDitherWaveCard(
      controller: _liveStepsWaveController,
      borderRadius: 22,
      child: AppleCard(
        borderRadius: 22,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
        child: Row(
          children: [
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                color: _badgeColor,
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.directions_walk_rounded,
                color: Colors.white,
                size: 17,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                'Live step counter',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.15,
                ),
              ),
            ),
            const SizedBox(width: 10),
            CupertinoSwitch(
              activeTrackColor: c.accent,
              value: _liveStepsEnabled,
              onChanged: _toggleLiveSteps,
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profile = context.watch<ActiveProfileProvider>().activeProfile;
    final period = _buildPeriodData(profile);

    return TempoMiMetricScaffold(
      title: _title,
      accentColor: _badgeColor,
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
      heroUnit: _unit,
      heroSubtitle: miFormatPeriodLabel(_anchorDate, _selectedTab),
      bars: period.bars,
      xAxisTicks: period.xTicks,
      autoScaleMin: widget.kind == TempoMetricKind.waist,
      integerYAxis: _isInteger,
      defaultMaxY: switch (widget.kind) {
        TempoMetricKind.steps => 60,
        TempoMetricKind.waist => 100,
        _ => 4,
      },
      summaryItems: period.summaryItems,
      extraCards: [
        if (widget.kind == TempoMetricKind.steps) _buildLiveStepsCard(c),
      ],
      aboutContent: _aboutContent,
      dataSourceLabel: miResolveDataSourceLabel(profile?.displayName),
      loading: _loading,
    );
  }
}

class _AddMetricSheetBody extends StatefulWidget {
  final String title;
  final String saveLabel;
  final IconData badgeIcon;
  final Color badgeColor;
  final String unit;
  final double initialValue;
  final DateTime initialDate;
  final double minVal;
  final double maxVal;
  final double stepSize;
  final bool isInteger;

  const _AddMetricSheetBody({
    required this.title,
    required this.saveLabel,
    required this.badgeIcon,
    required this.badgeColor,
    required this.unit,
    required this.initialValue,
    required this.initialDate,
    required this.minVal,
    required this.maxVal,
    required this.stepSize,
    required this.isInteger,
  });

  @override
  State<_AddMetricSheetBody> createState() => _AddMetricSheetBodyState();
}

class _AddMetricSheetBodyState extends State<_AddMetricSheetBody> {
  late final TextEditingController _ctrl;
  late DateTime _selectedDate;

  String _fmt(double v) =>
      widget.isInteger ? v.round().toString() : v.toStringAsFixed(1);

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _fmt(widget.initialValue));
    _selectedDate = DateTime(
      widget.initialDate.year,
      widget.initialDate.month,
      widget.initialDate.day,
    );
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _adjust(double delta) {
    HapticFeedback.selectionClick();
    final cur = double.tryParse(_ctrl.text.trim()) ?? widget.initialValue;
    final next = (cur + delta).clamp(widget.minVal, widget.maxVal);
    _ctrl.text = _fmt(next);
    setState(() {});
  }

  void _submit() {
    HapticFeedback.lightImpact();
    final parsed = double.tryParse(_ctrl.text.trim());
    if (parsed == null || parsed <= 0 || parsed > widget.maxVal) {
      showTempoToast(
        context,
        'Enter a valid value in ${widget.unit}',
        isError: true,
      );
      return;
    }
    Navigator.of(context).pop((value: parsed, date: _selectedDate));
  }

  @override
  Widget build(BuildContext context) {
    final mc = AppColors.of(context);
    final bottomInset = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.paddingOf(context).bottom,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: widget.badgeColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(widget.badgeIcon, color: Colors.white, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  widget.title,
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: mc.searchBg,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: mc.cardBorder, width: 0.8),
            ),
            child: Row(
              children: [
                TempoGlassCircleButton(
                  size: 50,
                  tooltip: 'Decrease value',
                  onPressed: () => _adjust(-widget.stepSize),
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
                        controller: _ctrl,
                        textAlign: TextAlign.center,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: !widget.isInteger,
                        ),
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.7,
                          height: 1.05,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 2),
                        ),
                      ),
                      Text(
                        widget.unit,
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
                  tooltip: 'Increase value',
                  onPressed: () => _adjust(widget.stepSize),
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
            selectedDate: _selectedDate,
            accentColor: widget.badgeColor,
            onDateChanged: (d) => setState(() => _selectedDate = d),
          ),
          const SizedBox(height: 18),
          TempoBouncyButton(
            onPressed: _submit,
            child: Text(widget.saveLabel),
          ),
        ],
      ),
    );
  }
}

class _GoalMetricSheetBody extends StatefulWidget {
  final String title;
  final String subtitle;
  final IconData badgeIcon;
  final Color badgeColor;
  final String unit;
  final double initialGoal;
  final double minVal;
  final double maxVal;
  final double stepSize;
  final bool isInteger;

  const _GoalMetricSheetBody({
    required this.title,
    required this.subtitle,
    required this.badgeIcon,
    required this.badgeColor,
    required this.unit,
    required this.initialGoal,
    required this.minVal,
    required this.maxVal,
    required this.stepSize,
    required this.isInteger,
  });

  @override
  State<_GoalMetricSheetBody> createState() => _GoalMetricSheetBodyState();
}

class _GoalMetricSheetBodyState extends State<_GoalMetricSheetBody> {
  late final TextEditingController _ctrl;

  String _fmt(double v) =>
      widget.isInteger ? v.round().toString() : v.toStringAsFixed(1);

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: _fmt(widget.initialGoal));
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _adjust(double delta) {
    HapticFeedback.selectionClick();
    final cur = double.tryParse(_ctrl.text.trim()) ?? widget.initialGoal;
    final next = (cur + delta).clamp(widget.minVal, widget.maxVal);
    _ctrl.text = _fmt(next);
    setState(() {});
  }

  void _submit() {
    HapticFeedback.lightImpact();
    final parsed = double.tryParse(_ctrl.text.trim());
    if (parsed == null || parsed <= 0 || parsed > widget.maxVal) {
      showTempoToast(
        context,
        'Enter a valid goal in ${widget.unit}',
        isError: true,
      );
      return;
    }
    Navigator.of(context).pop(parsed);
  }

  @override
  Widget build(BuildContext context) {
    final mc = AppColors.of(context);
    final bottomInset = math.max(
      MediaQuery.viewInsetsOf(context).bottom,
      MediaQuery.paddingOf(context).bottom,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(22, 10, 22, bottomInset + 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: widget.badgeColor,
                  shape: BoxShape.circle,
                ),
                child: Icon(widget.badgeIcon, color: Colors.white, size: 19),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.title,
                      style: TextStyle(
                        color: mc.textPrimary,
                        fontSize: 19.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      widget.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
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
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            decoration: BoxDecoration(
              color: mc.searchBg,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: mc.cardBorder, width: 0.8),
            ),
            child: Row(
              children: [
                TempoGlassCircleButton(
                  size: 50,
                  tooltip: 'Decrease target',
                  onPressed: () => _adjust(-widget.stepSize),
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
                        controller: _ctrl,
                        textAlign: TextAlign.center,
                        onChanged: (_) => setState(() {}),
                        keyboardType: TextInputType.numberWithOptions(
                          decimal: !widget.isInteger,
                        ),
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 30,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.7,
                          height: 1.05,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          contentPadding: EdgeInsets.symmetric(vertical: 2),
                        ),
                      ),
                      Text(
                        widget.unit,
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
                  tooltip: 'Increase target',
                  onPressed: () => _adjust(widget.stepSize),
                  icon: Icon(
                    CupertinoIcons.add,
                    color: mc.textPrimary,
                    size: 20,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 20),
          TempoBouncyButton(
            onPressed: _submit,
            child: const Text('Save goal'),
          ),
        ],
      ),
    );
  }
}
