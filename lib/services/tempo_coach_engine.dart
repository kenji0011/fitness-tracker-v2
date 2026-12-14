import 'dart:math' as math;

import 'package:intl/intl.dart';

import '../data/exercise_data2.dart';
import '../data/offline_food_catalog.dart';
import '../models/local_profile.dart';
import '../models/workout_model.dart';
import 'muscle_recovery_service.dart';
import 'nutrition_store_service.dart';
import 'progress_tracking_service.dart';
import 'tempo_rust_db.dart';
import 'weight_unit_helper.dart';
import 'workout_history_service.dart';

enum CoachPromptPreset {
  trainToday('What should I train today?'),
  muscleRecovery('Which muscles are recovered?'),
  nutritionCheck('Check my nutrition'),
  weeklyProgress('How is my progress this week?'),
  restDayCheck('Should I take a rest day?');

  final String prompt;
  const CoachPromptPreset(this.prompt);
}

enum CoachMetricTone { accent, positive, warning, info, neutral }

enum CoachActionKind {
  openWorkout,
  openNutrition,
  logMeal,
  openProgress,
  openWorkoutsTab,
}

class CoachMetricChip {
  final String label;
  final String value;
  final CoachMetricTone tone;

  const CoachMetricChip({
    required this.label,
    required this.value,
    this.tone = CoachMetricTone.neutral,
  });
}

class CoachActionCta {
  final String label;
  final CoachActionKind kind;
  final Workout? workout;

  const CoachActionCta({
    required this.label,
    required this.kind,
    this.workout,
  });
}

class TempoCoachReply {
  final String headline;
  final String body;
  final List<CoachMetricChip> metrics;
  final List<String> tips;
  final CoachActionCta? primaryAction;
  final CoachActionCta? secondaryAction;

  const TempoCoachReply({
    required this.headline,
    required this.body,
    this.metrics = const [],
    this.tips = const [],
    this.primaryAction,
    this.secondaryAction,
  });
}

class TempoCoachSnapshot {
  final String profileId;
  final String profileName;
  final String weightUnit;
  final double weightKg;
  final double heightCm;
  final double bmi;
  final int currentStreak;
  final int longestStreak;
  final int totalWorkouts;
  final int todaySteps;
  final int stepsGoal;
  final int todayBurnedKcal;
  final int todayMinutes;
  final int todayWaterMl;
  final int waterGoalMl;
  final double averageSleepHours;
  final MuscleRecoveryReport recovery;
  final StrengthAnalyticsSnapshot strength;
  final DailyNutritionSummary todayNutrition;
  final NutritionTargets nutritionTargets;
  final FastingState fasting;
  final ExerciseRecord? bestLift;
  final int workoutsLast3Days;
  final bool isRestDayToday;
  final DateTime generatedAt;

  const TempoCoachSnapshot({
    required this.profileId,
    required this.profileName,
    required this.weightUnit,
    required this.weightKg,
    required this.heightCm,
    required this.bmi,
    required this.currentStreak,
    required this.longestStreak,
    required this.totalWorkouts,
    required this.todaySteps,
    required this.stepsGoal,
    required this.todayBurnedKcal,
    required this.todayMinutes,
    required this.todayWaterMl,
    required this.waterGoalMl,
    required this.averageSleepHours,
    required this.recovery,
    required this.strength,
    required this.todayNutrition,
    required this.nutritionTargets,
    required this.fasting,
    required this.bestLift,
    required this.workoutsLast3Days,
    this.isRestDayToday = false,
    required this.generatedAt,
  });

  int get remainingCalories =>
      nutritionTargets.calories - todayNutrition.calories;

  int get remainingProteinG =>
      (nutritionTargets.proteinG - todayNutrition.proteinG).round();

  int get remainingCarbsG =>
      (nutritionTargets.carbsG - todayNutrition.carbsG).round();

  int get remainingFatG =>
      (nutritionTargets.fatG - todayNutrition.fatG).round();
}

/// 100% offline data-aware training & nutrition advisor.
/// Reads directly from Tempo's local SQLite records, muscle recovery report,
/// strength analytics, nutrition & fasting logs, and built-in workout/food
/// catalogs with zero network dependency.
abstract final class TempoCoachEngine {
  static Future<TempoCoachSnapshot> loadSnapshot(
    String profileId, {
    DateTime? nowOverride,
  }) async {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final todayKey = NutritionStoreService.dateKeyFor(now);
    final db = TempoRustDb.instance;
    final progress = ProgressTrackingService(profileId: profileId);
    final historyService = WorkoutHistoryService(profileId: profileId);
    final nutritionStore = NutritionStoreService.instance;

    final results = await Future.wait<Object?>([
      db.getProfile(profileId), // 0
      db.getDashboardSummary(profileId), // 1
      WeightUnitHelper.loadUnit(profileId), // 2
      progress.getExerciseRecords(), // 3
      historyService.getWorkoutHistory(), // 4
      nutritionStore.loadAllEntries(profileId), // 5
      nutritionStore.loadFasting(profileId), // 6
      db.getBodyMetricHistory(profileId, 'water', limit: 30), // 7
      db.getBodyMetricHistory(profileId, 'sleep', limit: 14), // 8
      db.getSetting('water_goal_ml_$profileId'), // 9
    ]);

    final profile = results[0] as LocalProfile?;
    final summary = results[1] as LocalDashboardSummary;
    final weightUnit = (results[2] as String?) ?? 'kg';
    final records = results[3] as List<ExerciseRecord>;
    final workouts = results[4] as List<WorkoutHistory>;
    final nutritionEntries = results[5] as List<NutritionEntry>;
    final fasting = results[6] as FastingState;
    final waterPts = results[7] as List<BodyMetricPoint>;
    final sleepPts = results[8] as List<BodyMetricPoint>;
    final savedWaterGoal =
        int.tryParse((results[9] as String?) ?? '') ?? 2500;
    const isRestDayToday = false;

    final weightKg = profile?.weightKg ?? 0.0;
    final targets = await nutritionStore.loadTargets(
      profileId,
      fallbackWeightKg: weightKg,
    );

    final recovery = MuscleRecoveryService.computeRecovery(
      records: records,
      workouts: workouts,
      nowOverride: now,
    );
    final strength = MuscleRecoveryService.computeStrengthAnalytics(
      records: records,
      workouts: workouts,
      nowOverride: now,
    );
    final todayNutrition = NutritionStoreService.summarizeDay(
      dateKey: todayKey,
      allEntries: nutritionEntries,
      targets: targets,
    );

    final todayWaterMl = waterPts
        .where((p) =>
            NutritionStoreService.dateKeyFor(p.recordedAt.toLocal()) ==
            todayKey)
        .fold<double>(0, (sum, p) => sum + p.value)
        .round();

    double avgSleep = profile?.sleepHours ?? 0.0;
    if (sleepPts.isNotEmpty) {
      final recent = sleepPts.length > 7
          ? sleepPts.sublist(sleepPts.length - 7)
          : sleepPts;
      avgSleep =
          recent.fold<double>(0, (s, p) => s + p.value) / recent.length;
    }

    ExerciseRecord? bestLift;
    double best1Rm = 0.0;
    for (final r in records) {
      if (r.weightUsed <= 0) continue;
      final e1rm = MuscleRecoveryService.estimate1Rm(
        r.weightUsed,
        r.repsPerformed,
      );
      if (e1rm > best1Rm) {
        best1Rm = e1rm;
        bestLift = r;
      }
    }

    final cutoff3d = now.subtract(const Duration(hours: 72));
    final workoutsLast3Days = workouts
        .where((w) => !w.isCheated && !w.completedAt.toLocal().isBefore(cutoff3d))
        .length;

    return TempoCoachSnapshot(
      profileId: profileId,
      profileName:
          (profile?.displayName.trim().isNotEmpty ?? false)
              ? profile!.displayName.trim()
              : 'Athlete',
      weightUnit: weightUnit,
      weightKg: weightKg,
      heightCm: profile?.heightCm ?? 0.0,
      bmi: profile?.bmi ?? 0.0,
      currentStreak: summary.currentStreak,
      longestStreak: summary.longestStreak,
      totalWorkouts: summary.totalWorkouts,
      todaySteps: summary.today.steps,
      stepsGoal: profile?.dailyStepsGoal ?? 10000,
      todayBurnedKcal: summary.today.calories,
      todayMinutes: summary.today.minutes,
      todayWaterMl: todayWaterMl,
      waterGoalMl: savedWaterGoal.clamp(500, 8000),
      averageSleepHours: avgSleep,
      recovery: recovery,
      strength: strength,
      todayNutrition: todayNutrition,
      nutritionTargets: targets,
      fasting: fasting,
      bestLift: bestLift,
      workoutsLast3Days: workoutsLast3Days,
      isRestDayToday: isRestDayToday,
      generatedAt: now,
    );
  }

  /// Concise opening status brief grounded in today's local metrics.
  static TempoCoachReply buildWelcomeBrief(TempoCoachSnapshot s) {
    final readiness = s.recovery.overallReadinessPercent;
    final topGroup = _pickBestTrainingFocus(s.recovery);
    final recWorkout = _findWorkoutForGroup(
      topGroup,
      preferModerate: readiness < 85,
    );

    final greeting = _timeOfDayGreeting(s.generatedAt);
    final calRemaining = s.remainingCalories;
    final nutritionLine = s.todayNutrition.entries.isEmpty
        ? 'No meals logged yet today.'
        : calRemaining >= 0
            ? '${NumberFormat('#,###').format(calRemaining)} kcal and ${math.max(0, s.remainingProteinG)}g protein left today.'
            : '${NumberFormat('#,###').format(calRemaining.abs())} kcal above your daily target.';

    final body = readiness < 62
        ? 'Your body readiness is at $readiness% with fatigued muscle groups still recovering. Prioritize light movement, hydration, or a rest day. $nutritionLine'
        : 'Overall muscle readiness is $readiness%, with ${topGroup.label} fresh and ready to work. $nutritionLine';

    return TempoCoachReply(
      headline: '$greeting, ${s.profileName}',
      body: body,
      metrics: [
        CoachMetricChip(
          label: 'Readiness',
          value: '$readiness%',
          tone: readiness >= 80
              ? CoachMetricTone.positive
              : (readiness >= 60
                  ? CoachMetricTone.warning
                  : CoachMetricTone.accent),
        ),
        CoachMetricChip(
          label: 'Protein',
          value:
              '${s.todayNutrition.proteinG.round()}/${s.nutritionTargets.proteinG}g',
          tone: s.todayNutrition.proteinG >= s.nutritionTargets.proteinG * 0.85
              ? CoachMetricTone.positive
              : CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Streak',
          value: '${s.currentStreak}d',
          tone: s.currentStreak > 0
              ? CoachMetricTone.accent
              : CoachMetricTone.neutral,
        ),
      ],
      primaryAction: readiness >= 62 && recWorkout != null
          ? CoachActionCta(
              label: 'Start ${recWorkout.title}',
              kind: CoachActionKind.openWorkout,
              workout: recWorkout,
            )
          : const CoachActionCta(
              label: 'Log a Meal',
              kind: CoachActionKind.logMeal,
            ),
    );
  }

  static TempoCoachReply answerPreset(
    CoachPromptPreset preset,
    TempoCoachSnapshot s,
  ) {
    return switch (preset) {
      CoachPromptPreset.trainToday => _buildTrainTodayReply(s),
      CoachPromptPreset.muscleRecovery => _buildRecoveryReply(s),
      CoachPromptPreset.nutritionCheck => _buildNutritionReply(s),
      CoachPromptPreset.weeklyProgress => _buildProgressReply(s),
      CoachPromptPreset.restDayCheck => _buildRestDayReply(s),
    };
  }

  static TempoCoachReply answerQuery(String rawQuery, TempoCoachSnapshot s) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return buildWelcomeBrief(s);

    // 1. Specific muscle group inspection
    final specificMuscle = _detectMuscleInQuery(q);
    if (specificMuscle != null &&
        !q.contains('all muscle') &&
        !q.contains('which muscle')) {
      return _buildSingleMuscleReply(specificMuscle, s);
    }

    // 2. Rest day / soreness / fatigue
    if (_matchesAny(q, [
      'rest day',
      'take a rest',
      'sore',
      'tired',
      'fatigu',
      'overtrain',
      'deload',
      'skip gym',
      'break today',
    ])) {
      return _buildRestDayReply(s);
    }

    // 3. Intermittent fasting
    if (_matchesAny(q, [
      'fast',
      'fasting',
      '16:8',
      'eating window',
      'break my fast',
    ])) {
      return _buildFastingReply(s);
    }

    // 4. Meal & high-protein food suggestions
    if (_matchesAny(q, [
      'protein',
      'eat',
      'meal',
      'food',
      'snack',
      'dinner',
      'lunch',
      'breakfast',
      'ulam',
      'filipino',
      'hungry',
      'chicken',
      'rice',
    ])) {
      return _buildFoodSuggestionReply(s);
    }

    // 5. Nutrition & macros overview
    if (_matchesAny(q, [
      'nutrition',
      'macro',
      'calorie',
      'kcal',
      'carb',
      'fat',
      'diet',
      'cut',
      'bulk',
    ])) {
      return _buildNutritionReply(s);
    }

    // 6. Muscle recovery map overview
    if (_matchesAny(q, [
      'recover',
      'fresh',
      'readiness',
      'muscle',
      'ready',
    ])) {
      return _buildRecoveryReply(s);
    }

    // 7. Weekly progress, PRs, volume, streak
    if (_matchesAny(q, [
      'progress',
      'volume',
      'tonnage',
      'strength',
      'pr',
      'record',
      'streak',
      'week',
      'score',
      'lift',
    ])) {
      return _buildProgressReply(s);
    }

    // 8. Sleep check
    if (_matchesAny(q, ['sleep', 'nap', 'insomnia', 'bedtime'])) {
      return _buildSleepReply(s);
    }

    // 9. Hydration check
    if (_matchesAny(q, ['water', 'hydrat', 'drink', 'thirst'])) {
      return _buildHydrationReply(s);
    }

    // 10. Weight / BMI
    if (_matchesAny(q, ['weight', 'bmi', 'scale', 'body mass'])) {
      return _buildWeightReply(s);
    }

    // 11. What to train today / workout suggestion
    if (_matchesAny(q, [
      'train',
      'workout',
      'exercise',
      'session',
      'routine',
      'gym',
      'today',
      'plan',
    ])) {
      return _buildTrainTodayReply(s);
    }

    // Helpful offline fallback
    final topGroup = _pickBestTrainingFocus(s.recovery);
    return TempoCoachReply(
      headline: 'Offline Coach Summary',
      body:
          'I read your local Tempo training, recovery, and nutrition data right on your device. Right now your readiness is ${s.recovery.overallReadinessPercent}% (${topGroup.label} is freshest), and you have logged ${NumberFormat('#,###').format(s.todayNutrition.calories)} kcal today.',
      metrics: [
        CoachMetricChip(
          label: 'Readiness',
          value: '${s.recovery.overallReadinessPercent}%',
          tone: CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Weekly Vol',
          value: _formatVolume(s.strength.weeklyVolumeKg, s.weightUnit),
          tone: CoachMetricTone.accent,
        ),
        CoachMetricChip(
          label: 'Calories',
          value: '${NumberFormat('#,###').format(s.todayNutrition.calories)} kcal',
          tone: CoachMetricTone.info,
        ),
      ],
      tips: const [
        'Ask "What should I train today?" for a recovery-matched workout',
        'Ask "What should I eat for protein?" for local meal picks',
        'Ask about any muscle group like Chest, Back, or Legs',
      ],
      primaryAction: const CoachActionCta(
        label: 'Browse Workouts',
        kind: CoachActionKind.openWorkoutsTab,
      ),
    );
  }

  static TempoCoachReply _buildTrainTodayReply(TempoCoachSnapshot s) {
    final readiness = s.recovery.overallReadinessPercent;
    final fatigued = s.recovery.fatiguedGroups;

    if (readiness < 55 && fatigued.length >= 4) {
      return TempoCoachReply(
        headline: 'Active Recovery Recommended',
        body:
            'Your overall readiness is $readiness% with ${fatigued.length} muscle groups still fatigued (${fatigued.take(3).map((m) => m.label).join(', ')}). A light walk, stretching, or core mobility session will protect your strength gains today.',
        metrics: [
          CoachMetricChip(
            label: 'Readiness',
            value: '$readiness%',
            tone: CoachMetricTone.warning,
          ),
          CoachMetricChip(
            label: 'Last 72h',
            value: '${s.workoutsLast3Days} sessions',
            tone: CoachMetricTone.neutral,
          ),
          CoachMetricChip(
            label: 'Steps',
            value: NumberFormat('#,###').format(s.todaySteps),
            tone: CoachMetricTone.info,
          ),
        ],
        tips: [
          'Aim for ${NumberFormat('#,###').format(s.waterGoalMl)} ml of water to speed up muscle repair',
          'Hit at least ${s.nutritionTargets.proteinG}g protein even on lighter days',
        ],
        primaryAction: const CoachActionCta(
          label: 'Check Recovery Map',
          kind: CoachActionKind.openProgress,
        ),
      );
    }

    final focus = _pickBestTrainingFocus(s.recovery);
    final status = s.recovery.statusOf(focus);
    final preferEasy = readiness < 74 || s.totalWorkouts < 3;
    final workout = _findWorkoutForGroup(
      focus,
      preferEasy: preferEasy,
      preferModerate: !preferEasy && s.totalWorkouts < 12,
    );

    final avoidText = fatigued.isEmpty
        ? 'All major muscle groups are cleared for normal intensity.'
        : 'Give ${fatigued.take(2).map((m) => m.label).join(' and ')} more time to recover before loading them heavy again.';

    return TempoCoachReply(
      headline: 'Train ${focus.label} Today',
      body:
          '${focus.label} is at ${status.recoveryPercent}% recovery with ${status.setsLast7Days} sets logged over the last 7 days. ${workout != null ? '${workout.title} (${workout.duration}, ${workout.level}) matches your readiness well.' : 'A focused ${focus.label} session fits your current recovery.'} $avoidText',
      metrics: [
        CoachMetricChip(
          label: focus.label,
          value: '${status.recoveryPercent}% fresh',
          tone: CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Readiness',
          value: '$readiness%',
          tone: readiness >= 80
              ? CoachMetricTone.positive
              : CoachMetricTone.warning,
        ),
        if (workout != null)
          CoachMetricChip(
            label: 'Duration',
            value: workout.duration,
            tone: CoachMetricTone.accent,
          ),
      ],
      tips: [
        'Warm up with 1 to 2 lighter sets before pushing working weight',
        if (s.remainingProteinG > 25)
          'Plan a post-workout meal with at least 25 to 35g protein',
      ],
      primaryAction: workout != null
          ? CoachActionCta(
              label: 'Start ${workout.title}',
              kind: CoachActionKind.openWorkout,
              workout: workout,
            )
          : const CoachActionCta(
              label: 'Open Workouts',
              kind: CoachActionKind.openWorkoutsTab,
            ),
    );
  }

  static TempoCoachReply _buildRecoveryReply(TempoCoachSnapshot s) {
    final report = s.recovery;
    final freshest = report.freshestGroups.take(4).toList();
    final fatigued = report.fatiguedGroups;
    final recovering = report.byGroup.values
        .where((st) => st.recoveryPercent >= 50 && st.recoveryPercent < 85)
        .toList()
      ..sort((a, b) => a.recoveryPercent.compareTo(b.recoveryPercent));

    final freshNames = freshest.map((m) => m.label).join(', ');
    final fatigueSummary = fatigued.isEmpty
        ? (recovering.isEmpty
            ? 'Every tracked muscle group is fully recovered and ready to train.'
            : '${recovering.take(3).map((e) => '${e.group.label} (${e.recoveryPercent}%)').join(', ')} are mid-recovery.')
        : 'Still fatigued: ${fatigued.take(3).map((m) => '${m.label} (${report.statusOf(m).recoveryPercent}%)').join(', ')}.';

    final bestGroup = _pickBestTrainingFocus(report);
    final recWorkout = _findWorkoutForGroup(bestGroup);

    return TempoCoachReply(
      headline: '${report.overallReadinessPercent}% Overall Readiness',
      body: 'Freshest groups right now: $freshNames. $fatigueSummary',
      metrics: [
        CoachMetricChip(
          label: 'Readiness',
          value: '${report.overallReadinessPercent}%',
          tone: report.overallReadinessPercent >= 80
              ? CoachMetricTone.positive
              : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: 'Fatigued',
          value: '${fatigued.length} groups',
          tone: fatigued.isEmpty
              ? CoachMetricTone.positive
              : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: 'Top Focus',
          value: bestGroup.label,
          tone: CoachMetricTone.accent,
        ),
      ],
      tips: [
        'Large groups (Legs, Back, Chest) need 48 to 72 hours after heavy sets',
        'Smaller groups (Core, Calves, Arms) bounce back in 36 to 48 hours',
      ],
      primaryAction: const CoachActionCta(
        label: 'Open 3D Recovery Map',
        kind: CoachActionKind.openProgress,
      ),
      secondaryAction: recWorkout != null
          ? CoachActionCta(
              label: 'Train ${bestGroup.label}',
              kind: CoachActionKind.openWorkout,
              workout: recWorkout,
            )
          : null,
    );
  }

  static TempoCoachReply _buildSingleMuscleReply(
    MuscleGroup group,
    TempoCoachSnapshot s,
  ) {
    final st = s.recovery.statusOf(group);
    final workout = _findWorkoutForGroup(group);
    final canTrain = st.recoveryPercent >= 75;
    final hoursNote = st.lastTrainedAt == null
        ? 'Not trained in the past 7 days.'
        : 'Last trained ${_formatTimeAgo(st.lastTrainedAt!, s.generatedAt)} with ${st.setsLast7Days} sets logged this week.';

    return TempoCoachReply(
      headline: '${group.label} at ${st.recoveryPercent}%',
      body: canTrain
          ? '${group.label} is ${st.statusLabel.toLowerCase()} and ready for a solid session. $hoursNote'
          : '${group.label} is currently ${st.statusLabel.toLowerCase()}. $hoursNote Wait until recovery passes 80% before pushing peak intensity.',
      metrics: [
        CoachMetricChip(
          label: 'Recovery',
          value: '${st.recoveryPercent}%',
          tone: canTrain ? CoachMetricTone.positive : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: '7-Day Sets',
          value: '${st.setsLast7Days} sets',
          tone: CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Window',
          value: '${group.recoveryWindowHours.round()}h',
          tone: CoachMetricTone.neutral,
        ),
      ],
      primaryAction: canTrain && workout != null
          ? CoachActionCta(
              label: 'Start ${workout.title}',
              kind: CoachActionKind.openWorkout,
              workout: workout,
            )
          : const CoachActionCta(
              label: 'Open Recovery Map',
              kind: CoachActionKind.openProgress,
            ),
    );
  }

  static TempoCoachReply _buildNutritionReply(TempoCoachSnapshot s) {
    final nut = s.todayNutrition;
    final t = s.nutritionTargets;
    final remCal = s.remainingCalories;
    final remPro = s.remainingProteinG;

    final entryCount = nut.entries.length;
    final statusLine = entryCount == 0
        ? 'You have not logged any meals yet today. Your daily target is ${NumberFormat('#,###').format(t.calories)} kcal with ${t.proteinG}g protein.'
        : remCal >= 0
            ? 'You have logged ${NumberFormat('#,###').format(nut.calories)} of ${NumberFormat('#,###').format(t.calories)} kcal across $entryCount ${entryCount == 1 ? 'entry' : 'entries'}. You still have ${NumberFormat('#,###').format(remCal)} kcal and ${math.max(0, remPro)}g protein left.'
            : 'You are ${NumberFormat('#,###').format(remCal.abs())} kcal over your ${NumberFormat('#,###').format(t.calories)} kcal target today, with ${nut.proteinG.round()}g of ${t.proteinG}g protein logged.';

    final picks = _pickOfflineFoodsForTarget(
      remainingCalories: remCal > 100 ? remCal : 450,
      remainingProteinG: remPro > 10 ? remPro : 25,
    );

    return TempoCoachReply(
      headline: entryCount == 0
          ? 'Start Today\'s Nutrition Log'
          : 'Nutrition Score ${nut.nutritionScore}/100',
      body: statusLine,
      metrics: [
        CoachMetricChip(
          label: 'Calories',
          value: '${NumberFormat('#,###').format(nut.calories)}/${NumberFormat('#,###').format(t.calories)}',
          tone: remCal >= 0 ? CoachMetricTone.accent : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: 'Protein',
          value: '${nut.proteinG.round()}/${t.proteinG}g',
          tone: nut.proteinG >= t.proteinG * 0.85
              ? CoachMetricTone.positive
              : CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Carbs / Fat',
          value: '${nut.carbsG.round()}g / ${nut.fatG.round()}g',
          tone: CoachMetricTone.neutral,
        ),
      ],
      tips: [
        for (final food in picks.take(2))
          '${food.name} (${food.servingLabel}): ${food.calories} kcal, ${food.proteinG.round()}g protein',
        if (s.fasting.isActive)
          'Active ${s.fasting.protocolLabel} fast (${s.fasting.stageLabel(s.generatedAt)})',
      ],
      primaryAction: const CoachActionCta(
        label: 'Log a Meal',
        kind: CoachActionKind.logMeal,
      ),
      secondaryAction: const CoachActionCta(
        label: 'Open Nutrition',
        kind: CoachActionKind.openNutrition,
      ),
    );
  }

  static TempoCoachReply _buildFoodSuggestionReply(TempoCoachSnapshot s) {
    final remCal = s.remainingCalories;
    final remPro = s.remainingProteinG;
    final picks = _pickOfflineFoodsForTarget(
      remainingCalories: remCal > 120 ? remCal : 420,
      remainingProteinG: remPro > 10 ? remPro : 28,
    );

    final lead = remPro > 15
        ? 'You need ${remPro}g more protein${remCal > 0 ? ' within ${NumberFormat('#,###').format(remCal)} kcal' : ''} to stay on target today. Here are high-protein picks from Tempo\'s offline catalog:'
        : 'Your protein intake (${s.todayNutrition.proteinG.round()}g of ${s.nutritionTargets.proteinG}g) is in strong shape. Balanced offline options if you need another meal:';

    return TempoCoachReply(
      headline: remPro > 15
          ? 'Smart Picks for ${remPro}g Protein'
          : 'Balanced Meal Ideas',
      body: lead,
      metrics: [
        CoachMetricChip(
          label: 'Protein Left',
          value: '${math.max(0, remPro)}g',
          tone: remPro > 20 ? CoachMetricTone.info : CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Calories Left',
          value: '${NumberFormat('#,###').format(math.max(0, remCal))} kcal',
          tone: CoachMetricTone.accent,
        ),
      ],
      tips: [
        for (final food in picks.take(3))
          '${food.name} (${food.servingLabel}): ${food.calories} kcal, ${food.proteinG.round()}g P, ${food.carbsG.round()}g C, ${food.fatG.round()}g F',
      ],
      primaryAction: const CoachActionCta(
        label: 'Log a Meal Now',
        kind: CoachActionKind.logMeal,
      ),
      secondaryAction: const CoachActionCta(
        label: 'Open Nutrition',
        kind: CoachActionKind.openNutrition,
      ),
    );
  }

  static TempoCoachReply _buildFastingReply(TempoCoachSnapshot s) {
    final f = s.fasting;
    if (f.isActive && f.startedAt != null) {
      final elapsed = f.elapsed(s.generatedAt);
      final h = elapsed.inHours;
      final m = elapsed.inMinutes.remainder(60);
      final pct = (f.progress(s.generatedAt) * 100).round();
      final remaining = Duration(hours: f.targetHours) - elapsed;
      final remText = remaining.isNegative
          ? 'Goal reached. Break your fast whenever you are ready with lean protein.'
          : '${remaining.inHours}h ${remaining.inMinutes.remainder(60)}m remaining until your ${f.protocolLabel} goal.';
      return TempoCoachReply(
        headline: '${f.protocolLabel} Fast in Progress',
        body:
            'You are ${h}h ${m}m into your fast (${f.stageLabel(s.generatedAt)}). $remText',
        metrics: [
          CoachMetricChip(
            label: 'Elapsed',
            value: '${h}h ${m}m',
            tone: CoachMetricTone.accent,
          ),
          CoachMetricChip(
            label: 'Progress',
            value: '$pct%',
            tone: pct >= 100 ? CoachMetricTone.positive : CoachMetricTone.info,
          ),
          CoachMetricChip(
            label: 'Completed',
            value: '${f.completedFasts} fasts',
            tone: CoachMetricTone.neutral,
          ),
        ],
        tips: const [
          'Stay hydrated with water or unsweetened tea while fasting',
          'Open your eating window with protein and fiber first to avoid energy crashes',
        ],
        primaryAction: const CoachActionCta(
          label: 'Open Fasting Timer',
          kind: CoachActionKind.openNutrition,
        ),
      );
    }

    return TempoCoachReply(
      headline: 'Fasting Timer Ready (${f.protocolLabel})',
      body:
          'No active fast right now. You have completed ${f.completedFasts} fast${f.completedFasts == 1 ? '' : 's'} so far. Starting a 16:8 fast right after dinner is the easiest way to keep your eating window consistent.',
      metrics: [
        CoachMetricChip(
          label: 'Protocol',
          value: f.protocolLabel,
          tone: CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Completed',
          value: '${f.completedFasts}',
          tone: CoachMetricTone.positive,
        ),
      ],
      primaryAction: const CoachActionCta(
        label: 'Start Fast in Nutrition',
        kind: CoachActionKind.openNutrition,
      ),
    );
  }

  static TempoCoachReply _buildProgressReply(TempoCoachSnapshot s) {
    final st = s.strength;
    final volStr = _formatVolume(st.weeklyVolumeKg, s.weightUnit);
    final delta = st.weekDeltaKg;
    final deltaStr = delta.abs() < 1
        ? 'Steady vs last week'
        : '${delta >= 0 ? '+' : '-'}${_formatVolume(delta.abs(), s.weightUnit)} vs last week';

    final bestLiftLine = s.bestLift != null
        ? 'Your top tracked lift is ${s.bestLift!.exerciseName} at ${WeightUnitHelper.format(s.bestLift!.weightUsed, s.weightUnit, decimals: 1)} x ${s.bestLift!.repsPerformed} reps (est. 1RM ${WeightUnitHelper.format(st.bestEstimated1RmKg, s.weightUnit, decimals: 1)}).'
        : 'Log weights and reps inside any exercise to unlock estimated 1RM and automatic PR tracking.';

    return TempoCoachReply(
      headline: st.strengthScore > 0
          ? 'Strength Score ${st.strengthScore}/100'
          : 'Build Your Baseline',
      body:
          'You have completed ${st.weeklySessionCount} workout${st.weeklySessionCount == 1 ? '' : 's'} and $volStr of training volume this week ($deltaStr). $bestLiftLine',
      metrics: [
        CoachMetricChip(
          label: 'Weekly Vol',
          value: volStr,
          tone: CoachMetricTone.accent,
        ),
        CoachMetricChip(
          label: 'Sessions',
          value: '${st.weeklySessionCount} this wk',
          tone: st.weeklySessionCount >= 3
              ? CoachMetricTone.positive
              : CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Streak',
          value: '${s.currentStreak}d (best ${s.longestStreak}d)',
          tone: CoachMetricTone.neutral,
        ),
      ],
      tips: [
        if (st.weeklySessionCount < 3)
          'Aim for 3 to 4 weekly sessions to raise your Strength Score steadily',
        if (delta < 0 && st.previousWeekVolumeKg > 0)
          'Add 1 working set or 2.5% load on your next fresh muscle session',
        if (delta >= 0 && st.weeklyVolumeKg > 0)
          'Solid progression this week, keep recovery and protein aligned',
      ],
      primaryAction: const CoachActionCta(
        label: 'Open Progress Tab',
        kind: CoachActionKind.openProgress,
      ),
    );
  }

  static TempoCoachReply _buildRestDayReply(TempoCoachSnapshot s) {
    final readiness = s.recovery.overallReadinessPercent;
    final fatiguedCount = s.recovery.fatiguedGroups.length;
    final lowSleep = s.averageSleepHours > 0 && s.averageSleepHours < 6.5;

    final needsRest =
        readiness < 65 || fatiguedCount >= 4 || (s.workoutsLast3Days >= 3 && lowSleep);
    final lightDay = !needsRest && (readiness < 80 || s.workoutsLast3Days >= 3);

    final headline = needsRest
        ? 'Yes, Take a Rest Day'
        : (lightDay ? 'Light Session or Active Rest' : 'Cleared to Train Today');

    final reasons = <String>[];
    if (readiness < 65) {
      reasons.add('readiness is down to $readiness%');
    } else {
      reasons.add('overall readiness is $readiness%');
    }
    if (fatiguedCount > 0) {
      reasons.add('$fatiguedCount muscle group${fatiguedCount == 1 ? ' is' : 's are'} fatigued');
    }
    if (s.workoutsLast3Days > 0) {
      reasons.add('${s.workoutsLast3Days} workout${s.workoutsLast3Days == 1 ? '' : 's'} logged in the last 72h');
    }
    if (lowSleep) {
      reasons.add('sleep averaged ${s.averageSleepHours.toStringAsFixed(1)}h');
    }
    if (s.isRestDayToday) {
      reasons.add('Rest Day Mode is active today to protect your streak');
    }

    final bestGroup = _pickBestTrainingFocus(s.recovery);
    final recWorkout = _findWorkoutForGroup(bestGroup, preferEasy: lightDay);

    return TempoCoachReply(
      headline: s.isRestDayToday ? 'Rest Day Mode Active' : headline,
      body:
          'Right now ${reasons.join(', ')}. ${s.isRestDayToday ? 'Enjoy your recovery day — your streak is protected. Focus on hydration, protein, and mobility.' : needsRest ? 'Rest today so muscle fibers repair stronger for your next session.' : lightDay ? 'You can either rest today or train a fresh group like ${bestGroup.label} at moderate effort.' : '${bestGroup.label} is fresh and ready if you want to train.'}',
      metrics: [
        if (s.isRestDayToday)
          const CoachMetricChip(
            label: 'Rest Mode',
            value: 'Protected',
            tone: CoachMetricTone.info,
          ),
        CoachMetricChip(
          label: 'Readiness',
          value: '$readiness%',
          tone: needsRest
              ? CoachMetricTone.warning
              : CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Last 72h',
          value: '${s.workoutsLast3Days} sessions',
          tone: CoachMetricTone.neutral,
        ),
        if (s.averageSleepHours > 0)
          CoachMetricChip(
            label: 'Avg Sleep',
            value: '${s.averageSleepHours.toStringAsFixed(1)}h',
            tone: lowSleep ? CoachMetricTone.warning : CoachMetricTone.info,
          ),
      ],
      tips: [
        'Keep daily steps steady (8,000+ steps aids blood flow without taxing joints)',
        'Hit your ${s.nutritionTargets.proteinG}g protein target to speed recovery',
      ],
      primaryAction: !needsRest && recWorkout != null
          ? CoachActionCta(
              label: 'Start ${recWorkout.title}',
              kind: CoachActionKind.openWorkout,
              workout: recWorkout,
            )
          : const CoachActionCta(
              label: 'View Recovery Map',
              kind: CoachActionKind.openProgress,
            ),
    );
  }

  static TempoCoachReply _buildSleepReply(TempoCoachSnapshot s) {
    final avg = s.averageSleepHours;
    if (avg <= 0) {
      return const TempoCoachReply(
        headline: 'No Sleep Logged Yet',
        body:
            'Log your nightly sleep from Summary to track how rest affects your muscle recovery and strength readiness.',
        metrics: [
          CoachMetricChip(
            label: 'Target',
            value: '7.5 to 8.5h',
            tone: CoachMetricTone.info,
          ),
        ],
      );
    }

    final good = avg >= 7.0;
    return TempoCoachReply(
      headline: '${avg.toStringAsFixed(1)}h Average Sleep',
      body: good
          ? 'Your recent sleep average supports solid recovery and hormone balance for strength gains.'
          : 'Averaging under 7 hours slows muscle repair and lowers training output. Aim for 30 to 45 minutes earlier lights-out tonight.',
      metrics: [
        CoachMetricChip(
          label: '7-Day Avg',
          value: '${avg.toStringAsFixed(1)}h',
          tone: good ? CoachMetricTone.positive : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: 'Readiness',
          value: '${s.recovery.overallReadinessPercent}%',
          tone: CoachMetricTone.info,
        ),
      ],
    );
  }

  static TempoCoachReply _buildHydrationReply(TempoCoachSnapshot s) {
    final pct = ((s.todayWaterMl / math.max(1, s.waterGoalMl)) * 100).round();
    final rem = math.max(0, s.waterGoalMl - s.todayWaterMl);
    return TempoCoachReply(
      headline: pct >= 100 ? 'Hydration Goal Hit' : '${NumberFormat('#,###').format(rem)} ml Remaining',
      body: pct >= 100
          ? 'You have logged ${NumberFormat('#,###').format(s.todayWaterMl)} ml today, meeting your ${NumberFormat('#,###').format(s.waterGoalMl)} ml daily water target.'
          : 'You are at ${NumberFormat('#,###').format(s.todayWaterMl)} of ${NumberFormat('#,###').format(s.waterGoalMl)} ml ($pct%). Staying hydrated keeps workout performance and recovery sharp.',
      metrics: [
        CoachMetricChip(
          label: 'Today',
          value: '${NumberFormat('#,###').format(s.todayWaterMl)} ml',
          tone: pct >= 100 ? CoachMetricTone.positive : CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Goal',
          value: '${NumberFormat('#,###').format(s.waterGoalMl)} ml',
          tone: CoachMetricTone.neutral,
        ),
      ],
    );
  }

  static TempoCoachReply _buildWeightReply(TempoCoachSnapshot s) {
    if (s.weightKg <= 0) {
      return const TempoCoachReply(
        headline: 'Add Your Weight',
        body:
            'Log your weight in Summary so Tempo can calibrate your daily calories, protein targets, and BMI accurately.',
      );
    }
    final bmiZone = s.bmi <= 0
        ? 'Not calculated'
        : (s.bmi < 18.5
            ? 'Underweight'
            : (s.bmi < 25.0
                ? 'Healthy range'
                : (s.bmi < 30.0 ? 'Overweight' : 'High')));

    return TempoCoachReply(
      headline: WeightUnitHelper.format(s.weightKg, s.weightUnit, decimals: 1),
      body:
          'Your current BMI is ${s.bmi > 0 ? s.bmi.toStringAsFixed(1) : '--'} ($bmiZone). Your nutrition targets are calibrated to ${NumberFormat('#,###').format(s.nutritionTargets.calories)} kcal and ${s.nutritionTargets.proteinG}g protein daily.',
      metrics: [
        CoachMetricChip(
          label: 'Weight',
          value: WeightUnitHelper.format(s.weightKg, s.weightUnit, decimals: 1),
          tone: CoachMetricTone.positive,
        ),
        if (s.bmi > 0)
          CoachMetricChip(
            label: 'BMI',
            value: s.bmi.toStringAsFixed(1),
            tone: CoachMetricTone.info,
          ),
      ],
      primaryAction: const CoachActionCta(
        label: 'Check Nutrition Targets',
        kind: CoachActionKind.openNutrition,
      ),
    );
  }

  static MuscleGroup _pickBestTrainingFocus(MuscleRecoveryReport report) {
    const preferredOrder = [
      MuscleGroup.chest,
      MuscleGroup.back,
      MuscleGroup.quads,
      MuscleGroup.shoulders,
      MuscleGroup.abs,
      MuscleGroup.biceps,
      MuscleGroup.triceps,
    ];

    MuscleGroup best = preferredOrder.first;
    double bestScore = -1.0;

    for (final g in preferredOrder) {
      final st = report.statusOf(g);
      // Prefer high recovery AND fewer sets logged this week for balanced splits.
      final score = st.recoveryPercent - (st.setsLast7Days * 2.2);
      if (score > bestScore) {
        bestScore = score;
        best = g;
      }
    }
    return best;
  }

  static Workout? _findWorkoutForGroup(
    MuscleGroup group, {
    bool preferEasy = false,
    bool preferModerate = true,
  }) {
    final targetFocuses = switch (group) {
      MuscleGroup.chest => const ['chest'],
      MuscleGroup.back => const ['back', 'traps'],
      MuscleGroup.quads ||
      MuscleGroup.hamstrings ||
      MuscleGroup.glutes ||
      MuscleGroup.calves =>
        const ['legs'],
      MuscleGroup.shoulders => const ['shoulders'],
      MuscleGroup.biceps => const ['biceps'],
      MuscleGroup.triceps => const ['triceps'],
      MuscleGroup.forearms => const ['forearms'],
      MuscleGroup.abs => const ['abs', 'core'],
    };

    final matches = exerciseWorkouts
        .where((w) => targetFocuses.contains(w.bodyFocus.toLowerCase().trim()))
        .toList();
    if (matches.isEmpty) {
      return exerciseWorkouts.isNotEmpty ? exerciseWorkouts.first : null;
    }

    final preferredLevel =
        preferEasy ? 'easy' : (preferModerate ? 'medium' : 'hard');
    for (final w in matches) {
      if (w.level.toLowerCase() == preferredLevel) return w;
    }
    return matches.first;
  }

  static List<OfflineFoodItem> _pickOfflineFoodsForTarget({
    required int remainingCalories,
    required int remainingProteinG,
  }) {
    final maxCal = math.max(220, remainingCalories + 80);
    final candidates = OfflineFoodCatalog.items
        .where((item) => item.proteinG >= 12.0 && item.calories <= maxCal)
        .toList();
    final pool = candidates.isNotEmpty
        ? candidates
        : OfflineFoodCatalog.items
            .where((item) => item.proteinG >= 10.0)
            .toList();

    pool.sort((a, b) {
      // Score by protein density + closeness to remaining protein need + slight PH familiarity tiebreak
      final aDensity = a.proteinG / math.max(80, a.calories);
      final bDensity = b.proteinG / math.max(80, b.calories);
      final aScore = aDensity * 100 +
          (a.proteinG >= remainingProteinG * 0.4 ? 4.0 : 0.0) +
          (a.isPhilippineStaple ? 1.5 : 0.0);
      final bScore = bDensity * 100 +
          (b.proteinG >= remainingProteinG * 0.4 ? 4.0 : 0.0) +
          (b.isPhilippineStaple ? 1.5 : 0.0);
      return bScore.compareTo(aScore);
    });
    return pool;
  }

  static MuscleGroup? _detectMuscleInQuery(String q) {
    if (q.contains('chest') || q.contains('pec') || q.contains('bench')) {
      return MuscleGroup.chest;
    }
    if (q.contains('back') || q.contains('lat') || q.contains('pull')) {
      return MuscleGroup.back;
    }
    if (q.contains('shoulder') || q.contains('delt')) {
      return MuscleGroup.shoulders;
    }
    if (q.contains('bicep')) return MuscleGroup.biceps;
    if (q.contains('tricep')) return MuscleGroup.triceps;
    if (q.contains('forearm')) return MuscleGroup.forearms;
    if (q.contains('abs') || q.contains('core') || q.contains('plank')) {
      return MuscleGroup.abs;
    }
    if (q.contains('quad') || q.contains('leg') || q.contains('squat')) {
      return MuscleGroup.quads;
    }
    if (q.contains('glute')) return MuscleGroup.glutes;
    if (q.contains('hamstring')) return MuscleGroup.hamstrings;
    if (q.contains('calv') || q.contains('calf')) return MuscleGroup.calves;
    return null;
  }

  static bool _matchesAny(String q, List<String> terms) =>
      terms.any(q.contains);

  static String _timeOfDayGreeting(DateTime dt) {
    final h = dt.hour;
    if (h < 12) return 'Good morning';
    if (h < 18) return 'Good afternoon';
    return 'Good evening';
  }

  static String _formatVolume(double kg, String unit) {
    final val = WeightUnitHelper.toDisplay(kg, unit);
    if (val >= 1000) {
      return '${(val / 1000).toStringAsFixed(1)}k $unit';
    }
    return '${val.round()} $unit';
  }

  static String _formatTimeAgo(DateTime when, DateTime now) {
    final diff = now.difference(when);
    if (diff.inHours < 1) return 'just now';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    final days = diff.inDays;
    return '${days}d ago';
  }
}
