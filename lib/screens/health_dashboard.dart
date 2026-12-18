import 'dart:async';
import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:jiggicons/jiggicons.dart';
import 'package:pedometer/pedometer.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/appearance_service.dart';
import '../services/goal_completion_service.dart';
import '../services/health_trend_engine.dart';
import '../services/nutrition_store_service.dart';
import '../services/step_counter_sync.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/bmi_detail_popup.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/circular_activity_rings.dart';
import '../widgets/nutrition_visuals.dart';
import '../widgets/quick_log_meal_sheet.dart';
import '../widgets/reorderable_summary_grid.dart';
import '../widgets/tempo_jigg_icon.dart';
import '../widgets/tempo_dither_wave_overlay.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_spotlight_tour.dart';
import '../widgets/tempo_toast.dart';
import 'activity_stats_screen.dart';
import 'add_data_screen.dart';
import 'health_summary_screen.dart';
import 'manage_summary_features_screen.dart';
import 'metric_detail_screen.dart';
import 'nutrition_detail_screen.dart';
import 'sleep_detail_screen.dart';
import 'water_detail_screen.dart';
import 'weight_detail_screen.dart';

/// Shared model kept for compatibility with detail screens.
class DailyActivity {
  final DateTime date;
  final int steps;
  final int calories;
  final int minutes;
  final int workoutsCount;

  const DailyActivity({
    required this.date,
    required this.steps,
    required this.calories,
    required this.minutes,
    required this.workoutsCount,
  });

  factory DailyActivity.fromLocal(LocalDailyActivity item) => DailyActivity(
        date: item.date,
        steps: item.steps,
        calories: item.calories,
        minutes: item.minutes,
        workoutsCount: item.workoutsCount,
      );
}

class HealthDashboard extends StatefulWidget {
  final int refreshVersion;
  final VoidCallback? onSwitchToWorkouts;
  final VoidCallback? onSwitchToNutrition;
  final VoidCallback? onSwitchToProgress;
  final VoidCallback? onDoubleTapProfileSwitcher;

  const HealthDashboard({
    super.key,
    this.refreshVersion = 0,
    this.onSwitchToWorkouts,
    this.onSwitchToNutrition,
    this.onSwitchToProgress,
    this.onDoubleTapProfileSwitcher,
  });

  @override
  State<HealthDashboard> createState() => _HealthDashboardState();
}

class _HealthDashboardState extends State<HealthDashboard>
    with WidgetsBindingObserver {
  final TempoRustDb _db = TempoRustDb.instance;

  LocalDashboardSummary? _summary;
  String _weightUnit = 'kg';
  List<String> _enabledSummaryFeatures = kDefaultSummaryFeatureIds;
  List<BodyMetricPoint> _waterPoints = const [];
  int _waterGoalMl = 2500;
  DailyNutritionSummary? _todayNutrition;
  NutritionTargets _nutritionTargets = NutritionTargets.defaults;
  FastingState _fastingState = FastingState.initial;
  HealthSummaryReport? _healthReport;
  bool _isLoading = true;
  bool _pedometerActive = false;
  bool _liveStepsEnabled = false;
  bool _isStationary = false;
  bool _ingestingStepEvent = false;
  int? _pendingSensorSteps;
  StreamSubscription<StepCount>? _stepSub;
  StreamSubscription<PedestrianStatus>? _pedestrianSub;
  bool _wasTickerEnabled = false;
  bool _needsRefresh = false;

  final GlobalKey _addDataHintKey = GlobalKey();
  final GlobalKey _ovalRingsHintKey = GlobalKey();
  final GlobalKey _todaysHealthKey = GlobalKey();
  final GlobalKey _ringsCardHintKey = GlobalKey();
  final GlobalKey _summaryGridHintKey = GlobalKey();
  final JiggIconController _waterDropController = JiggIconController();
  final TempoDitherWaveController _activityCardWaveController =
      TempoDitherWaveController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _loadDashboard();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _syncPedometerStream(forceResubscribe: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (enabled && !_wasTickerEnabled) {
      if (_needsRefresh) {
        _needsRefresh = false;
        _loadDashboard();
      } else if (!_isLoading) {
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
      screenId: 'summary',
      steps: [
        TempoSpotlightStep(
          targetKey: _addDataHintKey,
          title: 'Log health data',
          description:
              'Tap + anytime to quickly log your weight, sleep, waist, water, or daily steps.',
          borderRadius: 999,
          padding: const EdgeInsets.all(6),
        ),
        TempoSpotlightStep(
          targetKey: _ovalRingsHintKey,
          title: 'Tap rings for full stats',
          description:
              'Tap the oval activity rings to open your daily and weekly Stats page and share custom progress cards.',
          borderRadius: 128,
          padding: const EdgeInsets.all(6),
        ),
        TempoSpotlightStep(
          targetKey: _ringsCardHintKey,
          title: 'Daily targets & trends',
          description:
              'Tap Calories, Steps, or Activity to view detailed history, calendars, and adjust daily goals.',
          borderRadius: 24,
        ),
        TempoSpotlightStep(
          targetKey: _summaryGridHintKey,
          title: 'Hold & drag to reorder',
          description:
              'Press and hold any health card like Sleep, Weight, or Water to drag it into your favorite order.',
          borderRadius: 22,
        ),
      ],
    );
  }

  @override
  void didUpdateWidget(covariant HealthDashboard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      if (TickerMode.of(context)) {
        _needsRefresh = false;
        _loadDashboard();
      } else {
        _needsRefresh = true;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stepSub?.cancel();
    _pedestrianSub?.cancel();
    _waterDropController.dispose();
    _activityCardWaveController.dispose();
    super.dispose();
  }

  Future<void> _loadDashboard() async {
    final profileId = context.read<ActiveProfileProvider>().activeProfileId;
    if (profileId == null || profileId.isEmpty) return;

    try {
      final profileWeight =
          context.read<ActiveProfileProvider>().activeProfile?.weightKg ?? 0;
      final nutritionStore = NutritionStoreService.instance;
      final todayKey = TempoRustDb.todayKey();
      final results = await Future.wait([
        _db.getDashboardSummary(profileId),
        _db.getSetting('weight_unit_$profileId'),
        _db.getSetting('summary_features_$profileId'),
        _db.getBodyMetricHistory(profileId, 'water', limit: 200),
        _db.getSetting('water_goal_ml_$profileId'),
        StepCounterSync.isLiveEnabled(profileId),
        nutritionStore.loadAllEntries(profileId),
        nutritionStore.loadTargets(profileId, fallbackWeightKg: profileWeight),
        nutritionStore.loadFasting(profileId),
        _db.getSetting('summary_nutrition_introduced_$profileId'),
        HealthTrendEngine.analyzeProfile(_db, profileId),
      ]);
      if (!mounted) return;
      final summary = results[0] as LocalDashboardSummary;
      final savedUnit = results[1] as String?;
      final savedFeatures = results[2] as String?;
      final waterPts = results[3] as List<BodyMetricPoint>;
      final savedWaterGoal = int.tryParse((results[4] as String?) ?? '');
      final liveEnabled = results[5] as bool;
      final nutritionEntries = results[6] as List<NutritionEntry>;
      final nutritionTargets = results[7] as NutritionTargets;
      final fastingState = results[8] as FastingState;
      final nutritionIntroduced = results[9] as String?;
      final healthReport = results[10] as HealthSummaryReport;

      var enabledFeatures = List<String>.from(
        parseSummaryFeatureIds(savedFeatures),
      );
      if (savedFeatures != null &&
          savedFeatures.isNotEmpty &&
          nutritionIntroduced != '1') {
        if (!enabledFeatures.contains('nutrition')) {
          final insertAt = enabledFeatures.length >= 2 ? 2 : enabledFeatures.length;
          enabledFeatures.insert(insertAt, 'nutrition');
          unawaited(
            _db.setSetting(
              'summary_features_$profileId',
              jsonEncode(enabledFeatures),
            ),
          );
        }
        unawaited(
          _db.setSetting('summary_nutrition_introduced_$profileId', '1'),
        );
      }

      final todayNutrition = NutritionStoreService.summarizeDay(
        dateKey: todayKey,
        allEntries: nutritionEntries,
        targets: nutritionTargets,
      );

      setState(() {
        _summary = summary;
        _weightUnit = savedUnit == 'lb' ? 'lb' : 'kg';
        _enabledSummaryFeatures = enabledFeatures;
        _waterPoints = waterPts;
        _waterGoalMl =
            (savedWaterGoal != null && savedWaterGoal >= 500) ? savedWaterGoal : 2500;
        _liveStepsEnabled = liveEnabled;
        _todayNutrition = todayNutrition;
        _nutritionTargets = nutritionTargets;
        _fastingState = fastingState;
        _healthReport = healthReport;
        _isLoading = false;
      });
      await _syncPedometerStream();
      if (mounted && TickerMode.of(context)) {
        _maybeShowSpotlight();
        unawaited(
          GoalCompletionService.instance.checkAndCelebrate(
            context,
            profileId: profileId,
          ),
        );
      }
    } catch (e) {
      debugPrint('Failed to load dashboard from Rust DB: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _syncPedometerStream({bool forceResubscribe = false}) async {
    if (kIsWeb) return;
    if (!_liveStepsEnabled) {
      await _stepSub?.cancel();
      await _pedestrianSub?.cancel();
      _stepSub = null;
      _pedestrianSub = null;
      if (mounted && _pedometerActive) {
        setState(() => _pedometerActive = false);
      }
      return;
    }

    if (forceResubscribe) {
      await _stepSub?.cancel();
      await _pedestrianSub?.cancel();
      _stepSub = null;
      _pedestrianSub = null;
    }
    if (_stepSub != null) return;

    try {
      final status = await Permission.activityRecognition.status;
      if (!status.isGranted) return;

      _pedestrianSub = Pedometer.pedestrianStatusStream.listen(
        (event) {
          _isStationary = event.status.toLowerCase() == 'stopped';
        },
        onError: (_) {},
      );
      _stepSub = Pedometer.stepCountStream.listen(
        (event) => _handleSensorSteps(event.steps),
        onError: (_) {},
      );
      if (mounted && !_pedometerActive) {
        setState(() => _pedometerActive = true);
      }
    } catch (_) {}
  }

  Future<void> _handleSensorSteps(int sensorSteps) async {
    if (_ingestingStepEvent) {
      _pendingSensorSteps = sensorSteps;
      return;
    }
    _ingestingStepEvent = true;
    final profileProvider = context.read<ActiveProfileProvider>();
    try {
      int? nextSteps = sensorSteps;
      while (nextSteps != null && mounted) {
        final current = nextSteps;
        _pendingSensorSteps = null;
        final profileId = profileProvider.activeProfileId;
        if (profileId == null || profileId.isEmpty) break;

        final updated = await StepCounterSync.ingestHardwareSteps(
          db: _db,
          profileId: profileId,
          sensorSteps: current,
          isStationary: _isStationary,
        );
        if (mounted) {
          if (!_pedometerActive) {
            setState(() => _pedometerActive = true);
          }
          if (updated != null) {
            await _loadDashboard();
          }
        }
        nextSteps = _pendingSensorSteps;
      }
    } finally {
      _ingestingStepEvent = false;
    }
  }

  Future<void> _enableStepsTracking() async {
    if (kIsWeb) return;
    final profileProvider = context.read<ActiveProfileProvider>();
    final pid = profileProvider.activeProfileId;
    if (pid == null) return;
    final res = await StepCounterSync.requestAndToggleLiveSteps(pid, true);
    if (!mounted) return;
    if (res.enabled) {
      setState(() => _liveStepsEnabled = true);
      await _syncPedometerStream(forceResubscribe: true);
      if (mounted) {
        _activityCardWaveController.trigger(
          origin: const Offset(0.5, 0.45),
          palette: TempoDitherWavePalette.liveCool,
          duration: const Duration(milliseconds: 780),
        );
        showTempoToast(context, 'Live step counter enabled');
      }
    } else if (res.deniedPermanently) {
      showTempoToast(
        context,
        'Allow Physical Activity in phone settings to count steps',
        isError: true,
      );
      await openAppSettings();
    } else {
      _openAddData(initialMetric: 'steps');
    }
  }

  Future<void> _openAddData({
    String? initialMetric,
    BuildContext? sourceContext,
    GlobalKey? sourceKey,
    double borderRadius = 22.0,
  }) async {
    final changed = await pushTempoMorphRoute<bool>(
      context: context,
      sourceContext: sourceContext,
      sourceKey: sourceKey,
      sourceBorderRadius: borderRadius,
      builder: (_) => AddDataScreen(initialMetric: initialMetric),
    );
    if (changed == true && mounted) {
      context.read<ActiveProfileProvider>().notifyDataChanged();
      _loadDashboard();
    }
  }

  Future<void> _openManageFeatures({BuildContext? sourceContext}) async {
    HapticFeedback.selectionClick();
    final profileId = context.read<ActiveProfileProvider>().activeProfileId;
    final updated = await pushTempoMorphRoute<List<String>>(
      context: context,
      sourceContext: sourceContext,
      sourceBorderRadius: 999,
      builder: (_) => ManageSummaryFeaturesScreen(
        initialSelectedIds: _enabledSummaryFeatures,
      ),
    );
    if (updated != null && mounted) {
      if (profileId != null && profileId.isNotEmpty) {
        await _db.setSetting(
          'summary_features_$profileId',
          jsonEncode(updated),
        );
        await _db.setSetting('summary_nutrition_introduced_$profileId', '1');
      }
      if (!mounted) return;
      setState(() => _enabledSummaryFeatures = updated);
    }
  }

  Future<void> _persistSummaryOrder(List<String> newOrder) async {
    final profileId = context.read<ActiveProfileProvider>().activeProfileId;
    setState(() => _enabledSummaryFeatures = newOrder);
    if (profileId != null && profileId.isNotEmpty) {
      await _db.setSetting(
        'summary_features_$profileId',
        jsonEncode(newOrder),
      );
    }
  }

  Future<void> _openUnifiedMetric(
    TempoMetricKind kind, {
    BuildContext? sourceContext,
    double borderRadius = 20.0,
  }) async {
    await pushTempoMorphRoute<void>(
      context: context,
      sourceContext: sourceContext,
      sourceBorderRadius: borderRadius,
      builder: (_) => MetricDetailScreen(kind: kind),
    );
    if (mounted) _loadDashboard();
  }

  Future<void> _openActivityStats() async {
    await pushTempoMorphRoute<void>(
      context: context,
      sourceKey: _ovalRingsHintKey,
      sourceBorderRadius: 120,
      sourceColor: AppColors.of(context, listen: false).scaffold,
      builder: (_) => const ActivityStatsScreen(),
    );
    if (mounted) _loadDashboard();
  }

  Future<void> _openHealthSummary() async {
    HapticFeedback.selectionClick();
    await pushTempoMorphRoute<void>(
      context: context,
      sourceKey: _todaysHealthKey,
      sourceBorderRadius: 24,
      builder: (_) => HealthSummaryScreen(initialReport: _healthReport),
    );
    if (mounted) _loadDashboard();
  }

  Future<void> _quickLogMeal() async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.selectionClick();
    final logged = await showQuickLogMealSheet(
      context: context,
      profileId: pid,
      dateKey: TempoRustDb.todayKey(),
    );
    if (logged != null && mounted) {
      provider.notifyDataChanged();
      await _loadDashboard();
      if (mounted) {
        showTempoToast(context, 'Logged ${logged.name} (${logged.calories} kcal)');
      }
    }
  }

  Future<void> _quickAddWater250() async {
    final provider = context.read<ActiveProfileProvider>();
    final pid = provider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.lightImpact();
    _waterDropController.play();
    try {
      await _db.logBodyMetric(
        profileId: pid,
        metricType: 'water',
        value: 250,
        recordedAt: DateTime.now(),
      );
      provider.notifyDataChanged();
      await _loadDashboard();
      if (mounted) showTempoToast(context, '+250 ml water logged');
    } catch (e) {
      debugPrint('Failed to quick-add water: $e');
      if (mounted) {
        showTempoToast(context, 'Could not save water intake', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profileProvider = context.watch<ActiveProfileProvider>();
    final profile = _summary?.profile ?? profileProvider.activeProfile;

    final today = _summary?.today ??
        LocalDailyActivity(dateKey: TempoRustDb.todayKey());
    final dailyHistory = _summary?.dailyHistory ?? const [];
    final weightPts = _summary?.weightHistory ?? const [];
    final waistPts = _summary?.waistHistory ?? const [];
    final sleepPts = _summary?.sleepHistory ?? const [];

    final calGoal = (profile?.dailyCaloriesGoal ?? 600).clamp(100, 10000);
    final stepGoal = (profile?.dailyStepsGoal ?? 7000).clamp(500, 100000);
    final minGoal = (profile?.dailyMinutesGoal ?? 60).clamp(10, 600);

    final calProgress = (today.calories / calGoal).clamp(0.0, 1.0);
    final stepProgress = (today.steps / stepGoal).clamp(0.0, 1.0);
    final minProgress = (today.minutes / minGoal).clamp(0.0, 1.0);

    final topInset = MediaQuery.paddingOf(context).top;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: _isLoading && _summary == null
          ? Center(child: CupertinoActivityIndicator(color: c.accent))
          : Stack(
              fit: StackFit.expand,
              children: [
                RefreshIndicator(
                  color: c.accent,
                  edgeOffset: topInset + 56,
                  onRefresh: _loadDashboard,
                  child: CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      TempoSliverHeader(
                        title: 'Summary',
                        actions: [
                          TempoHeaderAction(
                            buttonKey: _addDataHintKey,
                            tooltip: 'Log Health Data',
                            onPressed: () => _openAddData(
                              sourceKey: _addDataHintKey,
                              borderRadius: 999,
                            ),
                            icon: Icon(
                              CupertinoIcons.add,
                              size: 22,
                              color: c.textPrimary,
                            ),
                          ),
                        ],
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 112),
                        sliver: SliverList.list(
                          children: [
                            // --- Hero Tilted Concentric Oval Activity Rings ---
                            Center(
                              child: SizedBox(
                                width: 296,
                                height: 242,
                                child: Center(
                                  child: KeyedSubtree(
                                    key: _ovalRingsHintKey,
                                    child: RepaintBoundary(
                                      child: CircularActivityRings(
                                        size: 242,
                                        caloriesProgress: calProgress,
                                        stepsProgress: stepProgress,
                                        minutesProgress: minProgress,
                                        onRingTap: (_) => _openActivityStats(),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),

                    // --- Minimal Tempo Daily Activity Snapshot Card ---
                    TempoDitherWaveCard(
                      controller: _activityCardWaveController,
                      borderRadius: 24,
                      child: AppleCard(
                        key: _ringsCardHintKey,
                        borderRadius: 24,
                        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                        child: Column(
                        children: [
                          IntrinsicHeight(
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  child: _RingMetricColumn(
                                    icon: CupertinoIcons.flame_fill,
                                    accentColor: const Color(0xFFF36432),
                                    title: 'Calories',
                                    value: NumberFormat('#,###')
                                        .format(today.calories),
                                    goalText:
                                        '${NumberFormat('#,###').format(calGoal)} kcal',
                                    progress: calProgress,
                                    isHighlighted: false,
                                    onTap: (colCtx) => _openUnifiedMetric(
                                      TempoMetricKind.calories,
                                      sourceContext: colCtx,
                                      borderRadius: 16,
                                    ),
                                  ),
                                ),
                                VerticalDivider(
                                  width: 12,
                                  thickness: 0.7,
                                  indent: 6,
                                  endIndent: 6,
                                  color: c.divider,
                                ),
                                Expanded(
                                  child: _RingMetricColumn(
                                    icon: Icons.directions_walk_rounded,
                                    accentColor: const Color(0xFF93DC2A),
                                    title: 'Steps',
                                    value: NumberFormat('#,###')
                                        .format(today.steps),
                                    goalText: NumberFormat('#,###')
                                        .format(stepGoal),
                                    progress: stepProgress,
                                    isHighlighted: false,
                                    onTap: (colCtx) => _pedometerActive
                                        ? _openUnifiedMetric(
                                            TempoMetricKind.steps,
                                            sourceContext: colCtx,
                                            borderRadius: 16,
                                          )
                                        : _enableStepsTracking(),
                                  ),
                                ),
                                VerticalDivider(
                                  width: 12,
                                  thickness: 0.7,
                                  indent: 6,
                                  endIndent: 6,
                                  color: c.divider,
                                ),
                                Expanded(
                                  child: _RingMetricColumn(
                                    icon: CupertinoIcons.clock_fill,
                                    accentColor: const Color(0xFF56B7FF),
                                    title: 'Active time',
                                    value: '${today.minutes}',
                                    goalText: '$minGoal min',
                                    progress: minProgress,
                                    isHighlighted: false,
                                    onTap: (colCtx) => _openUnifiedMetric(
                                      TempoMetricKind.minutes,
                                      sourceContext: colCtx,
                                      borderRadius: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Divider(height: 1, color: c.divider),
                          ),
                          // Clean Streak-only footer
                          GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: widget.onSwitchToProgress,
                            child: Row(
                              children: [
                                Text(
                                  'Streak',
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${_summary?.currentStreak ?? 0} ${(_summary?.currentStreak ?? 0) == 1 ? 'day' : 'days'}',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                    letterSpacing: -0.1,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    ),
                    const SizedBox(height: 12),

                    // --- Today's Health / Health Summary Card (Mi Fitness style) ---
                    KeyedSubtree(
                      key: _todaysHealthKey,
                      child: _TodaysHealthCard(
                        report: _healthReport,
                        onTap: _openHealthSummary,
                      ),
                    ),
                    const SizedBox(height: 12),

                    // --- 2-Column Rich Health Metric Grid (user-configurable via Manage health features) ---
                    Builder(
                      builder: (_) {
                        final cardBuilders =
                            <String, Widget Function(bool isGlassDragging)>{
                          'sleep': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.bed_double_fill,
                            jiggIconName: 'weather-moon',
                            badgeColor: const Color(0xFF6B63F6),
                            title: 'Sleep',
                            trailingPill: 'Log',
                            onTrailingPillTap: (tileCtx) => _openAddData(
                              initialMetric: 'sleep',
                              sourceContext: tileCtx,
                              borderRadius: 20,
                            ),
                            primaryValue: (profile?.sleepHours ?? 0) > 0
                                ? '${profile!.sleepHours.toStringAsFixed(1)} hrs'
                                : null,
                            subtitle: (profile?.sleepHours ?? 0) > 0
                                ? _latestTimeLabel(sleepPts)
                                : 'No data',
                            chart: _VerticalTickVisualizer(
                              values: sleepPts.map((e) => e.value).toList(),
                              activeColor: const Color(0xFF6B63F6),
                              leftLabel: '00:00',
                              rightLabel: '24:00',
                            ),
                            onTap: (tileCtx) async {
                              await pushTempoMorphRoute<void>(
                                context: context,
                                sourceContext: tileCtx,
                                sourceBorderRadius: 20,
                                builder: (_) => const SleepDetailScreen(),
                              );
                              if (mounted) _loadDashboard();
                            },
                          ),
                          'weight': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.gauge,
                            badgeColor: const Color(0xFF4CD964),
                            title: 'Weight',
                            primaryValue: (profile?.weightKg ?? 0) > 0
                                ? '${(_weightUnit == 'lb' ? profile!.weightKg * 2.20462262 : profile!.weightKg).toStringAsFixed(2)} $_weightUnit'
                                : null,
                            subtitle: (profile?.weightKg ?? 0) > 0
                                ? _latestTimeLabel(weightPts)
                                : 'No data',
                            chart: _SmoothAreaSparkline(
                              points: weightPts,
                              lineColor: const Color(0xFF4CD964),
                            ),
                            onTap: (tileCtx) async {
                              await pushTempoMorphRoute<void>(
                                context: context,
                                sourceContext: tileCtx,
                                sourceBorderRadius: 20,
                                builder: (_) => const WeightDetailScreen(),
                              );
                              if (mounted) _loadDashboard();
                            },
                          ),
                          'nutrition': (glassDrag) {
                            final nut = _todayNutrition;
                            final cal = nut?.calories ?? 0;
                            final pro = nut?.proteinG ?? 0.0;
                            final carb = nut?.carbsG ?? 0.0;
                            final fat = nut?.fatG ?? 0.0;
                            final fastDur = _fastingState.elapsed();
                            final subtitle = _fastingState.isActive
                                ? 'Fasting ${fastDur.inHours}h ${fastDur.inMinutes.remainder(60)}m'
                                : (cal > 0
                                    ? 'Goal ${NumberFormat('#,###').format(_nutritionTargets.calories)} kcal'
                                    : 'No data');
                            return _HealthGridTile(
                              isGlassDragging: glassDrag,
                              badgeIcon: Icons.eco_rounded,
                              badgeColor: const Color(0xFFFF6A24),
                              title: 'Nutrition',
                              trailingPill: 'Log',
                              onTrailingPillTap: (_) => _quickLogMeal(),
                              primaryValue: cal > 0
                                  ? '${NumberFormat('#,###').format(cal)} kcal'
                                  : null,
                              subtitle: subtitle,
                              chart: SummaryMacroBarCluster(
                                proteinProgress: pro /
                                    (_nutritionTargets.proteinG > 0
                                        ? _nutritionTargets.proteinG
                                        : 1),
                                carbsProgress: carb /
                                    (_nutritionTargets.carbsG > 0
                                        ? _nutritionTargets.carbsG
                                        : 1),
                                fatProgress: fat /
                                    (_nutritionTargets.fatG > 0
                                        ? _nutritionTargets.fatG
                                        : 1),
                                proteinG: pro.round(),
                                carbsG: carb.round(),
                                fatG: fat.round(),
                              ),
                              onTap: (tileCtx) async {
                                if (widget.onSwitchToNutrition != null) {
                                  widget.onSwitchToNutrition!();
                                  return;
                                }
                                await pushTempoMorphRoute<void>(
                                  context: context,
                                  sourceContext: tileCtx,
                                  sourceBorderRadius: 20,
                                  builder: (_) => const NutritionDetailScreen(),
                                );
                                if (mounted) _loadDashboard();
                              },
                            );
                          },
                          'bmi': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.heart_fill,
                            jiggIconName: 'heart',
                            badgeColor: const Color(0xFFE84A4A),
                            title: 'BMI Index',
                            primaryValue: (profile?.bmi ?? 0) > 0
                                ? profile!.bmi.toStringAsFixed(1)
                                : null,
                            subtitle: (profile?.bmi ?? 0) > 0
                                ? '${_bmiLabel(profile!.bmi)} • ${(profile.heightCm).toStringAsFixed(0)} cm'
                                : 'No data',
                            chart: _MiniBmiTrendChart(
                              weightPoints: weightPts,
                              heightCm: profile?.heightCm ?? 0,
                              currentBmi: profile?.bmi ?? 0,
                            ),
                            onTap: (_) => showBmiDetailPopup(
                              context: context,
                              bmi: profile?.bmi ?? 0,
                              heightCm: profile?.heightCm ?? 0,
                              weightPoints: weightPts,
                            ),
                          ),
                          'waist': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.resize_h,
                            badgeColor: const Color(0xFF3CC29E),
                            title: 'Waist',
                            primaryValue: (profile?.waistCm ?? 0) > 0
                                ? '${profile!.waistCm.toStringAsFixed(1)} cm'
                                : null,
                            subtitle: (profile?.waistCm ?? 0) > 0
                                ? _latestTimeLabel(waistPts)
                                : 'No data',
                            chart: _SmoothAreaSparkline(
                              points: waistPts,
                              lineColor: const Color(0xFF3CC29E),
                            ),
                            onTap: (tileCtx) => _openUnifiedMetric(
                              TempoMetricKind.waist,
                              sourceContext: tileCtx,
                              borderRadius: 20,
                            ),
                          ),
                          'burn': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.bolt_fill,
                            jiggIconName: 'flash',
                            badgeColor: const Color(0xFFF39C2E),
                            title: '7-Day Burn',
                            primaryValue:
                                '${dailyHistory.take(7).fold<int>(0, (s, d) => s + d.calories)} kcal',
                            subtitle: '',
                            chart: _VerticalTickVisualizer(
                              values: _last7DaysCalories(dailyHistory),
                              activeColor: const Color(0xFFF39C2E),
                              leftLabel: '7d ago',
                              rightLabel: 'Today',
                            ),
                            onTap: (tileCtx) => _openUnifiedMetric(
                              TempoMetricKind.burn,
                              sourceContext: tileCtx,
                              borderRadius: 20,
                            ),
                          ),
                          'workouts': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.flame_fill,
                            jiggIconName: 'dumbbell',
                            badgeColor: const Color(0xFFE8527A),
                            title: 'Workouts',
                            primaryValue:
                                '${_summary?.totalWorkouts ?? 0} total',
                            subtitle:
                                (_summary?.recentWorkouts.isNotEmpty ?? false)
                                    ? _summary!.recentWorkouts.first.title
                                    : 'No sessions',
                            chart: _VerticalTickVisualizer(
                              values: _last7DaysWorkouts(dailyHistory),
                              activeColor: const Color(0xFFE8527A),
                              leftLabel: 'Mon',
                              rightLabel: 'Sun',
                            ),
                            onTap: (_) => widget.onSwitchToWorkouts?.call(),
                          ),
                          'water': (glassDrag) => _HealthGridTile(
                            isGlassDragging: glassDrag,
                            badgeIcon: CupertinoIcons.drop_fill,
                            jiggIconName: 'drop',
                            jiggController: _waterDropController,
                            badgeColor: const Color(0xFF38BDF8),
                            title: 'Water',
                            trailingPill: '+250',
                            onTrailingPillTap: (_) => _quickAddWater250(),
                            primaryValue: () {
                              final todayKey = TempoRustDb.todayKey();
                              final ml = _waterPoints
                                  .where((p) =>
                                      DateFormat('yyyy-MM-dd')
                                          .format(p.recordedAt.toLocal()) ==
                                      todayKey)
                                  .fold<double>(0, (s, p) => s + p.value)
                                  .round();
                              return ml > 0
                                  ? '${NumberFormat('#,###').format(ml)} ml'
                                  : '0 ml';
                            }(),
                            subtitle:
                                'Goal ${NumberFormat('#,###').format(_waterGoalMl)} ml',
                            chart: _VerticalTickVisualizer(
                              values: _last7DaysWater(_waterPoints),
                              activeColor: const Color(0xFF38BDF8),
                              leftLabel: '7d ago',
                              rightLabel: 'Today',
                            ),
                            onTap: (tileCtx) async {
                              await pushTempoMorphRoute<void>(
                                context: context,
                                sourceContext: tileCtx,
                                sourceBorderRadius: 20,
                                builder: (_) => const WaterDetailScreen(),
                              );
                              if (mounted) _loadDashboard();
                            },
                          ),
                        };

                        final visibleIds = _enabledSummaryFeatures
                            .where(cardBuilders.containsKey)
                            .toList();

                        if (visibleIds.isEmpty) {
                          return AppleCard(
                            borderRadius: 22,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 20,
                              vertical: 22,
                            ),
                            child: Text(
                              'No summary cards selected. Tap Manage health features below to choose what appears here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13.5,
                                height: 1.4,
                              ),
                            ),
                          );
                        }

                        return ReorderableSummaryGrid(
                          key: _summaryGridHintKey,
                          itemIds: visibleIds,
                          spacing: 10,
                          childAspectRatio: 0.94,
                          itemBuilder: (_, id, isDragging) => cardBuilders[id]!(
                            isDragging &&
                                TempoAppearanceService
                                    .instance.value.useLiquidGlass,
                          ),
                          onReorder: _persistSummaryOrder,
                        );
                      },
                    ),

                    const SizedBox(height: 12),

                    // Centered Manage health features Liquid Glass pill below the Summary cards
                    Center(
                      child: Builder(
                        builder: (pillCtx) => TempoLiquidButton(
                          primary: false,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 10,
                          ),
                          onPressed: () =>
                              _openManageFeatures(sourceContext: pillCtx),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'Manage health features',
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 14.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.1,
                                ),
                              ),
                              const SizedBox(width: 5),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 14,
                                color: c.textTertiary,
                              ),
                            ],
                          ),
                        ),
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
    );
  }

  List<double> _last7DaysCalories(List<LocalDailyActivity> history) {
    final now = DateTime.now();
    final map = {for (final h in history) h.dateKey: h.calories.toDouble()};
    return List.generate(7, (i) {
      final d = now.subtract(Duration(days: 6 - i));
      return map[DateFormat('yyyy-MM-dd').format(d)] ?? 0.0;
    });
  }

  List<double> _last7DaysWorkouts(List<LocalDailyActivity> history) {
    final now = DateTime.now();
    final map = {
      for (final h in history) h.dateKey: h.workoutsCount.toDouble(),
    };
    return List.generate(7, (i) {
      final d = now.subtract(Duration(days: 6 - i));
      return map[DateFormat('yyyy-MM-dd').format(d)] ?? 0.0;
    });
  }

  List<double> _last7DaysWater(List<BodyMetricPoint> pts) {
    final now = DateTime.now();
    final sums = <String, double>{};
    for (final p in pts) {
      final key = DateFormat('yyyy-MM-dd').format(p.recordedAt.toLocal());
      sums[key] = (sums[key] ?? 0) + p.value;
    }
    return List.generate(7, (i) {
      final d = now.subtract(Duration(days: 6 - i));
      return sums[DateFormat('yyyy-MM-dd').format(d)] ?? 0.0;
    });
  }

  String _latestTimeLabel(List<BodyMetricPoint> pts) {
    if (pts.isEmpty) return 'Logged locally';
    return DateFormat('MM/dd HH:mm').format(pts.last.recordedAt.toLocal());
  }

  String _bmiLabel(double bmi) {
    if (bmi <= 0) return 'N/A';
    if (bmi < 18.5) return 'Underweight';
    if (bmi < 25) return 'Normal';
    if (bmi < 30) return 'Overweight';
    return 'High';
  }
}

class _RingMetricColumn extends StatelessWidget {
  final IconData icon;
  final Color accentColor;
  final String title;
  final String value;
  final String goalText;
  final double progress;
  final bool isHighlighted;
  final void Function(BuildContext columnContext) onTap;

  const _RingMetricColumn({
    required this.icon,
    required this.accentColor,
    required this.title,
    required this.value,
    required this.goalText,
    required this.progress,
    required this.isHighlighted,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onTap(context),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: isHighlighted
              ? accentColor.withValues(alpha: c.isDark ? 0.14 : 0.10)
              : Colors.transparent,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  icon,
                  size: 14,
                  color: accentColor,
                ),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.6,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 3),
            if (progress >= 1.0)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: c.isDark ? 0.22 : 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      CupertinoIcons.checkmark_alt,
                      size: 11,
                      color: accentColor,
                    ),
                    const SizedBox(width: 2),
                    Flexible(
                      child: Text(
                        'Goal hit',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: accentColor,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              )
            else
              Text(
                goalText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _HealthGridTile extends StatelessWidget {
  final bool isGlassDragging;
  final IconData badgeIcon;
  final String? jiggIconName;
  final JiggIconController? jiggController;
  final Color badgeColor;
  final String title;
  final String? trailingPill;
  final void Function(BuildContext tileContext)? onTrailingPillTap;
  final String? primaryValue;
  final String subtitle;
  final Widget chart;
  final void Function(BuildContext tileContext) onTap;

  const _HealthGridTile({
    this.isGlassDragging = false,
    required this.badgeIcon,
    this.jiggIconName,
    this.jiggController,
    required this.badgeColor,
    required this.title,
    this.trailingPill,
    this.onTrailingPillTap,
    this.primaryValue,
    required this.subtitle,
    required this.chart,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final content = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: badgeColor,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: jiggIconName != null
                        ? TempoJiggIcon(
                            jiggIconName!,
                            variant: JiggIconVariant.solid,
                            color: Colors.white,
                            size: 14,
                            controller: jiggController,
                            trigger: JiggIconTrigger.none,
                            fallbackIcon: badgeIcon,
                          )
                        : Icon(badgeIcon, color: Colors.white, size: 14),
                  ),
                ),
                const Spacer(),
                if (trailingPill != null)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: onTrailingPillTap != null
                        ? () => onTrailingPillTap!(context)
                        : null,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(
                          alpha: c.isDark ? 0.22 : 0.12,
                        ),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        trailingPill!,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w600,
                letterSpacing: -0.2,
              ),
            ),
            const SizedBox(height: 2),
            if (primaryValue != null) ...[
              Text(
                primaryValue!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 17.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.4,
                ),
              ),
            ],
            Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textTertiary,
                fontSize: 11.5,
                height: 1.25,
              ),
            ),
            const Spacer(),
            chart,
          ],
        );

    if (isGlassDragging) {
      return Padding(
        padding: const EdgeInsets.all(13),
        child: content,
      );
    }

    return RepaintBoundary(
      child: AppleCard(
        borderRadius: 20,
        padding: const EdgeInsets.all(13),
        onTap: () => onTap(context),
        child: content,
      ),
    );
  }
}

/// Vertical striped-bar mini visualizer matching the Mi Fitness cards in Screenshot 2.
class _VerticalTickVisualizer extends StatelessWidget {
  final List<double> values;
  final Color activeColor;
  final String leftLabel;
  final String rightLabel;

  const _VerticalTickVisualizer({
    required this.values,
    required this.activeColor,
    required this.leftLabel,
    required this.rightLabel,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    const barCount = 20;
    final maxVal = values.isEmpty
        ? 1.0
        : values.reduce((a, b) => a > b ? a : b).clamp(1.0, double.infinity);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 36,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(barCount, (i) {
              double frac = 0.0;
              if (values.isNotEmpty) {
                final srcIdx =
                    ((i / barCount) * values.length).floor().clamp(0, values.length - 1);
                frac = (values[srcIdx] / maxVal).clamp(0.0, 1.0);
              }
              final hasValue = frac > 0.02;
              return Container(
                width: 3,
                height: hasValue ? (10 + frac * 26) : 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(2),
                  color: hasValue
                      ? activeColor
                      : (c.isDark
                          ? Colors.white.withValues(alpha: 0.11)
                          : Colors.black.withValues(alpha: 0.08)),
                ),
              );
            }),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              leftLabel,
              style: TextStyle(color: c.textTertiary, fontSize: 10),
            ),
            Text(
              rightLabel,
              style: TextStyle(color: c.textTertiary, fontSize: 10),
            ),
          ],
        ),
      ],
    );
  }
}

/// Smooth gradient area line sparkline matching the Weight card in Screenshot 2.
class _SmoothAreaSparkline extends StatelessWidget {
  final List<BodyMetricPoint> points;
  final Color lineColor;

  const _SmoothAreaSparkline({
    required this.points,
    required this.lineColor,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final hasData = points.isNotEmpty;
    final spots = hasData
        ? (points.length == 1
            ? [FlSpot(0, points.first.value), FlSpot(1, points.first.value)]
            : List.generate(
                points.length,
                (i) => FlSpot(i.toDouble(), points[i].value),
              ))
        : const [FlSpot(0, 1), FlSpot(1, 1)];

    final minY = spots.map((s) => s.y).reduce((a, b) => a < b ? a : b) - 1;
    final maxY = spots.map((s) => s.y).reduce((a, b) => a > b ? a : b) + 1;

    final startLabel = hasData
        ? DateFormat('M/d').format(points.first.recordedAt.toLocal())
        : '--';
    final endLabel = hasData
        ? DateFormat('M/d').format(points.last.recordedAt.toLocal())
        : 'Today';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 38,
          child: LineChart(
            LineChartData(
              minY: minY,
              maxY: maxY,
              gridData: const FlGridData(show: false),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              lineTouchData: const LineTouchData(enabled: false),
              lineBarsData: [
                LineChartBarData(
                  isCurved: true,
                  color: hasData
                      ? lineColor
                      : (c.isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.10)),
                  barWidth: 2.2,
                  dotData: const FlDotData(show: false),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        (hasData ? lineColor : c.textTertiary)
                            .withValues(alpha: 0.28),
                        (hasData ? lineColor : c.textTertiary)
                            .withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  spots: spots,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              startLabel,
              style: TextStyle(color: c.textTertiary, fontSize: 10),
            ),
            Text(
              endLabel,
              style: TextStyle(color: c.textTertiary, fontSize: 10),
            ),
          ],
        ),
      ],
    );
  }
}

/// Compact mini version of the expanded BMI popup trend graph (with shaded normal range band).
class _MiniBmiTrendChart extends StatelessWidget {
  final List<BodyMetricPoint> weightPoints;
  final double heightCm;
  final double currentBmi;

  const _MiniBmiTrendChart({
    required this.weightPoints,
    required this.heightCm,
    required this.currentBmi,
  });

  static const Color _lowBlue = Color(0xFF67B7F7);
  static const Color _normalGreen = Color(0xFF5AD16C);
  static const Color _highYellow = Color(0xFFF7C648);
  static const Color _veryHighOrange = Color(0xFFF49342);

  Color _bmiColor(double bmi) {
    if (bmi <= 0) return _normalGreen;
    if (bmi < 18.5) return _lowBlue;
    if (bmi < 24.0) return _normalGreen;
    if (bmi < 28.0) return _highYellow;
    return _veryHighOrange;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final sorted = [...weightPoints]
      ..sort((a, b) => a.recordedAt.compareTo(b.recordedAt));

    final List<({DateTime date, double bmi})> pts = [];
    if (heightCm > 0) {
      final hM = heightCm / 100.0;
      final hSq = hM * hM;
      for (final p in sorted) {
        if (p.value > 0) {
          pts.add((date: p.recordedAt.toLocal(), bmi: p.value / hSq));
        }
      }
    }

    final hasData = pts.isNotEmpty || currentBmi > 0;
    final latestBmi = pts.isNotEmpty ? pts.last.bmi : currentBmi;
    final accent = _bmiColor(latestBmi);

    final spots = pts.length >= 2
        ? List.generate(pts.length, (i) => FlSpot(i.toDouble(), pts[i].bmi))
        : hasData
            ? [FlSpot(0, latestBmi), FlSpot(1, latestBmi)]
            : const [FlSpot(0, 21.2), FlSpot(1, 21.2)];

    final vals = spots.map((s) => s.y).toList();
    final minRaw = vals.reduce((a, b) => a < b ? a : b);
    final maxRaw = vals.reduce((a, b) => a > b ? a : b);
    final minY = (minRaw < 18.0 ? minRaw - 1.5 : 17.0).clamp(12.0, 45.0);
    final maxY = (maxRaw > 25.0 ? maxRaw + 1.5 : 26.0).clamp(minY + 4.0, 50.0);

    final leftLabel = pts.length >= 2
        ? DateFormat('M/d').format(pts.first.date)
        : '18.5';
    final rightLabel = pts.length >= 2
        ? DateFormat('M/d').format(pts.last.date)
        : '24.0';

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 38,
          child: LineChart(
            LineChartData(
              minY: minY,
              maxY: maxY,
              rangeAnnotations: RangeAnnotations(
                horizontalRangeAnnotations: [
                  HorizontalRangeAnnotation(
                    y1: 18.5,
                    y2: 24.0,
                    color: _normalGreen.withValues(
                      alpha: c.isDark ? 0.14 : 0.12,
                    ),
                  ),
                ],
              ),
              gridData: const FlGridData(show: false),
              titlesData: const FlTitlesData(show: false),
              borderData: FlBorderData(show: false),
              lineTouchData: const LineTouchData(enabled: false),
              lineBarsData: [
                LineChartBarData(
                  isCurved: pts.length > 2,
                  color: hasData
                      ? accent
                      : (c.isDark
                          ? Colors.white.withValues(alpha: 0.14)
                          : Colors.black.withValues(alpha: 0.10)),
                  barWidth: 2.2,
                  dotData: FlDotData(
                    show: hasData && pts.length <= 10,
                    getDotPainter: (_, __, ___, idx) => FlDotCirclePainter(
                      radius: (pts.length <= 1 && idx == 1) ? 0 : 2.3,
                      color: accent,
                      strokeWidth: 1.0,
                      strokeColor: c.card,
                    ),
                  ),
                  belowBarData: BarAreaData(
                    show: true,
                    gradient: LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        (hasData ? accent : c.textTertiary)
                            .withValues(alpha: 0.24),
                        (hasData ? accent : c.textTertiary)
                            .withValues(alpha: 0.0),
                      ],
                    ),
                  ),
                  spots: spots,
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              leftLabel,
              style: TextStyle(color: c.textTertiary, fontSize: 10),
            ),
            Text(
              rightLabel,
              style: TextStyle(color: c.textTertiary, fontSize: 10),
            ),
          ],
        ),
      ],
    );
  }
}

/// Mi Fitness-inspired `Today's health` / `Health summary` card displayed on
/// the Summary dashboard directly under the activity rings snapshot card.
class _TodaysHealthCard extends StatelessWidget {
  final HealthSummaryReport? report;
  final VoidCallback onTap;

  const _TodaysHealthCard({
    required this.report,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final r = report;

    final List<HealthTrendMetric> previewMetrics;
    if (r != null && r.changes.isNotEmpty) {
      previewMetrics = r.changes.take(3).map((e) => e.metric).toList();
    } else if (r != null && r.highlights.isNotEmpty) {
      previewMetrics = r.highlights.take(3).map((e) => e.metric).toList();
    } else {
      previewMetrics = const [
        HealthTrendMetric.steps,
        HealthTrendMetric.calories,
        HealthTrendMetric.activeTime,
      ];
    }

    final updatedText = r != null
        ? 'Updated ${DateFormat('MM/dd HH:mm').format(r.updatedAt)}'
        : 'Offline insights';

    final String rightSummaryText;
    if (r == null) {
      rightSummaryText = 'Tap to view';
    } else if (r.isBuildingBaseline) {
      rightSummaryText = '${r.trackedDaysCount.clamp(0, 4)}/4 days logged';
    } else if (r.totalChanges == 0) {
      rightSummaryText = 'All metrics steady';
    } else {
      final parts = <String>[];
      if (r.attentionCount > 0) parts.add('${r.attentionCount} to note');
      if (r.positiveCount > 0) parts.add('${r.positiveCount} looking good');
      rightSummaryText = parts.join(', ');
    }

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 16),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 28,
                height: 28,
                decoration: BoxDecoration(
                  color: const Color(0xFF4F7CFF).withValues(
                    alpha: c.isDark ? 0.22 : 0.14,
                  ),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  CupertinoIcons.doc_text_fill,
                  color: Color(0xFF4F7CFF),
                  size: 15,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  "Today's health",
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
              ),
              Icon(
                CupertinoIcons.chevron_right,
                size: 15,
                color: c.textTertiary,
              ),
            ],
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 13, 14, 13),
            decoration: BoxDecoration(
              color: c.searchBg.withValues(alpha: c.isDark ? 0.72 : 0.78),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Health summary',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.2,
                            ),
                          ),
                          const SizedBox(height: 4),
                          if (r == null || r.isBuildingBaseline)
                            Text(
                              'Building trends',
                              style: TextStyle(
                                color: const Color(0xFF5B6CF9),
                                fontSize: 17,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.3,
                              ),
                            )
                          else
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Text(
                                  '${r.totalChanges}',
                                  style: const TextStyle(
                                    color: Color(0xFF5B6CF9),
                                    fontSize: 23,
                                    fontWeight: FontWeight.w800,
                                    letterSpacing: -0.6,
                                    fontFeatures: [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Flexible(
                                  child: Text(
                                    r.totalChanges == 1
                                        ? 'change'
                                        : 'changes',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Overlapping colored metric icon cluster (Mi Fitness style)
                    SizedBox(
                      width: previewMetrics.length * 22.0 + 10,
                      height: 30,
                      child: Stack(
                        alignment: Alignment.centerRight,
                        children: [
                          for (int i = 0; i < previewMetrics.length; i++)
                            Positioned(
                              left: i * 20.0,
                              child: Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: previewMetrics[i]
                                      .accentColor
                                      .withValues(alpha: c.isDark ? 0.24 : 0.16),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: c.card,
                                    width: 2,
                                  ),
                                ),
                                child: Icon(
                                  previewMetrics[i].icon,
                                  size: 14,
                                  color: previewMetrics[i].accentColor,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        updatedText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 12,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          rightSummaryText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
