import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/bmi_detail_popup.dart';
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
import 'weight_unit_screen.dart';

/// Body Weight detail screen unified onto Tempo's Mi Fitness metric layout
/// (`Latest | Week | M`, borderless hero + bar chart with auto-scaled Y-axis,
/// Daily/Weekly/Monthly summary with interactive BMI + target weight,
/// full-screen About weight page, and Data source card).
class WeightDetailScreen extends StatefulWidget {
  const WeightDetailScreen({super.key});

  @override
  State<WeightDetailScreen> createState() => _WeightDetailScreenState();
}

class _WeightDetailScreenState extends State<WeightDetailScreen> {
  static const Color _weightGreen = Color(0xFF4FD065);
  static const double _kgToLb = 2.20462262;

  final TempoRustDb _db = TempoRustDb.instance;
  final GlobalKey _moreButtonKey = GlobalKey();
  final GlobalKey _dateButtonKey = GlobalKey();

  int _selectedTab = 0; // 0 = Latest, 1 = Week, 2 = M
  DateTime _anchorDate = DateTime.now();
  List<BodyMetricPoint> _allPoints = [];
  double? _customTargetKg;
  String _unit = 'kg';
  bool _loading = true;

  double _toDisplay(double kg) => _unit == 'lb' ? kg * _kgToLb : kg;
  double _fromDisplay(double displayVal) =>
      _unit == 'lb' ? displayVal / _kgToLb : displayVal;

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
      _db.getBodyMetricHistory(pid, 'weight', limit: 365),
      _db.getSetting('weight_target_kg_$pid'),
      _db.getSetting('weight_unit_$pid'),
    ]);
    if (!mounted) return;

    final pts = (results[0] as List<BodyMetricPoint>)
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));
    final savedTarget = double.tryParse((results[1] as String?) ?? '');
    final savedUnit = results[2] as String?;

    setState(() {
      _allPoints = pts;
      _customTargetKg = (savedTarget != null && savedTarget > 0)
          ? savedTarget
          : null;
      _unit = savedUnit == 'lb' ? 'lb' : 'kg';
      _loading = false;
    });
  }

  DateTime get _anchorEnd => DateTime(
        _anchorDate.year,
        _anchorDate.month,
        _anchorDate.day,
        23,
        59,
        59,
      );

  List<BodyMetricPoint> get _pointsUpToAnchor =>
      _allPoints.where((p) => !p.recordedAt.toLocal().isAfter(_anchorEnd)).toList();

  Map<String, BodyMetricPoint> get _latestByDay {
    final map = <String, BodyMetricPoint>{};
    for (final pt in _allPoints) {
      map[_dayKey(pt.recordedAt.toLocal())] = pt;
    }
    return map;
  }

  double _currentWeight(LocalProfile? profile) {
    final upTo = _pointsUpToAnchor;
    if (upTo.isNotEmpty) return upTo.last.value;
    return profile?.weightKg ?? 0.0;
  }

  double _suggestedWeight(LocalProfile? profile) {
    if (_customTargetKg != null && _customTargetKg! > 0) {
      return _customTargetKg!;
    }
    final hCm = profile?.heightCm ?? 0;
    if (hCm <= 0) return 0;
    final hM = hCm / 100.0;
    return 21.7 * hM * hM;
  }

  double _bmiFor(double weightKg, LocalProfile? profile) {
    final hCm = profile?.heightCm ?? 0;
    if (weightKg <= 0 || hCm <= 0) return 0;
    final hM = hCm / 100.0;
    return weightKg / (hM * hM);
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

  Future<void> _openAddWeightSheet() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    final profile = context.read<ActiveProfileProvider>().activeProfile;
    if (pid == null) return;

    final isLb = _unit == 'lb';
    final minVal = isLb ? 44.0 : 20.0;
    final maxVal = isLb ? 770.0 : 350.0;
    final step = isLb ? 0.2 : 0.1;

    double initialKg = _currentWeight(profile);
    if (initialKg <= 0) initialKg = 65.0;
    final initialVal = _toDisplay(initialKg);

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
              final next = (cur + delta).clamp(minVal, maxVal);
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
                          color: _weightGreen,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          CupertinoIcons.gauge,
                          color: Colors.white,
                          size: 19,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Add weight',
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
                          tooltip: 'Decrease weight',
                          onPressed: () => adjust(-step),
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
                                _unit,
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
                          tooltip: 'Increase weight',
                          onPressed: () => adjust(step),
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
                    accentColor: _weightGreen,
                    onDateChanged: (d) =>
                        setModalState(() => selectedDate = d),
                  ),
                  const SizedBox(height: 18),
                  TempoBouncyButton(
                    onPressed: () async {
                      HapticFeedback.lightImpact();
                      final val = double.tryParse(ctrl.text.trim());
                      if (val == null || val < minVal || val > maxVal) return;
                      final kgVal = _fromDisplay(val);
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
                        metricType: 'weight',
                        value: kgVal,
                        recordedAt: recorded,
                      );
                      if (ctx.mounted) Navigator.of(ctx).pop(true);
                    },
                    child: const Text('Save weight'),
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
      if (mounted) {
        showTempoToast(context, 'Weight saved');
      }
    }
  }

  Future<void> _openTargetWeightSheet() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    final profile = context.read<ActiveProfileProvider>().activeProfile;
    if (pid == null) return;

    final isLb = _unit == 'lb';
    final minVal = isLb ? 44.0 : 20.0;
    final maxVal = isLb ? 770.0 : 350.0;
    final step = isLb ? 1.0 : 0.5;
    double tempVal = _toDisplay(
      _suggestedWeight(profile) > 0
          ? _suggestedWeight(profile)
          : (_currentWeight(profile) > 0 ? _currentWeight(profile) : 65.0),
    );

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
              tempVal = (tempVal + delta).clamp(minVal, maxVal);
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
                        color: _weightGreen,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(
                        CupertinoIcons.scope,
                        color: Colors.white,
                        size: 19,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Target weight',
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
                        tooltip: 'Decrease target',
                        onPressed: () => adjust(-step),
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
                              tempVal.toStringAsFixed(1),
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
                              _unit,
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
                        tooltip: 'Increase target',
                        onPressed: () => adjust(step),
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
                    Navigator.of(ctx).pop(_fromDisplay(tempVal));
                  },
                  child: const Text('Save target'),
                ),
              ],
            ),
          );
        },
      ),
    );

    if (saved != null && mounted) {
      await _db.setSetting('weight_target_kg_$pid', saved.toStringAsFixed(2));
      if (!mounted) return;
      setState(() => _customTargetKg = saved);
      showTempoToast(context, 'Target weight updated');
    }
  }

  Future<void> _openUnitScreen() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    final picked = await pushTempoMorphRoute<String>(
      context: context,
      sourceKey: _moreButtonKey,
      sourceBorderRadius: 999,
      builder: (_) => WeightUnitScreen(initialUnit: _unit),
    );
    if (picked != null && picked != _unit && mounted) {
      if (pid != null) {
        await _db.setSetting('weight_unit_$pid', picked);
      }
      if (!mounted) return;
      setState(() => _unit = picked);
    }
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
          onTap: _openAddWeightSheet,
        ),
        TempoPopoverAction(
          label: 'Unit',
          onTap: _openUnitScreen,
        ),
        TempoPopoverAction(
          label: 'Target weight',
          onTap: _openTargetWeightSheet,
        ),
        TempoPopoverAction(
          label: 'View records',
          onTap: _openDataSourceSheet,
        ),
      ],
    );
  }

  void _openBodyCompositionSheet(LocalProfile? profile, double weightKg) {
    final bmi = _bmiFor(weightKg, profile);
    final hCm = profile?.heightCm ?? 0;
    showBmiDetailPopup(
      context: context,
      bmi: bmi,
      heightCm: hCm,
      weightPoints: _pointsUpToAnchor,
    );
  }

  void _openDataSourceSheet() {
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
                  'Weight records',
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
                          'No weight records yet. Tap + to add an entry.',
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
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 2),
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
                                '${_toDisplay(pt.value).toStringAsFixed(1)} $_unit',
                                style: TextStyle(
                                  color: mc.textPrimary,
                                  fontSize: 16.5,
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

  ({
    String heroValue,
    String heroUnit,
    String heroSubtitle,
    List<TempoMiChartBar> bars,
    List<({int index, String label})> xAxisTicks,
    List<TempoMiSummaryItem> summaryItems,
    double defaultMaxY,
  }) _buildPeriodData(LocalProfile? profile) {
    final periodLabel = miFormatPeriodLabel(_anchorDate, _selectedTab);
    final byDay = _latestByDay;
    final currentKg = _currentWeight(profile);
    final bmi = _bmiFor(currentKg, profile);
    final targetKg = _suggestedWeight(profile);

    if (_selectedTab == 0) {
      // Latest: 7-day rolling view ending at anchorDate (shows anchor day + recent context)
      final start = _anchorDate.subtract(const Duration(days: 6));
      final bars = <TempoMiChartBar>[];
      final ticks = <({int index, String label})>[];
      for (int i = 0; i < 7; i++) {
        final d = start.add(Duration(days: i));
        final pt = byDay[_dayKey(d)];
        final v = pt != null ? _toDisplay(pt.value) : 0.0;
        final label = DateFormat('M/d').format(d);
        bars.add(
          TempoMiChartBar(
            value: v,
            xLabel: label,
            inspectSubtitle: DateFormat('EEE, MMM d').format(d),
            inspectValue: v > 0 ? '${v.toStringAsFixed(1)} $_unit' : '--',
          ),
        );
        ticks.add((index: i, label: label));
      }
      return (
        heroValue: currentKg > 0 ? _toDisplay(currentKg).toStringAsFixed(1) : '--',
        heroUnit: _unit,
        heroSubtitle: periodLabel,
        bars: bars,
        xAxisTicks: ticks,
        summaryItems: [
          TempoMiSummaryItem(
            value: currentKg > 0 ? _toDisplay(currentKg).toStringAsFixed(1) : '--',
            unit: currentKg > 0 ? _unit : '',
            label: 'Latest',
          ),
          TempoMiSummaryItem(
            value: bmi > 0 ? bmi.toStringAsFixed(1) : '--',
            unit: '',
            label: 'BMI',
            showInfoIcon: true,
            onTap: () => _openBodyCompositionSheet(profile, currentKg),
          ),
          TempoMiSummaryItem(
            value: targetKg > 0 ? _toDisplay(targetKg).toStringAsFixed(1) : '--',
            unit: targetKg > 0 ? _unit : '',
            label: _customTargetKg != null ? 'Target' : 'Suggested',
            showEditChevron: true,
            onTap: _openTargetWeightSheet,
          ),
        ],
        defaultMaxY: _unit == 'lb' ? 200.0 : 90.0,
      );
    }

    if (_selectedTab == 1) {
      // Week: Mon..Sun
      final mon = miWeekStartMonday(_anchorDate);
      const dayLabels = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
      final bars = <TempoMiChartBar>[];
      final vals = <double>[];
      for (int i = 0; i < 7; i++) {
        final d = mon.add(Duration(days: i));
        final pt = byDay[_dayKey(d)];
        final v = pt != null ? _toDisplay(pt.value) : 0.0;
        if (v > 0) vals.add(v);
        bars.add(
          TempoMiChartBar(
            value: v,
            xLabel: dayLabels[i],
            inspectSubtitle: DateFormat('EEE, MMM d').format(d),
            inspectValue: v > 0 ? '${v.toStringAsFixed(1)} $_unit' : '--',
          ),
        );
      }
      final avg = vals.isNotEmpty
          ? vals.reduce((a, b) => a + b) / vals.length
          : 0.0;
      final change = vals.length >= 2 ? vals.last - vals.first : null;
      return (
        heroValue: avg > 0 ? avg.toStringAsFixed(1) : '--',
        heroUnit: _unit,
        heroSubtitle: periodLabel,
        bars: bars,
        xAxisTicks: List.generate(7, (i) => (index: i, label: dayLabels[i])),
        summaryItems: [
          TempoMiSummaryItem(
            value: avg > 0 ? avg.toStringAsFixed(1) : '--',
            unit: avg > 0 ? _unit : '',
            label: 'Average',
          ),
          TempoMiSummaryItem(
            value: change != null
                ? '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)}'
                : '0.0',
            unit: _unit,
            label: 'Change',
          ),
          TempoMiSummaryItem(
            value: bmi > 0 ? bmi.toStringAsFixed(1) : '--',
            unit: '',
            label: 'BMI',
            showInfoIcon: true,
            onTap: () => _openBodyCompositionSheet(profile, currentKg),
          ),
        ],
        defaultMaxY: _unit == 'lb' ? 200.0 : 90.0,
      );
    }

    // M: Calendar month
    final daysInMonth =
        DateUtils.getDaysInMonth(_anchorDate.year, _anchorDate.month);
    final bars = <TempoMiChartBar>[];
    final vals = <double>[];
    for (int d = 1; d <= daysInMonth; d++) {
      final date = DateTime(_anchorDate.year, _anchorDate.month, d);
      final pt = byDay[_dayKey(date)];
      final v = pt != null ? _toDisplay(pt.value) : 0.0;
      if (v > 0) vals.add(v);
      bars.add(
        TempoMiChartBar(
          value: v,
          xLabel: '$d',
          inspectSubtitle: DateFormat('MMM d, yyyy').format(date),
          inspectValue: v > 0 ? '${v.toStringAsFixed(1)} $_unit' : '--',
        ),
      );
    }
    final avg = vals.isNotEmpty
        ? vals.reduce((a, b) => a + b) / vals.length
        : 0.0;
    final change = vals.length >= 2 ? vals.last - vals.first : null;
    final ticks = <({int index, String label})>[
      for (final d in [1, 6, 11, 16, 21, 26])
        if (d <= daysInMonth) (index: d - 1, label: '$d'),
    ];
    return (
      heroValue: avg > 0 ? avg.toStringAsFixed(1) : '--',
      heroUnit: _unit,
      heroSubtitle: periodLabel,
      bars: bars,
      xAxisTicks: ticks,
      summaryItems: [
        TempoMiSummaryItem(
          value: avg > 0 ? avg.toStringAsFixed(1) : '--',
          unit: avg > 0 ? _unit : '',
          label: 'Average',
        ),
        TempoMiSummaryItem(
          value: change != null
              ? '${change > 0 ? '+' : ''}${change.toStringAsFixed(1)}'
              : '0.0',
          unit: _unit,
          label: 'Change',
        ),
        TempoMiSummaryItem(
          value: bmi > 0 ? bmi.toStringAsFixed(1) : '--',
          unit: '',
          label: 'BMI',
          showInfoIcon: true,
          onTap: () => _openBodyCompositionSheet(profile, currentKg),
        ),
      ],
      defaultMaxY: _unit == 'lb' ? 200.0 : 90.0,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profile = context.watch<ActiveProfileProvider>().activeProfile;
    final period = _buildPeriodData(profile);

    return TempoMiMetricScaffold(
      title: 'Weight',
      accentColor: _weightGreen,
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
      autoScaleMin: true,
      integerYAxis: false,
      defaultMaxY: period.defaultMaxY,
      summaryItems: period.summaryItems,
      aboutContent: AboutMetricContent.weight,
      dataSourceLabel: miResolveDataSourceLabel(profile?.displayName),
      loading: _loading,
    );
  }
}
