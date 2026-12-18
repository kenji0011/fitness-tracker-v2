import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/offline_food_catalog.dart';
import '../services/active_profile_provider.dart';
import '../services/nutrition_store_service.dart';
import '../theme/app_colors.dart';
import '../widgets/ios_popover_menu.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/nutrition_visuals.dart';
import '../widgets/quick_log_meal_sheet.dart';
import '../widgets/tempo_food_thumbnail.dart';
import '../widgets/tempo_minimal_primitives.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_toast.dart';

/// Tempo's 100% offline Nutrition, Macros & Intermittent Fasting screen.
/// Features a 7-day concentric 3-ring macro strip, vertical tick calorie meter,
/// semicircular Nutrition Score, side-by-side Protein / Carbs / Fat Bento rings,
/// live intermittent fasting timer, and grouped daily meal log.
class NutritionDetailScreen extends StatefulWidget {
  final DateTime? initialDate;
  final bool embedded;
  final int refreshVersion;

  const NutritionDetailScreen({
    super.key,
    this.initialDate,
    this.embedded = false,
    this.refreshVersion = 0,
  });

  @override
  State<NutritionDetailScreen> createState() => _NutritionDetailScreenState();
}

class _NutritionDetailScreenState extends State<NutritionDetailScreen> {
  final NutritionStoreService _store = NutritionStoreService.instance;
  final GlobalKey _moreButtonKey = GlobalKey();

  late DateTime _selectedDate;
  List<NutritionEntry> _allEntries = const [];
  NutritionTargets _targets = NutritionTargets.defaults;
  FastingState _fasting = FastingState.initial;
  bool _loading = true;

  Timer? _fastTicker;
  DateTime _now = DateTime.now();

  static const List<int> _fastingPresets = [14, 16, 18, 20];

  @override
  void initState() {
    super.initState();
    final base = widget.initialDate ?? DateTime.now();
    _selectedDate = DateTime(base.year, base.month, base.day);
    _load();
  }

  @override
  void didUpdateWidget(covariant NutritionDetailScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshVersion != widget.refreshVersion) {
      _load();
    }
  }

  @override
  void dispose() {
    _fastTicker?.cancel();
    super.dispose();
  }

  void _syncFastingTicker() {
    _fastTicker?.cancel();
    if (_fasting.isActive) {
      _now = DateTime.now();
      _fastTicker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() => _now = DateTime.now());
      });
    }
  }

  Future<void> _load() async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final weightKg = provider.activeProfile?.weightKg ?? 0;

    final results = await Future.wait([
      _store.loadAllEntries(pid),
      _store.loadTargets(pid, fallbackWeightKg: weightKg),
      _store.loadFasting(pid),
    ]);
    if (!mounted) return;

    setState(() {
      _allEntries = results[0] as List<NutritionEntry>;
      _targets = results[1] as NutritionTargets;
      _fasting = results[2] as FastingState;
      _loading = false;
    });
    _syncFastingTicker();
  }

  String get _selectedDateKey => NutritionStoreService.dateKeyFor(_selectedDate);

  List<DateTime> get _weekDays {
    final today = DateTime.now();
    final anchor = DateTime(today.year, today.month, today.day);
    return List<DateTime>.generate(
      7,
      (i) => anchor.subtract(Duration(days: 6 - i)),
      growable: false,
    );
  }

  Future<void> _openLogMeal({MealSlot? slot}) async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.selectionClick();

    final logged = await showQuickLogMealSheet(
      context: context,
      profileId: pid,
      dateKey: _selectedDateKey,
      initialSlot: slot,
    );
    if (logged != null && mounted) {
      provider.notifyDataChanged();
      await _load();
      if (mounted) {
        showTempoToast(context, 'Logged ${logged.name} (${logged.calories} kcal)');
      }
    }
  }

  Future<void> _deleteEntry(NutritionEntry entry) async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.selectionClick();

    await _store.deleteEntry(pid, entry.id);
    if (!mounted) return;
    provider.notifyDataChanged();
    await _load();
    if (mounted) {
      showTempoToast(context, 'Removed ${entry.name}');
    }
  }

  Future<void> _toggleFasting() async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.mediumImpact();

    final FastingState next;
    if (_fasting.isActive) {
      next = await _store.endFast(pid);
      if (mounted) {
        final mins = next.lastCompletedMinutes;
        final h = mins ~/ 60;
        final m = mins % 60;
        showTempoToast(context, 'Fast ended at ${h}h ${m}m');
      }
    } else {
      next = await _store.startFast(pid, targetHours: _fasting.targetHours);
      if (mounted) {
        showTempoToast(context, '${next.protocolLabel} fast started');
      }
    }
    if (!mounted) return;
    provider.notifyDataChanged();
    setState(() {
      _fasting = next;
      _now = DateTime.now();
    });
    _syncFastingTicker();
  }

  Future<void> _selectFastingPreset(int hours) async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.selectionClick();

    final next = await _store.updateFastingTarget(pid, hours);
    if (!mounted) return;
    provider.notifyDataChanged();
    setState(() => _fasting = next);
  }

  void _openMoreMenu() {
    HapticFeedback.selectionClick();
    showTempoPopoverMenu(
      context: context,
      anchorKey: _moreButtonKey,
      actions: [
        TempoPopoverAction(
          label: 'Log meal',
          onTap: () => _openLogMeal(),
        ),
        TempoPopoverAction(
          label: 'Daily targets',
          onTap: _openEditTargetsSheet,
        ),
      ],
    );
  }

  Future<void> _openEditTargetsSheet() async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;

    final weightKg = provider.activeProfile?.weightKg ?? 65.0;

    final saved = await showTempoSheet<NutritionTargets>(
      context: context,
      backgroundColor: AppColors.of(context, listen: false).card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (_) => _DailyTargetsSheetBody(
        initialTargets: _targets,
        weightKg: weightKg,
      ),
    );

    if (saved != null && mounted) {
      await _store.saveTargets(pid, saved);
      provider.notifyDataChanged();
      if (mounted) {
        setState(() => _targets = saved);
        showTempoToast(context, 'Daily nutrition targets updated');
      }
    }
  }

  String _formatElapsed(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    final s = d.inSeconds.remainder(60);
    return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final daySummary = NutritionStoreService.summarizeDay(
      dateKey: _selectedDateKey,
      allEntries: _allEntries,
      targets: _targets,
    );

    final calTarget = math.max(1, _targets.calories);
    final calProgress = (daySummary.calories / calTarget).clamp(0.0, 1.0);
    final calDiff = _targets.calories - daySummary.calories;
    final calColor = daySummary.calories == 0
        ? c.accent
        : (daySummary.calories > (_targets.calories * 1.15)
            ? c.moveRed
            : (daySummary.calories >= (_targets.calories * 0.90) &&
                    daySummary.calories <= (_targets.calories * 1.08)
                ? NutritionColors.goalHit
                : c.accent));

    final fastElapsed = _fasting.elapsed(_now);
    final fastProgress = _fasting.progress(_now);
    final fastGoalHit =
        _fasting.isActive && fastElapsed.inMinutes >= _fasting.targetHours * 60;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          TempoSliverHeader(
            title: 'Nutrition',
            showBackButton: !widget.embedded,
            actions: [
              TempoHeaderAction(
                icon: Icon(
                  CupertinoIcons.add,
                  color: c.textPrimary,
                  size: 21,
                ),
                tooltip: 'Log meal',
                onPressed: () => _openLogMeal(),
              ),
              TempoHeaderAction(
                buttonKey: _moreButtonKey,
                icon: Icon(
                  CupertinoIcons.ellipsis_vertical,
                  color: c.textPrimary,
                  size: 19,
                ),
                tooltip: 'Options',
                onPressed: _openMoreMenu,
              ),
            ],
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              bottomPad + (widget.embedded ? 114 : 28),
            ),
            sliver: SliverList(
              delegate: SliverChildListDelegate([
                // 1. 7-Day Concentric Macro Ring Strip
                _buildWeeklyRingStrip(c),
                const SizedBox(height: 12),

                if (_loading)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 48),
                    child: Center(child: CupertinoActivityIndicator(radius: 13)),
                  )
                else ...[
                  // 2. Hero Calories + Nutrition Score Card
                  AppleCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Calories',
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.baseline,
                                      textBaseline: TextBaseline.alphabetic,
                                      children: [
                                        Text(
                                          NumberFormat('#,###')
                                              .format(daySummary.calories),
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 32,
                                            fontWeight: FontWeight.w800,
                                            letterSpacing: -1.0,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          '/ ${NumberFormat('#,###').format(_targets.calories)} kcal',
                                          style: TextStyle(
                                            color: c.textTertiary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 10,
                                      vertical: 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: calColor.withValues(
                                        alpha: c.isDark ? 0.20 : 0.12,
                                      ),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      calDiff >= 0
                                          ? '${NumberFormat('#,###').format(calDiff)} kcal remaining'
                                          : '${NumberFormat('#,###').format(calDiff.abs())} kcal over target',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: calColor,
                                        fontSize: 11.5,
                                        fontWeight: FontWeight.w700,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 10),
                            NutritionScoreGauge(
                              score: daySummary.nutritionScore,
                              label: daySummary.scoreLabel,
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        CalorieTickMeter(
                          progress: calProgress,
                          activeColor: calColor,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // 3. 3-Column Macro Rings Row (Protein | Carbs | Fat)
                  Row(
                    children: [
                      Expanded(
                        child: MacroRingBentoCard(
                          label: 'Protein',
                          grams: daySummary.proteinG,
                          targetGrams: _targets.proteinG,
                          color: NutritionColors.protein,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MacroRingBentoCard(
                          label: 'Carbs',
                          grams: daySummary.carbsG,
                          targetGrams: _targets.carbsG,
                          color: NutritionColors.carbs,
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: MacroRingBentoCard(
                          label: 'Fat',
                          grams: daySummary.fatG,
                          targetGrams: _targets.fatG,
                          color: NutritionColors.fat,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),

                  // 4. Intermittent Fasting Card
                  _buildFastingCard(
                    c: c,
                    elapsed: fastElapsed,
                    progress: fastProgress,
                    goalHit: fastGoalHit,
                  ),
                  const SizedBox(height: 14),

                  // 5. Logged Meals Section
                  _buildMealsSection(daySummary, c),
                ],
              ]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWeeklyRingStrip(AppColors c) {
    final days = _weekDays;
    final proTarget = math.max(1, _targets.proteinG);
    final carbTarget = math.max(1, _targets.carbsG);
    final fatTarget = math.max(1, _targets.fatG);

    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: days.map((day) {
          final key = NutritionStoreService.dateKeyFor(day);
          final isSel = key == _selectedDateKey;
          final summary = NutritionStoreService.summarizeDay(
            dateKey: key,
            allEntries: _allEntries,
            targets: _targets,
          );
          final weekday = DateFormat('E').format(day).substring(0, 1);

          return Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () {
                HapticFeedback.selectionClick();
                setState(() => _selectedDate = day);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: isSel ? c.searchBg : Colors.transparent,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      weekday,
                      style: TextStyle(
                        color: isSel ? c.accent : c.textTertiary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${day.day}',
                      style: TextStyle(
                        color: isSel ? c.textPrimary : c.textSecondary,
                        fontSize: 13,
                        fontWeight: isSel ? FontWeight.w800 : FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: 6),
                    MiniMacroRings(
                      size: 32,
                      proteinProgress: summary.proteinG / proTarget,
                      carbsProgress: summary.carbsG / carbTarget,
                      fatProgress: summary.fatG / fatTarget,
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _buildFastingCard({
    required AppColors c,
    required Duration elapsed,
    required double progress,
    required bool goalHit,
  }) {
    final timeStr = _fasting.isActive
        ? _formatElapsed(elapsed)
        : '${_fasting.targetHours}:00:00';
    final stageStr = _fasting.stageLabel(_now);
    final timeFmt = DateFormat('h:mm a');
    final eatHours = 24 - _fasting.targetHours;

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean single-line header (no duplicate protocol pill)
          Row(
            children: [
              Expanded(
                child: Text(
                  'Intermittent Fasting',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              if (_fasting.completedFasts > 0)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.searchBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${_fasting.completedFasts} done',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),

          // Panoramic 240° Open Arc Fasting Gauge
          Center(
            child: FastingArcGauge(
              progress: progress,
              isActive: _fasting.isActive,
              goalReached: goalHit,
              timeLabel: timeStr,
              stageLabel: stageStr,
              targetHours: _fasting.targetHours,
            ),
          ),
          const SizedBox(height: 12),

          // Hairline 2-column window telemetry
          TempoHairlineStatGrid(
            cells: _fasting.isActive && _fasting.startedAt != null
                ? [
                    TempoStatCell(
                      label: 'STARTED',
                      value: timeFmt.format(_fasting.startedAt!.toLocal()),
                    ),
                    TempoStatCell(
                      label: 'ENDS AT',
                      value: timeFmt.format(_fasting.targetEndAt!.toLocal()),
                    ),
                  ]
                : [
                    TempoStatCell(
                      label: 'FAST WINDOW',
                      value: '${_fasting.targetHours}h',
                    ),
                    TempoStatCell(
                      label: 'EAT WINDOW',
                      value: '${eatHours}h',
                    ),
                  ],
          ),
          const SizedBox(height: 14),

          // Solid Protocol Presets (14:10 | 16:8 | 18:6 | 20:4)
          Row(
            children: _fastingPresets.map((hrs) {
              final active = _fasting.targetHours == hrs;
              final eat = 24 - hrs;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: hrs == _fastingPresets.last ? 0 : 7,
                  ),
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => _selectFastingPreset(hrs),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 160),
                      height: 36,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: active ? c.textPrimary : c.searchBg,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Text(
                        '$hrs:$eat',
                        style: TextStyle(
                          color: active ? c.card : c.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),

          // Solid Primary Fasting CTA
          TempoBouncyButton(
            height: 48,
            backgroundColor: _fasting.isActive
                ? (goalHit ? NutritionColors.goalHit : c.searchBg)
                : NutritionColors.fasting,
            foregroundColor:
                _fasting.isActive && !goalHit ? c.textPrimary : Colors.white,
            onPressed: _toggleFasting,
            child: Text(
              _fasting.isActive
                  ? (goalHit ? 'Complete Fast' : 'End Fast')
                  : 'Start Fast',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMealsSection(DailyNutritionSummary daySummary, AppColors c) {
    final isToday = _selectedDateKey == NutritionStoreService.dateKeyFor(DateTime.now());
    final dayTitle = isToday
        ? "Today's Meals"
        : DateFormat('MMM d').format(_selectedDate);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Row(
            children: [
              Text(
                dayTitle,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.3,
                ),
              ),
              const Spacer(),
              GestureDetector(
                onTap: () => _openLogMeal(),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(CupertinoIcons.add, size: 14, color: Colors.white),
                      SizedBox(width: 4),
                      Text(
                        'Log Meal',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),

        if (daySummary.entries.isEmpty)
          AppleCard(
            borderRadius: 22,
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: Column(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: c.searchBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.eco_rounded,
                    size: 22,
                    color: c.accent,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  'No meals logged yet',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 14),
                TempoBouncyButton(
                  height: 46,
                  backgroundColor: c.accent,
                  foregroundColor: Colors.white,
                  onPressed: () => _openLogMeal(),
                  child: const Text(
                    'Log First Meal',
                    style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          )
        else
          ...MealSlot.values.map((slot) {
            final items =
                daySummary.entries.where((e) => e.slot == slot).toList();
            if (items.isEmpty) return const SizedBox.shrink();
            final slotKcal = items.fold<int>(0, (s, e) => s + e.calories);
            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: AppleCard(
                borderRadius: 22,
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          slot.label,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '$slotKcal kcal',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(width: 8),
                        GestureDetector(
                          onTap: () => _openLogMeal(slot: slot),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: c.searchBg,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(
                              CupertinoIcons.add,
                              size: 14,
                              color: c.textPrimary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    for (int i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 16,
                          thickness: 0.7,
                          color: c.divider,
                        ),
                      _buildEntryRow(items[i], c),
                    ],
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }

  Widget _buildEntryRow(NutritionEntry entry, AppColors c) {
    final matchedFood = OfflineFoodCatalog.matchByName(entry.name);
    return Row(
      children: [
        TempoFoodThumbnail(
          assetPath: matchedFood?.imageAsset,
          category: matchedFood?.category,
          size: 42,
          borderRadius: 12,
        ),
        const SizedBox(width: 11),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                entry.name,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${entry.servingLabel}   P ${entry.proteinG.round()}g  C ${entry.carbsG.round()}g  F ${entry.fatG.round()}g',
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        Text(
          '${entry.calories} kcal',
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 13.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 6),
        GestureDetector(
          onTap: () => _deleteEntry(entry),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: Icon(
              CupertinoIcons.trash,
              size: 15,
              color: c.textTertiary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Interactive Daily Nutrition Targets bottom sheet with active Cut / Maintain /
/// Lean Bulk presets, hero calorie stepper, live 3-color macro ratio bar, and
/// hairline-divided Protein / Carbs / Fat rows with ghost-free tabular inputs.
class _DailyTargetsSheetBody extends StatefulWidget {
  final NutritionTargets initialTargets;
  final double weightKg;

  const _DailyTargetsSheetBody({
    required this.initialTargets,
    required this.weightKg,
  });

  @override
  State<_DailyTargetsSheetBody> createState() => _DailyTargetsSheetBodyState();
}

class _DailyTargetsSheetBodyState extends State<_DailyTargetsSheetBody> {
  late final TextEditingController _calCtrl;
  late final TextEditingController _proCtrl;
  late final TextEditingController _carbCtrl;
  late final TextEditingController _fatCtrl;

  String? _activePreset;

  @override
  void initState() {
    super.initState();
    _calCtrl = TextEditingController(text: '${widget.initialTargets.calories}');
    _proCtrl = TextEditingController(text: '${widget.initialTargets.proteinG}');
    _carbCtrl = TextEditingController(text: '${widget.initialTargets.carbsG}');
    _fatCtrl = TextEditingController(text: '${widget.initialTargets.fatG}');
  }

  @override
  void dispose() {
    _calCtrl.dispose();
    _proCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  int get _cal =>
      (int.tryParse(_calCtrl.text.trim()) ?? widget.initialTargets.calories)
          .clamp(800, 7000);
  int get _pro =>
      (int.tryParse(_proCtrl.text.trim()) ?? widget.initialTargets.proteinG)
          .clamp(30, 450);
  int get _carb =>
      (int.tryParse(_carbCtrl.text.trim()) ?? widget.initialTargets.carbsG)
          .clamp(20, 900);
  int get _fat =>
      (int.tryParse(_fatCtrl.text.trim()) ?? widget.initialTargets.fatG)
          .clamp(15, 300);

  int get _macroComputedKcal => _pro * 4 + _carb * 4 + _fat * 9;

  void _applyPreset(String name, double kcalMult, double proPerKg) {
    HapticFeedback.selectionClick();
    final w = widget.weightKg > 30 ? widget.weightKg : 65.0;
    final cal = (w * 31.0 * kcalMult).round().clamp(1300, 4500);
    final pro = (w * proPerKg).round().clamp(70, 260);
    final fat = ((cal * 0.27) / 9.0).round().clamp(35, 140);
    final carb = (((cal - pro * 4 - fat * 9)) / 4.0).round().clamp(60, 550);
    setState(() {
      _activePreset = name;
      _calCtrl.text = '$cal';
      _proCtrl.text = '$pro';
      _carbCtrl.text = '$carb';
      _fatCtrl.text = '$fat';
    });
  }

  void _nudge(
    TextEditingController ctrl,
    int delta,
    int minVal,
    int maxVal,
  ) {
    HapticFeedback.selectionClick();
    final cur = int.tryParse(ctrl.text.trim()) ?? minVal;
    final next = (cur + delta).clamp(minVal, maxVal);
    setState(() {
      _activePreset = null;
      ctrl.text = '$next';
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final kb = MediaQuery.viewInsetsOf(context).bottom;
    final safe = MediaQuery.paddingOf(context).bottom;
    final proKcal = _pro * 4;
    final carbKcal = _carb * 4;
    final fatKcal = _fat * 9;
    final totalMacroKcal = math.max(1, proKcal + carbKcal + fatKcal);
    final proPct = (proKcal / totalMacroKcal * 100).round();
    final carbPct = (carbKcal / totalMacroKcal * 100).round();
    final fatPct = math.max(0, 100 - proPct - carbPct);
    final kcalDiff = (_cal - _macroComputedKcal).abs();

    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(20, 4, 20, (kb > 0 ? kb : safe) + 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Text(
                  'Daily Nutrition Targets',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.35,
                  ),
                ),
              ),
              GestureDetector(
                onTap: () => Navigator.of(context).pop(),
                child: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: c.searchBg,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    CupertinoIcons.xmark,
                    size: 16,
                    color: c.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Active Goal Presets (Cut / Maintain / Lean Bulk)
          Row(
            children: [
              Expanded(
                child: _presetButton(
                  'Cut',
                  active: _activePreset == 'Cut',
                  onTap: () => _applyPreset('Cut', 0.84, 2.1),
                  c: c,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _presetButton(
                  'Maintain',
                  active: _activePreset == 'Maintain',
                  onTap: () => _applyPreset('Maintain', 1.0, 1.9),
                  c: c,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _presetButton(
                  'Lean Bulk',
                  active: _activePreset == 'Lean Bulk',
                  onTap: () => _applyPreset('Lean Bulk', 1.14, 2.0),
                  c: c,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Hero Calorie Target Card with -50 / +50 Steppers
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
            decoration: BoxDecoration(
              color: c.searchBg,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Column(
              children: [
                Text(
                  'DAILY CALORIES',
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.7,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    _circleStepper(
                      icon: CupertinoIcons.minus,
                      onTap: () => _nudge(_calCtrl, -50, 800, 7000),
                      c: c,
                    ),
                    const SizedBox(width: 14),
                    SizedBox(
                      width: 112,
                      child: TextField(
                        controller: _calCtrl,
                        textAlign: TextAlign.center,
                        keyboardType: TextInputType.number,
                        onChanged: (_) =>
                            setState(() => _activePreset = null),
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 30,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.9,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                        decoration: const InputDecoration(
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                          isDense: true,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    _circleStepper(
                      icon: CupertinoIcons.plus,
                      onTap: () => _nudge(_calCtrl, 50, 800, 7000),
                      c: c,
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  'kcal / day',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (kcalDiff >= 40) ...[
                  const SizedBox(height: 8),
                  GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() {
                        _activePreset = null;
                        _calCtrl.text = '$_macroComputedKcal';
                      });
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        'Sync with macros ($_macroComputedKcal kcal)',
                        style: TextStyle(
                          color: c.accent,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 14),

          // Live 3-color Macro Ratio Bar + Split Legend
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 7,
              child: Row(
                children: [
                  Expanded(
                    flex: math.max(1, proKcal),
                    child: const ColoredBox(color: NutritionColors.protein),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    flex: math.max(1, carbKcal),
                    child: const ColoredBox(color: NutritionColors.carbs),
                  ),
                  const SizedBox(width: 2),
                  Expanded(
                    flex: math.max(1, fatKcal),
                    child: const ColoredBox(color: NutritionColors.fat),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // Hairline-Divided Macro Rows
          _macroRow(
            label: 'Protein',
            pct: proPct,
            color: NutritionColors.protein,
            controller: _proCtrl,
            minVal: 30,
            maxVal: 450,
            c: c,
          ),
          Divider(height: 1, thickness: 0.5, color: c.divider),
          _macroRow(
            label: 'Carbs',
            pct: carbPct,
            color: NutritionColors.carbs,
            controller: _carbCtrl,
            minVal: 20,
            maxVal: 900,
            c: c,
          ),
          Divider(height: 1, thickness: 0.5, color: c.divider),
          _macroRow(
            label: 'Fat',
            pct: fatPct,
            color: NutritionColors.fat,
            controller: _fatCtrl,
            minVal: 15,
            maxVal: 300,
            c: c,
          ),
          const SizedBox(height: 18),

          // Solid Primary Save CTA
          TempoBouncyButton(
            height: 50,
            backgroundColor: c.accent,
            foregroundColor: Colors.white,
            onPressed: () {
              HapticFeedback.lightImpact();
              Navigator.of(context).pop(
                NutritionTargets(
                  calories: _cal,
                  proteinG: _pro,
                  carbsG: _carb,
                  fatG: _fat,
                ),
              );
            },
            child: const Text(
              'Save Targets',
              style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }

  Widget _presetButton(
    String label, {
    required bool active,
    required VoidCallback onTap,
    required AppColors c,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        height: 38,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: active ? c.textPrimary : c.searchBg,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? c.card : c.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }

  Widget _circleStepper({
    required IconData icon,
    required VoidCallback onTap,
    required AppColors c,
    double size = 34,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: c.card,
          shape: BoxShape.circle,
          border: Border.all(color: c.cardBorder, width: 0.7),
        ),
        child: Icon(icon, size: 15, color: c.textPrimary),
      ),
    );
  }

  Widget _macroRow({
    required String label,
    required int pct,
    required Color color,
    required TextEditingController controller,
    required int minVal,
    required int maxVal,
    required AppColors c,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Container(
            width: 9,
            height: 9,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Row(
              children: [
                Text(
                  label,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  '$pct%',
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          _circleStepper(
            icon: CupertinoIcons.minus,
            size: 30,
            onTap: () => _nudge(controller, -5, minVal, maxVal),
            c: c,
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 58,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Expanded(
                  child: TextField(
                    controller: controller,
                    textAlign: TextAlign.right,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() => _activePreset = null),
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                    decoration: const InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Text(
                  'g',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          _circleStepper(
            icon: CupertinoIcons.plus,
            size: 30,
            onTap: () => _nudge(controller, 5, minVal, maxVal),
            c: c,
          ),
        ],
      ),
    );
  }
}
