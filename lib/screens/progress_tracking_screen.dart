import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:jiggicons/jiggicons.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/muscle_recovery_service.dart';
import '../services/progress_tracking_service.dart';
import '../services/tempo_rust_db.dart';
import '../services/weight_unit_helper.dart';
import '../services/workout_history_service.dart';
import '../theme/app_colors.dart';
import '../widgets/anatomy_3d_viewer.dart';
import '../widgets/bitchord_segmented_slider.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/muscle_recovery_body_map.dart';
import '../widgets/streak_heatmap_card.dart';
import '../widgets/strength_analytics_cards.dart';
import '../widgets/tempo_jigg_icon.dart';
import '../widgets/tempo_minimal_primitives.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_spotlight_tour.dart';
import 'progress_album_screen.dart';

class ProgressTrackingScreen extends StatefulWidget {
  final bool embedded;
  final int refreshVersion;
  final int? requestedTab;
  final int requestedTabNonce;

  const ProgressTrackingScreen({
    super.key,
    this.embedded = false,
    this.refreshVersion = 0,
    this.requestedTab,
    this.requestedTabNonce = 0,
  });

  @override
  State<ProgressTrackingScreen> createState() => _ProgressTrackingScreenState();
}

class _ProgressTrackingScreenState extends State<ProgressTrackingScreen>
    with SingleTickerProviderStateMixin {
  int _selectedTab = 0; // 0 = Overview, 1 = Recovery, 2 = PRs
  String _selectedCategory = 'All';
  int? _expandedCardIndex;
  bool _loading = true;

  int _currentStreak = 0;
  int _longestStreak = 0;
  String _weightUnit = 'kg';
  ExerciseRecord? _highestWeight;
  List<ExerciseRecord> _records = [];
  List<WorkoutHistory> _workoutHistory = [];
  List<LocalDailyActivity> _dailyHistory = [];
  Set<String> _workoutDayKeys = {};

  // Memoized analytics (computed in _load(), never inside build())
  MuscleRecoveryReport _recoveryReport = MuscleRecoveryService.computeRecovery(
    records: const [],
    workouts: const [],
  );
  StrengthAnalyticsSnapshot _strengthAnalytics =
      MuscleRecoveryService.computeStrengthAnalytics(
    records: const [],
    workouts: const [],
  );

  late final PageController _pageController;
  late final AnimationController _entranceController;
  bool _wasTickerEnabled = false;
  bool _needsRefresh = false;
  bool _hasPlayedEntrance = false;
  final GlobalKey _albumHintKey = GlobalKey();
  final GlobalKey _segmentHintKey = GlobalKey();

  static const _categories = [
    'All',
    'Chest',
    'Back',
    'Shoulders',
    'Arms',
    'Abs',
    'Legs',
  ];

  @override
  void initState() {
    super.initState();
    if (widget.requestedTab != null) {
      _selectedTab = widget.requestedTab!.clamp(0, 2);
    }
    _pageController = PageController(initialPage: _selectedTab);
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 640),
    );
    // Pre-warm compact 3D anatomy mesh so switching to Recovery renders on Frame 0
    TempoAnatomyMeshData.load();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (enabled && !_wasTickerEnabled) {
      if (_needsRefresh) {
        _needsRefresh = false;
        _load();
      } else if (!_loading) {
        _maybeShowSpotlight();
      }
    }
    _wasTickerEnabled = enabled;
  }

  void _maybeShowSpotlight() {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null || pid.isEmpty) return;
    TempoSpotlightTour.showIfNeeded(
      context: context,
      profileId: pid,
      screenId: 'progress',
      steps: [
        TempoSpotlightStep(
          targetKey: _albumHintKey,
          title: 'Progress photos & compare',
          description:
              'Save private check-in photos and compare Before & After with an interactive slider.',
          borderRadius: 999,
          padding: const EdgeInsets.all(6),
        ),
        TempoSpotlightStep(
          targetKey: _segmentHintKey,
          title: 'Overview, Recovery & PRs',
          description:
              'Switch tabs to view weekly volume, rotate and zoom the 3D muscle map, or inspect exercise PRs.',
          borderRadius: 24,
        ),
      ],
    );
  }

  void _switchTab(int idx, {bool animate = true}) {
    final target = idx.clamp(0, 2);
    if (_selectedTab == target &&
        _pageController.hasClients &&
        (_pageController.page?.round() == target)) {
      return;
    }
    setState(() {
      _selectedTab = target;
      _expandedCardIndex = null;
    });
    if (!_pageController.hasClients) return;
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    if (!animate || reduced) {
      _pageController.jumpToPage(target);
    } else {
      _pageController.animateToPage(
        target,
        duration: TempoAnimationSpeedService.instance.scale(
          const Duration(milliseconds: 260),
        ),
        curve: Curves.easeOutCubic,
      );
    }
  }

  @override
  void didUpdateWidget(covariant ProgressTrackingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.requestedTab != null &&
        widget.requestedTabNonce != oldWidget.requestedTabNonce) {
      _switchTab(widget.requestedTab!.clamp(0, 2));
    }
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      if (TickerMode.of(context)) {
        _needsRefresh = false;
        _load();
      } else {
        _needsRefresh = true;
      }
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _entranceController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;

    final progressService = ProgressTrackingService(profileId: pid);
    final historyService = WorkoutHistoryService(profileId: pid);
    final db = TempoRustDb.instance;

    final results = await Future.wait([
      progressService.getCurrentStreak(),
      progressService.getLongestStreak(),
      progressService.getHighestWeightRecord(),
      progressService.getExerciseRecordsByCategory(_selectedCategory),
      historyService.getWorkoutHistory(),
      db.getDailyActivityHistory(pid, limit: 90),
      WeightUnitHelper.loadUnit(pid),
    ]);

    if (!mounted) return;
    final records = results[3] as List<ExerciseRecord>;
    final workouts = results[4] as List<WorkoutHistory>;
    final unit = results[6] as String;
    final dayKeys = workouts
        .where((w) => !w.isCheated)
        .map((w) => DateFormat('yyyy-MM-dd').format(w.completedAt.toLocal()))
        .toSet();
    final recoveryReport = MuscleRecoveryService.computeRecovery(
      records: records,
      workouts: workouts,
    );
    final strengthAnalytics = MuscleRecoveryService.computeStrengthAnalytics(
      records: records,
      workouts: workouts,
    );

    setState(() {
      _weightUnit = unit;
      _currentStreak = results[0] as int;
      _longestStreak = results[1] as int;
      _highestWeight = results[2] as ExerciseRecord?;
      _records = records;
      _workoutHistory = workouts;
      _dailyHistory = results[5] as List<LocalDailyActivity>;
      _workoutDayKeys = dayKeys;
      _recoveryReport = recoveryReport;
      _strengthAnalytics = strengthAnalytics;
      _loading = false;
    });
    if (!_hasPlayedEntrance) {
      _hasPlayedEntrance = true;
      _entranceController.forward(from: 0);
    }
    if (mounted && TickerMode.of(context)) {
      _maybeShowSpotlight();
    }
  }

  Widget _stagger(int slot, Widget child) {
    final start = (slot * 0.12).clamp(0.0, 0.50);
    final end = (start + 0.50).clamp(0.0, 1.0);
    final anim = CurvedAnimation(
      parent: _entranceController,
      curve: Interval(start, end, curve: Curves.easeOutCubic),
    );
    return AnimatedBuilder(
      animation: anim,
      builder: (context, c) {
        if (anim.value >= 0.999) return c!;
        return Opacity(
          opacity: anim.value,
          child: Transform.translate(
            offset: Offset(0, 16 * (1.0 - anim.value)),
            child: c,
          ),
        );
      },
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final bottomPad = widget.embedded ? safeBottom + 112.0 : safeBottom + 32.0;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: _loading
          ? Center(child: CupertinoActivityIndicator(color: c.accent))
          : Column(
              children: [
                // Fixed Top Header + Segmented Slider (zero layout shift on tab change)
                Padding(
                  padding: EdgeInsets.fromLTRB(18, topPad + 8, 18, 10),
                  child: Column(
                    children: [
                      SizedBox(
                        height: 44,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            if (!widget.embedded)
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TempoGlassCircleButton(
                                  tooltip: 'Back',
                                  icon: TempoBackChevron(
                                    color: c.textPrimary,
                                    size: 20,
                                  ),
                                  onPressed: () => Navigator.of(context).maybePop(),
                                ),
                              ),
                            Center(
                              child: Text(
                                'Progress',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.35,
                                ),
                              ),
                            ),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TempoGlassCircleButton(
                                key: _albumHintKey,
                                tooltip: 'Progress Album',
                                icon: TempoJiggIcon(
                                  'camera',
                                  variant: JiggIconVariant.outline,
                                  size: 20,
                                  color: c.textPrimary,
                                  trigger: JiggIconTrigger.none,
                                  fallbackIcon:
                                      CupertinoIcons.photo_on_rectangle,
                                ),
                                onPressed: () async {
                                  await pushTempoMorphRoute<void>(
                                    context: context,
                                    sourceKey: _albumHintKey,
                                    sourceBorderRadius: 999,
                                    builder: (_) => const ProgressAlbumScreen(),
                                  );
                                  if (mounted) _load();
                                },
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        key: _segmentHintKey,
                        child: BitChordSegmentedSlider(
                          height: 44,
                          selectedIndex: _selectedTab,
                          labels: const ['Overview', 'Recovery', 'PRs'],
                          onChanged: (idx) {
                            HapticFeedback.selectionClick();
                            _switchTab(idx);
                          },
                        ),
                      ),
                    ],
                  ),
                ),

                // Pure-GPU Keep-Alive PageView (zero rebuild/sliver-snap stutter at 120Hz)
                Expanded(
                  child: PageView(
                    controller: _pageController,
                    physics: const NeverScrollableScrollPhysics(),
                    children: [
                      _KeepAliveProgressPage(
                        key: const ValueKey('progress_tab_overview'),
                        onRefresh: _load,
                        bottomPadding: bottomPad,
                        child: _buildOverviewTab(_strengthAnalytics),
                      ),
                      _KeepAliveProgressPage(
                        key: const ValueKey('progress_tab_recovery'),
                        onRefresh: _load,
                        bottomPadding: bottomPad,
                        child: _buildRecoveryTab(_recoveryReport),
                      ),
                      _KeepAliveProgressPage(
                        key: const ValueKey('progress_tab_prs'),
                        onRefresh: _load,
                        bottomPadding: bottomPad,
                        child: _buildPrsTab(c),
                      ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }

  Widget _buildOverviewTab(StrengthAnalyticsSnapshot strengthAnalytics) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stagger(
          0,
          _MomentumHeroCard(
            currentStreak: _currentStreak,
            longestStreak: _longestStreak,
            totalWorkouts: _workoutHistory.where((w) => !w.isCheated).length,
            workoutDayKeys: _workoutDayKeys,
          ),
        ),
        const SizedBox(height: 14),
        _stagger(
          1,
          WeeklyVolumeMatrixCard(
            analytics: strengthAnalytics,
            weightUnit: _weightUnit,
          ),
        ),
        const SizedBox(height: 14),
        _stagger(
          1,
          StrengthOverviewRow(
            analytics: strengthAnalytics,
            weightUnit: _weightUnit,
          ),
        ),
        const SizedBox(height: 14),
        _stagger(
          2,
          StreakHeatmapCard(
            dailyHistory: _dailyHistory,
            workoutDayKeys: _workoutDayKeys,
          ),
        ),
      ],
    );
  }

  Widget _buildRecoveryTab(MuscleRecoveryReport recoveryReport) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MuscleRecoveryCard(report: recoveryReport),
      ],
    );
  }

  Widget _buildPrsTab(AppColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: _categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final cat = _categories[idx];
              final selected = cat == _selectedCategory;
              return _AnimatedFilterChip(
                label: cat,
                selected: selected,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedCategory = cat;
                    _expandedCardIndex = null;
                  });
                  _load();
                },
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        if (_records.isEmpty)
          const _EmptyProgressCard(
            icon: Icons.bar_chart_rounded,
            title: 'No PRs yet',
            subtitle: 'Log weighted sets in Workout to track personal records.',
          )
        else
          ..._records.asMap().entries.map((entry) {
            final idx = entry.key;
            final r = entry.value;
            final isTopPr = _highestWeight != null &&
                r.exerciseName == _highestWeight!.exerciseName &&
                r.weightUsed == _highestWeight!.weightUsed &&
                r.weightUsed > 0;
            final isExpanded = _expandedCardIndex == idx;

            return Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _ExpandableExerciseCard(
                record: r,
                weightUnit: _weightUnit,
                isTopPr: isTopPr,
                isExpanded: isExpanded,
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _expandedCardIndex = isExpanded ? null : idx;
                  });
                },
              ),
            );
          }),
      ],
    );
  }
}

/// Hero consistency card with animated count-up streak + 7-day calendar strip.
class _MomentumHeroCard extends StatelessWidget {
  final int currentStreak;
  final int longestStreak;
  final int totalWorkouts;
  final Set<String> workoutDayKeys;

  const _MomentumHeroCard({
    required this.currentStreak,
    required this.longestStreak,
    required this.totalWorkouts,
    required this.workoutDayKeys,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final now = DateTime.now();
    // Monday..Sunday of current week
    final monday = now.subtract(Duration(days: now.weekday - 1));

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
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
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          CupertinoIcons.flame,
                          size: 15,
                          color: currentStreak > 0
                              ? c.textPrimary
                              : c.textSecondary,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          'Streak',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.1,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    TweenAnimationBuilder<double>(
                      tween: Tween<double>(
                        begin: 0,
                        end: currentStreak.toDouble(),
                      ),
                      duration: const Duration(milliseconds: 650),
                      curve: Curves.easeOutCubic,
                      builder: (_, val, __) => Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '${val.round()}',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 34,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -1.1,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(
                            val.round() == 1 ? 'day' : 'days',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 15,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _MinimalStatColumn(
                    label: 'Best',
                    value: '${longestStreak}d',
                  ),
                  Container(
                    width: 1,
                    height: 28,
                    margin: const EdgeInsets.symmetric(horizontal: 14),
                    color: c.divider,
                  ),
                  _MinimalStatColumn(
                    label: 'Total',
                    value: '$totalWorkouts',
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: c.divider),
          const SizedBox(height: 14),
          // 7-day consistency indicator strip (Mon - Sun)
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(7, (i) {
              final day = monday.add(Duration(days: i));
              final key = DateFormat('yyyy-MM-dd').format(day);
              final isToday = DateFormat('yyyy-MM-dd').format(now) == key;
              final done = workoutDayKeys.contains(key);
              final dayLetter = DateFormat('E').format(day).substring(0, 1);

              return Column(
                children: [
                  AnimatedContainer(
                    duration: Duration(milliseconds: 260 + i * 45),
                    curve: Curves.easeOutCubic,
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: done
                          ? c.textPrimary
                          : (c.isDark
                              ? Colors.white.withValues(alpha: 0.055)
                              : Colors.black.withValues(alpha: 0.04)),
                      border: !done && isToday
                          ? Border.all(
                              color: c.textPrimary.withValues(alpha: 0.65),
                              width: 1.2,
                            )
                          : null,
                    ),
                    child: Center(
                      child: done
                          ? Icon(
                              CupertinoIcons.checkmark_alt,
                              color: c.isDark ? Colors.black : Colors.white,
                              size: 16,
                            )
                          : Text(
                              '${day.day}',
                              style: TextStyle(
                                color: isToday ? c.textPrimary : c.textTertiary,
                                fontSize: 12,
                                fontWeight:
                                    isToday ? FontWeight.w700 : FontWeight.w600,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    dayLetter,
                    style: TextStyle(
                      color: isToday ? c.textPrimary : c.textTertiary,
                      fontSize: 11,
                      fontWeight: isToday ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                ],
              );
            }),
          ),
        ],
      ),
    );
  }
}

class _MinimalStatColumn extends StatelessWidget {
  final String label;
  final String value;

  const _MinimalStatColumn({
    required this.label,
    required this.value,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          label,
          style: TextStyle(
            color: c.textTertiary,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 17,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ],
    );
  }
}

class _AnimatedFilterChip extends StatefulWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _AnimatedFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  State<_AnimatedFilterChip> createState() => _AnimatedFilterChipState();
}

class _AnimatedFilterChipState extends State<_AnimatedFilterChip> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.94 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 8),
          decoration: BoxDecoration(
            color: widget.selected ? c.accent : c.searchBg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            widget.label,
            style: TextStyle(
              color: widget.selected ? Colors.white : c.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _ExpandableExerciseCard extends StatelessWidget {
  final ExerciseRecord record;
  final String weightUnit;
  final bool isTopPr;
  final bool isExpanded;
  final VoidCallback onTap;

  const _ExpandableExerciseCard({
    required this.record,
    required this.weightUnit,
    required this.isTopPr,
    required this.isExpanded,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final estVolumeKg =
        record.weightUsed * record.setsPerformed * record.repsPerformed;
    final estVolumeDisplay =
        WeightUnitHelper.toDisplay(estVolumeKg, weightUnit);
    final focusText =
        record.bodyFocus.isNotEmpty ? record.bodyFocus : 'Workout';

    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
      onTap: onTap,
      child: AnimatedSize(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        alignment: Alignment.topCenter,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              record.exerciseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                          ),
                          if (isTopPr) ...[
                            const SizedBox(width: 8),
                            const TempoInvertedPill(label: 'TOP PR'),
                          ],
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$focusText · ${record.setsPerformed}×${record.repsPerformed}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w500,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(
                  record.weightUsed > 0
                      ? WeightUnitHelper.format(
                          record.weightUsed,
                          weightUnit,
                        )
                      : 'Bodyweight',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(width: 6),
                AnimatedRotation(
                  turns: isExpanded ? 0.5 : 0.0,
                  duration: const Duration(milliseconds: 220),
                  child: Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: c.textTertiary,
                  ),
                ),
              ],
            ),
            if (isExpanded) ...[
              const SizedBox(height: 12),
              TempoHairlineStatGrid(
                showBottomHairline: false,
                cellPadding: const EdgeInsets.fromLTRB(6, 10, 6, 2),
                cells: [
                  TempoStatCell(
                    label: 'DATE',
                    value: record.timestamp != null
                        ? DateFormat('MMM d')
                            .format(record.timestamp!.toLocal())
                        : 'Recent',
                  ),
                  TempoStatCell(
                    label: 'VOLUME',
                    value: estVolumeKg > 0
                        ? '${estVolumeDisplay.toStringAsFixed(0)} $weightUnit'
                        : '${record.setsPerformed * record.repsPerformed} reps',
                  ),
                  TempoStatCell(
                    label: 'LEVEL',
                    value: record.level.isNotEmpty ? record.level : 'Standard',
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyProgressCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyProgressCard({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
      child: Column(
        children: [
          Icon(icon, color: c.textTertiary, size: 28),
          const SizedBox(height: 12),
          Text(
            title,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            subtitle,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 13.5,
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }
}

/// Keep-alive scrollable container for each Progress tab page so switching
/// between Overview, Recovery, and PRs slides purely on GPU with zero
/// subtree teardown or layout snap at 120Hz.
class _KeepAliveProgressPage extends StatefulWidget {
  final Future<void> Function() onRefresh;
  final double bottomPadding;
  final Widget child;

  const _KeepAliveProgressPage({
    super.key,
    required this.onRefresh,
    required this.bottomPadding,
    required this.child,
  });

  @override
  State<_KeepAliveProgressPage> createState() => _KeepAliveProgressPageState();
}

class _KeepAliveProgressPageState extends State<_KeepAliveProgressPage>
    with AutomaticKeepAliveClientMixin {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final c = AppColors.of(context);
    return RepaintBoundary(
      child: RefreshIndicator(
        color: c.accent,
        onRefresh: widget.onRefresh,
        child: SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.fromLTRB(18, 4, 18, widget.bottomPadding),
          child: widget.child,
        ),
      ),
    );
  }
}
