import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../data/exercise_data2.dart';
import '../data/fitness_journey_workouts.dart';
import '../models/local_profile.dart';
import '../models/workout_model.dart';
import '../services/active_profile_provider.dart';
import '../services/animation_speed_service.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/bitchord_segmented_slider.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_spotlight_tour.dart';
import '../widgets/tempo_spring_physics.dart';
import '../widgets/tempo_toast.dart';
import '../widgets/workout_program_card.dart';
import 'custom_workout_builder_screen.dart';
import 'fitness_journey_detail_screen.dart';
import 'workout_detail_screen.dart';

class _QuickWorkoutMeta {
  final String journeyId;
  final String shortLabel;
  final String journeyName;
  final String subtitle;
  final String thumb;
  final Color color;
  final IconData icon;

  const _QuickWorkoutMeta({
    required this.journeyId,
    required this.shortLabel,
    required this.journeyName,
    required this.subtitle,
    required this.thumb,
    required this.color,
    required this.icon,
  });
}

class WorkoutScreen extends StatefulWidget {
  final bool showChatbot;
  final int refreshVersion;
  final VoidCallback? onOpenHistory;

  const WorkoutScreen({
    super.key,
    this.showChatbot = false,
    this.refreshVersion = 0,
    this.onOpenHistory,
  });

  @override
  State<WorkoutScreen> createState() => _WorkoutScreenState();
}

class _WorkoutScreenState extends State<WorkoutScreen>
    with SingleTickerProviderStateMixin {
  final TempoRustDb _db = TempoRustDb.instance;
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  late final AnimationController _searchAnimCtrl;
  late final Animation<double> _searchSizeAnim;
  late final Animation<double> _searchFadeAnim;

  int _activeTab = 0; // 0 = Workouts, 1 = Journeys, 2 = Custom
  String _selectedCategory = 'All';
  String _selectedFolder = 'All';
  String _searchQuery = '';
  bool _showSearch = false;

  Map<String, LocalJourneyProgress> _journeyProgress = {};
  List<LocalCompletedWorkout> _completedWorkouts = [];
  Set<String> _completedWorkoutIds = {};
  List<Workout> _customWorkouts = [];
  bool _wasTickerEnabled = false;
  bool _needsRefresh = false;

  final GlobalKey _journeysHintKey = GlobalKey();
  final GlobalKey _customWorkoutHintKey = GlobalKey();
  late final List<WorkoutProgramGroup> _builtInPrograms =
      groupExerciseWorkouts(exerciseWorkouts);
  final Map<String, String> _selectedLevelByGroup = {};

  static const List<_QuickWorkoutMeta> _quickWorkouts = [
    _QuickWorkoutMeta(
      journeyId: weightLossJourneyId,
      shortLabel: 'HIIT Burn',
      journeyName: 'Weight Loss',
      subtitle: 'High-burn HIIT & metabolic conditioning',
      thumb: 'assets/thumbnails/Journeys/journey_weight_loss_thumb.png',
      color: Color(0xFF4AD95A),
      icon: Icons.directions_run_rounded,
    ),
    _QuickWorkoutMeta(
      journeyId: strengthPowerJourneyId,
      shortLabel: 'Strength',
      journeyName: 'Strength & Power',
      subtitle: 'Compound lifts & explosive power',
      thumb: 'assets/thumbnails/Journeys/journey_strength_power_thumb.png',
      color: Color(0xFF8FE032),
      icon: Icons.fitness_center_rounded,
    ),
    _QuickWorkoutMeta(
      journeyId: cardioJourneyId,
      shortLabel: 'Cardio',
      journeyName: 'Cardio',
      subtitle: 'Intervals, steady-state & endurance',
      thumb: 'assets/thumbnails/Journeys/journey_cardio_thumb.png',
      color: Color(0xFF54A4FF),
      icon: Icons.directions_bike_rounded,
    ),
    _QuickWorkoutMeta(
      journeyId: muscularEnduranceJourneyId,
      shortLabel: 'Endurance',
      journeyName: 'Muscular Endurance',
      subtitle: 'High-rep stamina & core resilience',
      thumb: 'assets/thumbnails/Journeys/journey_muscular_endurance_thumb.png',
      color: Color(0xFFF7C23C),
      icon: Icons.directions_walk_rounded,
    ),
    _QuickWorkoutMeta(
      journeyId: healthWellnessJourneyId,
      shortLabel: 'Mobility',
      journeyName: 'General Health',
      subtitle: 'Mobility, core stability & active recovery',
      thumb: 'assets/thumbnails/Journeys/journey_health_wellness_thumb.png',
      color: Color(0xFFF7C23C),
      icon: Icons.accessibility_new_rounded,
    ),
  ];

  static const List<String> _categories = [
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
    _searchAnimCtrl = AnimationController(
      vsync: this,
      duration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 320),
      ),
      reverseDuration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 240),
      ),
    );
    _searchSizeAnim = CurvedAnimation(
      parent: _searchAnimCtrl,
      curve: TempoSpringCurves.morphOpen,
      reverseCurve: Curves.easeInCubic,
    );
    _searchFadeAnim = CurvedAnimation(
      parent: _searchAnimCtrl,
      curve: const Interval(0.12, 1.0, curve: Curves.easeOutCubic),
      reverseCurve: const Interval(0.0, 0.78, curve: Curves.easeIn),
    );
    _loadProgress();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (enabled && !_wasTickerEnabled) {
      if (_needsRefresh) {
        _needsRefresh = false;
        _loadProgress();
      }
      _maybeShowSpotlight();
    }
    _wasTickerEnabled = enabled;
  }

  void _maybeShowSpotlight() {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null || pid.isEmpty) return;
    TempoSpotlightTour.showIfNeeded(
      context: context,
      profileId: pid,
      screenId: 'workout',
      steps: [
        TempoSpotlightStep(
          targetKey: _journeysHintKey,
          title: 'Guided training journeys',
          description:
              'Pick a structured program like HIIT Burn, Strength, or Cardio with offline video demos.',
          borderRadius: 20,
        ),
        TempoSpotlightStep(
          targetKey: _customWorkoutHintKey,
          title: 'Build custom routines',
          description:
              'Tap + Custom to combine your favorite exercises from Tempo’s offline library.',
          borderRadius: 999,
          padding: const EdgeInsets.all(6),
        ),
      ],
    );
  }

  @override
  void didUpdateWidget(covariant WorkoutScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      if (TickerMode.of(context)) {
        _needsRefresh = false;
        _loadProgress();
      } else {
        _needsRefresh = true;
      }
    }
  }

  @override
  void dispose() {
    _searchAnimCtrl.dispose();
    _searchFocus.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggleSearch() {
    HapticFeedback.selectionClick();
    final opening = !_showSearch;
    _searchAnimCtrl.duration = TempoAnimationSpeedService.instance.scale(
      const Duration(milliseconds: 320),
    );
    _searchAnimCtrl.reverseDuration = TempoAnimationSpeedService.instance.scale(
      const Duration(milliseconds: 240),
    );
    setState(() {
      _showSearch = opening;
      if (!opening) {
        _searchFocus.unfocus();
        _searchCtrl.clear();
        _searchQuery = '';
      }
    });
    if (opening) {
      _searchAnimCtrl.forward().then((_) {
        if (mounted && _showSearch) _searchFocus.requestFocus();
      });
    } else {
      _searchAnimCtrl.reverse();
    }
  }

  Future<void> _loadProgress() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;
    final results = await Future.wait([
      _db.getJourneyProgress(pid),
      _db.getCompletedWorkouts(pid, limit: 200),
      CustomWorkoutsStore.load(pid),
    ]);
    if (!mounted) return;
    final jList = results[0] as List<LocalJourneyProgress>;
    final completed = (results[1] as List<LocalCompletedWorkout>)
        .where((c) => !c.isCheated)
        .toList();
    final custom = results[2] as List<Workout>;

    setState(() {
      _journeyProgress = {for (final j in jList) j.journeyId: j};
      _completedWorkouts = completed;
      _completedWorkoutIds = completed.map((c) => c.workoutId).toSet();
      _customWorkouts = custom;
      final available = CustomWorkoutsStore.collectFolders(custom);
      if (_selectedFolder != 'All' &&
          _selectedFolder != 'Uncategorized' &&
          !available.contains(_selectedFolder)) {
        _selectedFolder = 'All';
      }
    });
  }

  Future<void> _openCustomBuilder({
    Workout? existing,
    BuildContext? sourceContext,
    GlobalKey? sourceKey,
    double sourceBorderRadius = 24,
  }) async {
    HapticFeedback.selectionClick();
    final saved = await pushTempoMorphRoute<bool>(
      context: context,
      sourceContext: sourceContext,
      sourceKey: sourceKey,
      sourceBorderRadius: sourceBorderRadius,
      builder: (_) => CustomWorkoutBuilderScreen(existing: existing),
    );
    if (saved == true && mounted) {
      _loadProgress();
    }
  }

  Future<void> _showCustomWorkoutActions(Workout workout) async {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    final action = await showTempoSheet<String>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 10, 20, bottomPad + 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: mc.accent.withValues(
                        alpha: mc.isDark ? 0.22 : 0.13,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.flame_fill,
                      color: mc.accent,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          workout.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${workout.duration}, ${workout.exerciseList.length} exercises',
                          style: TextStyle(
                            color: mc.textSecondary,
                            fontSize: 13,
                          ),
                        ),
                      ],
                    ),
                  ),
                  TempoGlassCircleButton(
                    size: 34,
                    enableBlur: false,
                    enableRefraction: false,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(
                      CupertinoIcons.xmark,
                      size: 15,
                      color: mc.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TempoBouncyButton(
                height: 50,
                onPressed: () {
                  HapticFeedback.lightImpact();
                  Navigator.of(ctx).pop('edit');
                },
                child: const Text('Edit routine'),
              ),
              const SizedBox(height: 10),
              TempoLiquidButton(
                primary: false,
                height: 50,
                borderRadius: 999,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(ctx).pop('folder');
                },
                child: Text(
                  'Move to folder',
                  style: TextStyle(
                    color: mc.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              TempoLiquidButton(
                primary: false,
                height: 50,
                borderRadius: 999,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(ctx).pop('delete');
                },
                child: Text(
                  'Delete routine',
                  style: TextStyle(
                    color: mc.moveRed,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    if (!mounted || action == null) return;
    if (action == 'edit') {
      await _openCustomBuilder(existing: workout);
    } else if (action == 'folder') {
      await _showMoveToFolderSheet(workout);
    } else if (action == 'delete') {
      final pid = context.read<ActiveProfileProvider>().activeProfileId;
      if (pid == null) return;
      final remaining = _customWorkouts
          .where((item) => item.id != workout.id)
          .toList();
      await CustomWorkoutsStore.save(pid, remaining);
      if (mounted) {
        setState(() => _customWorkouts = remaining);
        showTempoToast(context, 'Deleted "${workout.title}"');
      }
    }
  }

  Future<void> _showMoveToFolderSheet(Workout workout) async {
    final c = AppColors.of(context, listen: false);
    final existingFolders = CustomWorkoutsStore.collectFolders(_customWorkouts);
    final allFolders = <String>[
      ...CustomWorkoutsStore.presetFolders,
      ...existingFolders
          .where((f) => !CustomWorkoutsStore.presetFolders.contains(f)),
    ];

    final chosen = await showTempoSheet<String>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Move "${workout.title}"',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: mc.textPrimary,
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _FolderPillOption(
                    label: 'No Folder',
                    selected:
                        CustomWorkoutsStore.normalizeFolder(workout.folder) ==
                            null,
                    onTap: () => Navigator.of(ctx).pop(''),
                  ),
                  ...allFolders.map(
                    (f) => _FolderPillOption(
                      label: f,
                      selected: workout.folder == f,
                      onTap: () => Navigator.of(ctx).pop(f),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );

    if (!mounted || chosen == null) return;
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;
    final normalized = CustomWorkoutsStore.normalizeFolder(chosen);
    final updated = _customWorkouts.map((w) {
      if (w.id != workout.id) return w;
      return Workout(
        id: w.id,
        title: w.title,
        duration: w.duration,
        exercises: w.exercises,
        level: w.level,
        bodyFocus: w.bodyFocus,
        videoAsset: w.videoAsset,
        thumbnailAsset: w.thumbnailAsset,
        description: w.description,
        journeyId: w.journeyId,
        journeyName: w.journeyName,
        journeyOrder: w.journeyOrder,
        primaryGoal: w.primaryGoal,
        goalTags: w.goalTags,
        folder: normalized,
        exerciseList: w.exerciseList,
      );
    }).toList();
    await CustomWorkoutsStore.save(pid, updated);
    if (mounted) {
      setState(() => _customWorkouts = updated);
      showTempoToast(
        context,
        normalized == null
            ? 'Removed from folder'
            : 'Moved to "$normalized"',
      );
    }
  }

  bool _matchesCategory(WorkoutProgramGroup group, String cat) {
    if (cat == 'All') return true;
    if (cat == 'Custom') return group.isCustom;
    final focus = group.bodyFocus.toLowerCase();
    final c = cat.toLowerCase();
    if (c == 'back') {
      return focus.contains('back') || focus.contains('trap');
    }
    if (c == 'shoulders') {
      return focus.contains('shoulder') || focus.contains('trap');
    }
    if (c == 'arms') {
      return focus.contains('arm') ||
          focus.contains('bicep') ||
          focus.contains('tricep') ||
          focus.contains('forearm');
    }
    if (c == 'legs') {
      return focus.contains('leg') ||
          focus.contains('quad') ||
          focus.contains('glute') ||
          focus.contains('hamstring') ||
          focus.contains('calv');
    }
    if (c == 'abs') {
      return focus.contains('abs') || focus.contains('core');
    }
    return focus.contains(c);
  }

  List<({WorkoutProgramGroup group, String? matchedLevel})>
      get _filteredBuiltInPrograms {
    final q = _searchQuery.trim().toLowerCase();
    final results = <({WorkoutProgramGroup group, String? matchedLevel})>[];
    for (final group in _builtInPrograms) {
      if (!_matchesCategory(group, _selectedCategory)) continue;
      if (q.isEmpty) {
        results.add((group: group, matchedLevel: null));
        continue;
      }

      String? levelMatch;
      for (final v in group.variants) {
        if (v.level.toLowerCase().contains(q) ||
            v.exerciseList.any((ex) => ex.name.toLowerCase().contains(q))) {
          levelMatch = v.level;
          break;
        }
      }

      final metaMatch = group.title.toLowerCase().contains(q) ||
          group.bodyFocus.toLowerCase().contains(q) ||
          group.variants.any((v) => v.title.toLowerCase().contains(q));

      if (metaMatch || levelMatch != null) {
        results.add((group: group, matchedLevel: levelMatch));
      }
    }
    return results;
  }

  List<WorkoutProgramGroup> get _customProgramGroups =>
      _customWorkouts.map(WorkoutProgramGroup.custom).toList();

  _QuickWorkoutMeta? get _activeJourneyMeta {
    for (final q in _quickWorkouts) {
      if (_journeyProgress[q.journeyId]?.isSelected == true) {
        return q;
      }
    }
    for (final q in _quickWorkouts) {
      if ((_journeyProgress[q.journeyId]?.completedWorkoutsCount ?? 0) > 0) {
        return q;
      }
    }
    return null;
  }

  String _formatCompactDuration(int totalSec) {
    if (totalSec <= 0) return '0m';
    if (totalSec < 60) return '${totalSec}s';
    final totalMins = (totalSec / 60).round();
    if (totalMins < 60) return '${totalMins}m';
    final hrs = totalMins ~/ 60;
    final rem = totalMins % 60;
    return rem == 0 ? '${hrs}h' : '${hrs}h ${rem}m';
  }

  void _openHistorySheet() {
    HapticFeedback.selectionClick();
    if (widget.onOpenHistory != null && _completedWorkouts.isEmpty) {
      widget.onOpenHistory!();
      return;
    }
    final totalSec = _completedWorkouts.fold<int>(
      0,
      (sum, w) => sum + w.actualDurationSec,
    );
    final totalKcal = _completedWorkouts.fold<int>(
      0,
      (sum, w) => sum + w.caloriesBurned,
    );
    showTempoSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final sheetH = MediaQuery.sizeOf(ctx).height * 0.68;
        return Container(
          height: sheetH,
          decoration: BoxDecoration(
            color: mc.card,
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: Border.all(color: mc.cardBorder),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: mc.divider,
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Workout History',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.35,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    TempoGlassCircleButton(
                      size: 34,
                      enableBlur: false,
                      enableRefraction: false,
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: Icon(
                        CupertinoIcons.xmark,
                        color: mc.textSecondary,
                        size: 15,
                      ),
                    ),
                  ],
                ),
              ),
              if (_completedWorkouts.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 14),
                  child: _HistorySummaryRow(
                    sessions: _completedWorkouts.length,
                    formattedTime: _formatCompactDuration(totalSec),
                    totalKcal: totalKcal,
                  ),
                ),
              Divider(height: 1, color: mc.divider),
              Expanded(
                child: _completedWorkouts.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 32),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'No workouts yet',
                                style: TextStyle(
                                  color: mc.textPrimary,
                                  fontSize: 16,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Completed sessions will appear here.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: mc.textSecondary,
                                  fontSize: 13.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(20, 6, 20, 28),
                        itemCount: _completedWorkouts.length,
                        separatorBuilder: (_, __) =>
                            Divider(height: 1, color: mc.divider),
                        itemBuilder: (_, i) {
                          final item = _completedWorkouts[i];
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 13),
                            child: _HistoryRowContent(
                              item: item,
                              formattedDuration:
                                  _formatCompactDuration(item.actualDurationSec),
                              showLevelTag: true,
                            ),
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

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final programs = _filteredBuiltInPrograms;
    final customGroups = _customProgramGroups;
    final latestWorkout =
        _completedWorkouts.isNotEmpty ? _completedWorkouts.first : null;
    final activeJourney = _activeJourneyMeta;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: RefreshIndicator(
        color: c.accent,
        edgeOffset: MediaQuery.paddingOf(context).top + 56,
        onRefresh: _loadProgress,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            TempoSliverHeader(
              title: 'Workout',
              actions: [
                if (_activeTab == 0)
                  TempoHeaderAction(
                    tooltip: _showSearch ? 'Close search' : 'Search workouts',
                    icon: Icon(
                      _showSearch
                          ? CupertinoIcons.xmark
                          : CupertinoIcons.search,
                      size: 19,
                      color: _showSearch ? c.accent : c.textPrimary,
                    ),
                    onPressed: _toggleSearch,
                  ),
                if (_activeTab == 2)
                  TempoHeaderAction(
                    buttonKey: _customWorkoutHintKey,
                    tooltip: 'New custom workout',
                    icon: Icon(
                      CupertinoIcons.add,
                      size: 21,
                      color: c.textPrimary,
                    ),
                    onPressed: () => _openCustomBuilder(
                      sourceKey: _customWorkoutHintKey,
                      sourceBorderRadius: 999,
                    ),
                  ),
                TempoHeaderAction(
                  tooltip: 'Workout history',
                  icon: Icon(
                    CupertinoIcons.clock,
                    size: 19,
                    color: c.textPrimary,
                  ),
                  onPressed: _openHistorySheet,
                ),
              ],
            ),

            // 1. Unified Liquid Glass Segmented Switcher (Workouts | Journeys | Custom)
            SliverToBoxAdapter(
              child: Padding(
                key: _journeysHintKey,
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
                child: BitChordSegmentedSlider(
                  labels: const ['Workouts', 'Journeys', 'Custom'],
                  selectedIndex: _activeTab,
                  onChanged: (idx) {
                    HapticFeedback.selectionClick();
                    setState(() {
                      _activeTab = idx;
                      if (idx != 0 && _showSearch) {
                        _showSearch = false;
                        _searchFocus.unfocus();
                        _searchCtrl.clear();
                        _searchQuery = '';
                        _searchAnimCtrl.reverse();
                      }
                    });
                  },
                ),
              ),
            ),

            // 2. Tab-Specific Body
            if (_activeTab == 0) ...[
              // Compact History Card
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: RepaintBoundary(
                    child: AppleCard(
                      borderRadius: 22,
                      onTap: _openHistorySheet,
                      padding: const EdgeInsets.fromLTRB(16, 13, 16, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'History',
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
                              const SizedBox(width: 8),
                              Text(
                                'All',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                              const SizedBox(width: 2),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 13,
                                color: c.textTertiary,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          if (latestWorkout != null)
                            _HistoryRowContent(
                              item: latestWorkout,
                              formattedDuration: _formatCompactDuration(
                                latestWorkout.actualDurationSec,
                              ),
                              trailingMeta: _completedWorkouts.length == 1
                                  ? '1 session'
                                  : '${_completedWorkouts.length} sessions',
                            )
                          else
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'No workouts yet',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.2,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Complete a session below to start logging',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 12.5,
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),

              // Collapsible Search + Muscle Group Filter Chips
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      ClipRect(
                        child: SizeTransition(
                          sizeFactor: _searchSizeAnim,
                          axisAlignment: -1.0,
                          child: FadeTransition(
                            opacity: _searchFadeAnim,
                            child: ScaleTransition(
                              scale: Tween<double>(begin: 0.94, end: 1.0)
                                  .animate(_searchSizeAnim),
                              alignment: Alignment.topRight,
                              child: Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: Container(
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: c.searchBg,
                                    borderRadius: BorderRadius.circular(999),
                                    border: Border.all(
                                      color: c.isDark
                                          ? Colors.white.withValues(alpha: 0.08)
                                          : Colors.black.withValues(alpha: 0.06),
                                    ),
                                  ),
                                  child: TextField(
                                    controller: _searchCtrl,
                                    focusNode: _searchFocus,
                                    onChanged: (v) =>
                                        setState(() => _searchQuery = v),
                                    textAlignVertical: TextAlignVertical.center,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 15,
                                    ),
                                    decoration: InputDecoration(
                                      isDense: true,
                                      filled: false,
                                      border: InputBorder.none,
                                      enabledBorder: InputBorder.none,
                                      focusedBorder: InputBorder.none,
                                      disabledBorder: InputBorder.none,
                                      prefixIcon: Icon(
                                        CupertinoIcons.search,
                                        color: c.textTertiary,
                                        size: 17,
                                      ),
                                      suffixIcon: _searchQuery.isNotEmpty
                                          ? GestureDetector(
                                              behavior: HitTestBehavior.opaque,
                                              onTap: () {
                                                HapticFeedback.selectionClick();
                                                _searchCtrl.clear();
                                                setState(
                                                  () => _searchQuery = '',
                                                );
                                              },
                                              child: Icon(
                                                CupertinoIcons
                                                    .xmark_circle_fill,
                                                color: c.textTertiary,
                                                size: 17,
                                              ),
                                            )
                                          : null,
                                      hintText:
                                          'Search muscles, exercises, or level...',
                                      hintStyle: TextStyle(
                                        color: c.textTertiary,
                                        fontSize: 14.5,
                                      ),
                                      contentPadding:
                                          const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 11,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      SizedBox(
                        height: 36,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _categories.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 8),
                          itemBuilder: (_, idx) {
                            final cat = _categories[idx];
                            final selected = cat == _selectedCategory;
                            return GestureDetector(
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _selectedCategory = cat);
                              },
                              child: AnimatedContainer(
                                duration: TempoAnimationSpeedService.instance
                                    .scale(const Duration(milliseconds: 190)),
                                curve: Curves.easeOutCubic,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 15,
                                  vertical: 7,
                                ),
                                decoration: BoxDecoration(
                                  color: selected ? c.accent : c.card,
                                  borderRadius: BorderRadius.circular(99),
                                  border: Border.all(
                                    color: selected ? c.accent : c.cardBorder,
                                  ),
                                ),
                                child: Text(
                                  cat,
                                  style: TextStyle(
                                    color: selected
                                        ? Colors.white
                                        : c.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // Built-in Workout Program Cards
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                sliver: programs.isEmpty
                    ? SliverToBoxAdapter(
                        child: AppleCard(
                          borderRadius: 22,
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 18),
                              child: Text(
                                'No workouts match your filter.',
                                style: TextStyle(color: c.textSecondary),
                              ),
                            ),
                          ),
                        ),
                      )
                    : SliverList.separated(
                        itemCount: programs.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (ctx, i) {
                          final entry = programs[i];
                          final group = entry.group;
                          final activeWorkout = group.resolveVariant(
                            selectedLevel: _selectedLevelByGroup[group.groupId],
                            preferredLevelOverride: entry.matchedLevel,
                          );
                          return Builder(
                            builder: (cardCtx) => WorkoutProgramCard(
                              key: ValueKey<String>(group.groupId),
                              group: group,
                              activeWorkout: activeWorkout,
                              completedWorkoutIds: _completedWorkoutIds,
                              onSelectLevel: (level) {
                                setState(() {
                                  _selectedLevelByGroup[group.groupId] = level;
                                });
                              },
                              onTap: () async {
                                HapticFeedback.selectionClick();
                                await pushTempoMorphRoute<void>(
                                  context: context,
                                  sourceContext: cardCtx,
                                  sourceBorderRadius: 20,
                                  builder: (_) => WorkoutDetailScreen(
                                    workout: activeWorkout,
                                  ),
                                );
                                if (mounted) _loadProgress();
                              },
                            ),
                          );
                        },
                      ),
              ),
            ] else if (_activeTab == 1) ...[
              // Tab 1: Guided Journeys (1-tap Resume + Clean Journey Cards)
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                sliver: SliverList.list(
                  children: [
                    if (activeJourney != null) ...[
                      _buildActiveJourneyResumeCard(c, activeJourney),
                      const SizedBox(height: 14),
                    ],
                    ..._quickWorkouts.map((q) {
                      final prog = _journeyProgress[q.journeyId];
                      final total = getJourneyWorkouts(q.journeyId).length;
                      final done = prog?.completedWorkoutsCount ?? 0;
                      final pct = total > 0 ? (done / total).clamp(0.0, 1.0) : 0.0;
                      final isSelected = prog?.isSelected == true;

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: Builder(
                          builder: (cardCtx) => AppleCard(
                            borderRadius: 22,
                            padding: const EdgeInsets.all(16),
                            onTap: () async {
                              HapticFeedback.selectionClick();
                              await pushTempoMorphRoute<void>(
                                context: context,
                                sourceContext: cardCtx,
                                sourceBorderRadius: 22,
                                builder: (_) => FitnessJourneyDetailScreen(
                                  journeyId: q.journeyId,
                                  journeyName: q.journeyName,
                                  journeySubtitle: q.subtitle,
                                  thumbnailAsset: q.thumb,
                                  accentColor: q.color,
                                ),
                              );
                              if (mounted) _loadProgress();
                            },
                            child: Row(
                              children: [
                                Container(
                                  width: 52,
                                  height: 52,
                                  decoration: BoxDecoration(
                                    color: q.color,
                                    borderRadius: BorderRadius.circular(16),
                                  ),
                                  child: Icon(
                                    q.icon,
                                    color: Colors.white,
                                    size: 26,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              q.journeyName,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: TextStyle(
                                                color: c.textPrimary,
                                                fontSize: 16,
                                                fontWeight: FontWeight.w700,
                                                letterSpacing: -0.25,
                                              ),
                                            ),
                                          ),
                                          if (isSelected)
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 8,
                                                vertical: 2.5,
                                              ),
                                              decoration: BoxDecoration(
                                                color: c.accent.withValues(
                                                  alpha:
                                                      c.isDark ? 0.22 : 0.13,
                                                ),
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                'Active',
                                                style: TextStyle(
                                                  color: c.accent,
                                                  fontSize: 11,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ),
                                        ],
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        q.subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: c.textSecondary,
                                          fontSize: 12.8,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(
                                            child: ClipRRect(
                                              borderRadius:
                                                  BorderRadius.circular(999),
                                              child: LinearProgressIndicator(
                                                value: pct,
                                                minHeight: 5,
                                                backgroundColor: q.color
                                                    .withValues(
                                                  alpha: c.isDark ? 0.20 : 0.14,
                                                ),
                                                valueColor:
                                                    AlwaysStoppedAnimation(
                                                  q.color,
                                                ),
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 10),
                                          Text(
                                            '$done/$total',
                                            style: TextStyle(
                                              color: c.textTertiary,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ] else ...[
              // Tab 2: Minimal Custom Routines + Folder Filter
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 120),
                sliver: SliverList.list(
                  children: [
                    if (customGroups.isEmpty)
                      AppleCard(
                        borderRadius: 22,
                        padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                        child: Column(
                          children: [
                            Icon(
                              CupertinoIcons.slider_horizontal_3,
                              size: 28,
                              color: c.textTertiary,
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'No custom routines yet',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.2,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Build a routine from your favorite exercises.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13.5,
                              ),
                            ),
                            const SizedBox(height: 16),
                            Builder(
                              builder: (btnCtx) => TempoLiquidButton(
                                primary: true,
                                height: 46,
                                borderRadius: 999,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 22,
                                ),
                                onPressed: () => _openCustomBuilder(
                                  sourceContext: btnCtx,
                                  sourceBorderRadius: 999,
                                ),
                                child: const Text(
                                  'Create Routine',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      ..._buildCustomRoutineSections(c, customGroups),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildActiveJourneyResumeCard(AppColors c, _QuickWorkoutMeta meta) {
    final workouts = getJourneyWorkouts(meta.journeyId);
    final prog = _journeyProgress[meta.journeyId];
    final nextWorkout = workouts.isEmpty
        ? null
        : workouts.firstWhere(
            (w) => !_completedWorkoutIds.contains(w.id),
            orElse: () => workouts.first,
          );
    final done = prog?.completedWorkoutsCount ?? 0;
    final total = workouts.length;

    return Builder(
      builder: (cardCtx) => AppleCard(
        borderRadius: 24,
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: c.isDark ? 0.22 : 0.13),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'CONTINUE JOURNEY',
                    style: TextStyle(
                      color: c.accent,
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.6,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  '$done of $total completed',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              nextWorkout?.title ?? meta.journeyName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 17.5,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${meta.journeyName}  ${nextWorkout?.duration ?? ""}',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
              ),
            ),
            if (nextWorkout != null) ...[
              const SizedBox(height: 14),
              TempoBouncyButton(
                height: 48,
                onPressed: () async {
                  HapticFeedback.mediumImpact();
                  await pushTempoMorphRoute<void>(
                    context: context,
                    sourceContext: cardCtx,
                    sourceBorderRadius: 24,
                    builder: (_) => WorkoutDetailScreen(workout: nextWorkout),
                  );
                  if (mounted) _loadProgress();
                },
                child: const Text(
                  'Start Next Workout',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _buildCustomRoutineSections(
    AppColors c,
    List<WorkoutProgramGroup> customGroups,
  ) {
    final folders = CustomWorkoutsStore.collectFolders(_customWorkouts);
    final hasFolders = folders.isNotEmpty;
    final hasUncategorized = customGroups.any(
      (g) => CustomWorkoutsStore.normalizeFolder(g.variants.first.folder) == null,
    );

    final widgets = <Widget>[];
    if (hasFolders) {
      final filterChips = <String>[
        'All',
        ...folders,
        if (hasUncategorized) 'Uncategorized',
      ];
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: SizedBox(
            height: 36,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: filterChips.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, idx) {
                final label = filterChips[idx];
                final selected = _selectedFolder == label;
                return GestureDetector(
                  onTap: () {
                    HapticFeedback.selectionClick();
                    setState(() => _selectedFolder = label);
                  },
                  child: AnimatedContainer(
                    duration: TempoAnimationSpeedService.instance
                        .scale(const Duration(milliseconds: 190)),
                    curve: Curves.easeOutCubic,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? c.accent : c.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: selected ? c.accent : c.cardBorder,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (label != 'All' && label != 'Uncategorized') ...[
                          Icon(
                            CupertinoIcons.folder_fill,
                            size: 12.5,
                            color: selected ? Colors.white : c.accent,
                          ),
                          const SizedBox(width: 5),
                        ],
                        Text(
                          label,
                          style: TextStyle(
                            color: selected ? Colors.white : c.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    if (!hasFolders ||
        _selectedFolder != 'All' ||
        (folders.length == 1 && !hasUncategorized)) {
      final filtered = customGroups.where((g) {
        if (!hasFolders || _selectedFolder == 'All') return true;
        final f = CustomWorkoutsStore.normalizeFolder(g.variants.first.folder);
        if (_selectedFolder == 'Uncategorized') return f == null;
        return f == _selectedFolder;
      }).toList();

      for (final group in filtered) {
        widgets.add(_buildCustomRoutineCard(group));
      }
      return widgets;
    }

    // Grouped view by folder when 'All' is selected and folders exist.
    final grouped = <String, List<WorkoutProgramGroup>>{};
    for (final f in folders) {
      grouped[f] = <WorkoutProgramGroup>[];
    }
    final uncategorized = <WorkoutProgramGroup>[];
    for (final g in customGroups) {
      final f = CustomWorkoutsStore.normalizeFolder(g.variants.first.folder);
      if (f != null && grouped.containsKey(f)) {
        grouped[f]!.add(g);
      } else {
        uncategorized.add(g);
      }
    }

    for (final entry in grouped.entries) {
      if (entry.value.isEmpty) continue;
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Row(
            children: [
              Icon(
                CupertinoIcons.folder_fill,
                size: 14,
                color: c.accent,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  entry.key,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.15,
                  ),
                ),
              ),
              Text(
                '${entry.value.length}',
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
      );
      for (final group in entry.value) {
        widgets.add(_buildCustomRoutineCard(group));
      }
    }

    if (uncategorized.isNotEmpty) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
          child: Row(
            children: [
              Text(
                'Other Routines',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Text(
                '${uncategorized.length}',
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
      );
      for (final group in uncategorized) {
        widgets.add(_buildCustomRoutineCard(group));
      }
    }

    return widgets;
  }

  Widget _buildCustomRoutineCard(WorkoutProgramGroup group) {
    final activeWorkout = group.variants.first;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Builder(
        builder: (cardCtx) => WorkoutProgramCard(
          key: ValueKey<String>(group.groupId),
          group: group,
          activeWorkout: activeWorkout,
          completedWorkoutIds: _completedWorkoutIds,
          onSelectLevel: (_) {},
          onManageCustom: () => _showCustomWorkoutActions(activeWorkout),
          onTap: () async {
            HapticFeedback.selectionClick();
            await pushTempoMorphRoute<void>(
              context: context,
              sourceContext: cardCtx,
              sourceBorderRadius: 20,
              builder: (_) => WorkoutDetailScreen(
                workout: activeWorkout,
              ),
            );
            if (mounted) _loadProgress();
          },
        ),
      ),
    );
  }
}

class _FolderPillOption extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _FolderPillOption({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? c.accent : c.searchBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : c.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

/// Minimal typographic 3-figure summary row inside the Workout History sheet
/// (zero icons, zero extra container chrome, tabular numerals).
class _HistorySummaryRow extends StatelessWidget {
  final int sessions;
  final String formattedTime;
  final int totalKcal;

  const _HistorySummaryRow({
    required this.sessions,
    required this.formattedTime,
    required this.totalKcal,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Row(
      children: [
        Expanded(
          child: _SummaryFigure(value: '$sessions', label: 'Sessions'),
        ),
        Container(width: 1, height: 26, color: c.divider),
        Expanded(
          child: _SummaryFigure(value: formattedTime, label: 'Time'),
        ),
        Container(width: 1, height: 26, color: c.divider),
        Expanded(
          child: _SummaryFigure(value: '$totalKcal', label: 'kcal'),
        ),
      ],
    );
  }
}

class _SummaryFigure extends StatelessWidget {
  final String value;
  final String label;

  const _SummaryFigure({required this.value, required this.label});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.3,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

/// Minimal typography-first workout history row (zero icons or boxy badges).
class _HistoryRowContent extends StatelessWidget {
  final LocalCompletedWorkout item;
  final String formattedDuration;
  final String? trailingMeta;
  final bool showLevelTag;

  const _HistoryRowContent({
    required this.item,
    required this.formattedDuration,
    this.trailingMeta,
    this.showLevelTag = false,
  });

  String _formatRelativeDate(DateTime completedAt) {
    final local = completedAt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final date = DateTime(local.year, local.month, local.day);
    final diffDays = today.difference(date).inDays;
    if (diffDays == 0) return 'Today';
    if (diffDays == 1) return 'Yesterday';
    if (diffDays > 1 && diffDays < 7) {
      return DateFormat('EEE').format(local);
    }
    return DateFormat('MMM d').format(local);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final cleanTitle = cleanProgramTitle(item.title);
    final displayTitle = cleanTitle.isNotEmpty ? cleanTitle : item.title;
    final dateLabel = _formatRelativeDate(item.completedAt);

    final metaParts = <String>[
      formattedDuration,
      if (item.caloriesBurned > 0) '${item.caloriesBurned} kcal',
      if (showLevelTag && item.level.trim().isNotEmpty)
        shortDifficultyLabel(item.level)
      else if (showLevelTag && item.bodyFocus.trim().isNotEmpty)
        item.bodyFocus.trim(),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Text(
              dateLabel,
              style: TextStyle(
                color: c.textTertiary,
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
        ),
        const SizedBox(height: 3),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Text(
                metaParts.join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (trailingMeta != null) ...[
              const SizedBox(width: 10),
              Text(
                trailingMeta!,
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
