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

  Map<String, dynamic> toJson() => {
        'label': label,
        'value': value,
        'tone': tone.name,
      };

  factory CoachMetricChip.fromJson(Map<String, dynamic> json) {
    final toneName = json['tone'] as String?;
    final tone = CoachMetricTone.values.firstWhere(
      (t) => t.name == toneName,
      orElse: () => CoachMetricTone.neutral,
    );
    return CoachMetricChip(
      label: (json['label'] as String?) ?? '',
      value: (json['value'] as String?) ?? '',
      tone: tone,
    );
  }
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

  Map<String, dynamic> toJson() => {
        'label': label,
        'kind': kind.name,
        if (workout != null) 'workoutId': workout!.id,
      };

  factory CoachActionCta.fromJson(Map<String, dynamic> json) {
    final kindName = json['kind'] as String?;
    final kind = CoachActionKind.values.firstWhere(
      (k) => k.name == kindName,
      orElse: () => CoachActionKind.openWorkoutsTab,
    );
    final workoutId = json['workoutId'] as String?;
    Workout? resolvedWorkout;
    if (workoutId != null && workoutId.isNotEmpty) {
      for (final w in exerciseWorkouts) {
        if (w.id == workoutId) {
          resolvedWorkout = w;
          break;
        }
      }
    }
    return CoachActionCta(
      label: (json['label'] as String?) ?? 'Open',
      kind: kind,
      workout: resolvedWorkout,
    );
  }
}

class TempoCoachReply {
  final String headline;
  final String body;
  final String topicLabel;
  final String intentId;
  final List<CoachMetricChip> metrics;
  final List<String> tips;
  final List<String> followUps;
  final CoachActionCta? primaryAction;
  final CoachActionCta? secondaryAction;

  const TempoCoachReply({
    required this.headline,
    required this.body,
    this.topicLabel = 'Coach',
    this.intentId = 'general',
    this.metrics = const [],
    this.tips = const [],
    this.followUps = const [],
    this.primaryAction,
    this.secondaryAction,
  });

  Map<String, dynamic> toJson() => {
        'headline': headline,
        'body': body,
        'topicLabel': topicLabel,
        'intentId': intentId,
        'metrics': metrics.map((m) => m.toJson()).toList(growable: false),
        'tips': tips,
        'followUps': followUps,
        if (primaryAction != null) 'primaryAction': primaryAction!.toJson(),
        if (secondaryAction != null)
          'secondaryAction': secondaryAction!.toJson(),
      };

  factory TempoCoachReply.fromJson(Map<String, dynamic> json) {
    final rawMetrics = json['metrics'] as List<dynamic>? ?? const [];
    final rawTips = json['tips'] as List<dynamic>? ?? const [];
    final rawFollowUps = json['followUps'] as List<dynamic>? ?? const [];
    final rawPrimary = json['primaryAction'] as Map<String, dynamic>?;
    final rawSecondary = json['secondaryAction'] as Map<String, dynamic>?;
    return TempoCoachReply(
      headline: (json['headline'] as String?) ?? 'Tempo Coach',
      body: (json['body'] as String?) ?? '',
      topicLabel: (json['topicLabel'] as String?) ?? 'Coach',
      intentId: (json['intentId'] as String?) ?? 'general',
      metrics: rawMetrics
          .whereType<Map<String, dynamic>>()
          .map(CoachMetricChip.fromJson)
          .toList(growable: false),
      tips: rawTips.map((e) => e.toString()).toList(growable: false),
      followUps: rawFollowUps.map((e) => e.toString()).toList(growable: false),
      primaryAction:
          rawPrimary != null ? CoachActionCta.fromJson(rawPrimary) : null,
      secondaryAction:
          rawSecondary != null ? CoachActionCta.fromJson(rawSecondary) : null,
    );
  }
}

/// Lightweight mutable conversation memory carried across turns in Ask Tempo
/// so follow-up questions ("why?", "another meal?", "easier workout") stay
/// grounded in what was just discussed.
class CoachConversationContext {
  String? lastIntentId;
  MuscleGroup? lastMuscle;
  final Set<String> suggestedWorkoutIds = <String>{};
  final Set<String> suggestedFoodIds = <String>{};
  int turnCount = 0;

  void reset() {
    lastIntentId = null;
    lastMuscle = null;
    suggestedWorkoutIds.clear();
    suggestedFoodIds.clear();
    turnCount = 0;
  }

  void recordReply(TempoCoachReply reply, {MuscleGroup? muscle}) {
    turnCount++;
    lastIntentId = reply.intentId;
    if (muscle != null) {
      lastMuscle = muscle;
    }
    final wId = reply.primaryAction?.workout?.id;
    if (wId != null && wId.isNotEmpty) {
      suggestedWorkoutIds.add(wId);
    }
  }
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
  static final NumberFormat _intFmt = NumberFormat('#,###');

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
        .where(
            (w) => !w.isCheated && !w.completedAt.toLocal().isBefore(cutoff3d))
        .length;

    return TempoCoachSnapshot(
      profileId: profileId,
      profileName: (profile?.displayName.trim().isNotEmpty ?? false)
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
            ? '${_intFmt.format(calRemaining)} kcal and ${math.max(0, s.remainingProteinG)}g protein left today.'
            : '${_intFmt.format(calRemaining.abs())} kcal above your daily target.';

    final body = readiness < 62
        ? 'Your body readiness is at $readiness% with fatigued muscle groups still recovering. Prioritize light movement, hydration, or a rest day. $nutritionLine'
        : 'Overall muscle readiness is $readiness%, with ${topGroup.label} fresh and ready to work. $nutritionLine';

    return TempoCoachReply(
      headline: '$greeting, ${s.profileName}',
      body: body,
      topicLabel: 'Overview',
      intentId: 'welcome',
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
      followUps: const [
        'How am I doing today?',
        'What should I train today?',
        'What should I eat for protein?',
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
    TempoCoachSnapshot s, {
    CoachConversationContext? context,
  }) {
    final reply = switch (preset) {
      CoachPromptPreset.trainToday => _buildTrainTodayReply(s, context: context),
      CoachPromptPreset.muscleRecovery => _buildRecoveryReply(s),
      CoachPromptPreset.nutritionCheck => _buildNutritionReply(s),
      CoachPromptPreset.weeklyProgress => _buildProgressReply(s),
      CoachPromptPreset.restDayCheck => _buildRestDayReply(s),
    };
    context?.recordReply(reply);
    return reply;
  }

  static TempoCoachReply answerQuery(
    String rawQuery,
    TempoCoachSnapshot s, {
    CoachConversationContext? context,
  }) {
    final q = rawQuery.trim().toLowerCase();
    if (q.isEmpty) return buildWelcomeBrief(s);

    // 0. Multi-turn conversational follow-ups ("why?", "another meal?", "easier?")
    if (context != null && context.lastIntentId != null) {
      final followUp = _tryHandleFollowUp(q, s, context);
      if (followUp != null) {
        context.recordReply(followUp);
        return followUp;
      }
    }

    // 1. Specific muscle group inspection (unless asking about all/which muscles)
    final specificMuscle = _detectMuscleInQuery(q);
    if (specificMuscle != null &&
        !q.contains('all muscle') &&
        !q.contains('which muscle')) {
      final reply = _buildSingleMuscleReply(specificMuscle, s);
      context?.recordReply(reply, muscle: specificMuscle);
      return reply;
    }

    // 2. Weighted intent scoring across all domains (supports English + Taglish)
    final scores = <String, int>{
      'rest_day': _scoreTerms(q, const {
        'rest day': 5,
        'take a rest': 5,
        'pahinga': 4,
        'skip gym': 4,
        'deload': 4,
        'overtrain': 4,
        'sore': 3,
        'tired': 3,
        'pagod': 3,
        'fatigu': 3,
        'break today': 3,
      }),
      'fasting': _scoreTerms(q, const {
        'fasting': 5,
        '16:8': 5,
        '18:6': 5,
        'eating window': 5,
        'break my fast': 5,
        'fast': 3,
      }),
      'goal_strategy': _scoreTerms(q, const {
        'lose weight': 5,
        'lose fat': 5,
        'fat loss': 5,
        'calorie deficit': 5,
        'gain muscle': 5,
        'build muscle': 5,
        'lean bulk': 5,
        'how to cut': 5,
        'how to bulk': 5,
        'cut': 3,
        'bulk': 3,
        'bawas timbang': 5,
        'dagdag muscle': 5,
        'protein target': 4,
        'protein per kg': 4,
      }),
      'food_picks': _scoreTerms(q, const {
        'what to eat': 5,
        'what should i eat': 5,
        'meal idea': 5,
        'food suggestion': 5,
        'high protein': 4,
        'post workout': 4,
        'post-workout': 4,
        'breakfast': 4,
        'lunch': 4,
        'dinner': 4,
        'snack': 4,
        'merienda': 4,
        'ulam': 4,
        'kain': 4,
        'hungry': 4,
        'gutom': 4,
        'filipino': 3,
        'protein': 2,
        'eat': 2,
        'meal': 2,
        'food': 2,
        'chicken': 2,
        'rice': 2,
        'kanin': 2,
      }),
      'nutrition': _scoreTerms(q, const {
        'nutrition': 5,
        'macro': 5,
        'calorie': 4,
        'kcal': 4,
        'carb': 3,
        'fat': 2,
        'diet': 3,
        'remaining': 2,
      }),
      'recovery': _scoreTerms(q, const {
        'which muscle': 5,
        'all muscle': 5,
        'recovery': 4,
        'recover': 4,
        'readiness': 4,
        'fresh': 3,
        'muscle': 2,
        'ready': 2,
      }),
      'progress': _scoreTerms(q, const {
        'progress': 5,
        'strength score': 5,
        'volume': 4,
        'tonnage': 4,
        'strength': 4,
        'strongest': 4,
        'pr': 3,
        'record': 3,
        'streak': 4,
        'this week': 4,
        'week': 2,
        'score': 2,
        'lift': 3,
        'improv': 3,
        'lakas': 3,
      }),
      'sleep': _scoreTerms(q, const {
        'sleep': 5,
        'tulog': 5,
        'nap': 4,
        'insomnia': 4,
        'bedtime': 4,
        'hours of rest': 4,
      }),
      'hydration': _scoreTerms(q, const {
        'water': 5,
        'tubig': 5,
        'hydrat': 5,
        'drink': 3,
        'thirst': 3,
        'inom': 3,
      }),
      'weight': _scoreTerms(q, const {
        'weight': 5,
        'timbang': 5,
        'bmi': 5,
        'scale': 3,
        'body mass': 4,
      }),
      'daily_summary': _scoreTerms(q, const {
        'how am i doing': 6,
        'daily summary': 6,
        'daily check': 5,
        'check my stats': 5,
        'my stats': 4,
        'overview': 4,
        'status today': 5,
        'summary': 3,
      }),
      'train_today': _scoreTerms(q, const {
        'what should i train': 6,
        'train today': 6,
        'workout': 4,
        'train': 3,
        'exercise': 3,
        'ehersisyo': 4,
        'session': 3,
        'routine': 3,
        'gym': 3,
        'plan': 2,
        'quick': 2,
        'short': 2,
      }),
    };

    String bestIntent = '';
    int bestScore = 0;
    for (final entry in scores.entries) {
      if (entry.value > bestScore) {
        bestScore = entry.value;
        bestIntent = entry.key;
      }
    }

    if (bestScore > 0) {
      final reply = switch (bestIntent) {
        'rest_day' => _buildRestDayReply(s),
        'fasting' => _buildFastingReply(s),
        'goal_strategy' => _buildGoalStrategyReply(q, s),
        'food_picks' => _buildFoodSuggestionReply(
            s,
            mealSlotHint: _detectMealSlotHint(q),
            calorieCapHint: _extractNumberBeforeUnit(q, ['kcal', 'cal']),
            context: context,
          ),
        'nutrition' => _buildNutritionReply(s),
        'recovery' => _buildRecoveryReply(s),
        'progress' => _buildProgressReply(s),
        'sleep' => _buildSleepReply(s),
        'hydration' => _buildHydrationReply(s),
        'weight' => _buildWeightReply(s),
        'daily_summary' => _buildDailySummaryReply(s),
        'train_today' => _buildTrainTodayReply(
            s,
            preferEasyOverride: _matchesAny(q, ['easy', 'light', 'beginner', 'gentle']),
            preferHardOverride: _matchesAny(q, ['hard', 'intense', 'heavy', 'challenge']),
            maxMinutesHint: _extractNumberBeforeUnit(q, ['min', 'minute']),
            context: context,
          ),
        _ => _buildFallbackReply(s),
      };
      context?.recordReply(reply);
      return reply;
    }

    final fallback = _buildFallbackReply(s);
    context?.recordReply(fallback);
    return fallback;
  }

  static TempoCoachReply? _tryHandleFollowUp(
    String q,
    TempoCoachSnapshot s,
    CoachConversationContext ctx,
  ) {
    final asksAnother = _matchesAny(q, [
      'another',
      'other option',
      'other meal',
      'different',
      'something else',
      'more option',
      'what else',
      'iba naman',
    ]);
    final asksEasier = _matchesAny(q, ['easier', 'lighter', 'shorter', 'less intense']);
    final asksHarder = _matchesAny(q, ['harder', 'heavier', 'more intense', 'tougher']);
    final asksWhy = q == 'why' ||
        q == 'why?' ||
        _matchesAny(q, ['why is that', 'explain', 'how come', 'bakit']);

    if (asksWhy) {
      return _buildWhyExplanationReply(s, ctx);
    }

    if ((asksAnother || asksEasier || asksHarder) &&
        (ctx.lastIntentId == 'train_today' ||
            ctx.lastIntentId == 'single_muscle')) {
      return _buildTrainTodayReply(
        s,
        preferEasyOverride: asksEasier,
        preferHardOverride: asksHarder,
        forceAlternative: asksAnother,
        focusOverride: ctx.lastMuscle,
        context: ctx,
      );
    }

    if (asksAnother &&
        (ctx.lastIntentId == 'food_picks' || ctx.lastIntentId == 'nutrition')) {
      return _buildFoodSuggestionReply(
        s,
        excludePreviouslySuggested: true,
        context: ctx,
      );
    }

    return null;
  }

  static TempoCoachReply _buildWhyExplanationReply(
    TempoCoachSnapshot s,
    CoachConversationContext ctx,
  ) {
    final readiness = s.recovery.overallReadinessPercent;
    final fatigued = s.recovery.fatiguedGroups;
    final focus = ctx.lastMuscle ?? _pickBestTrainingFocus(s.recovery);
    final st = s.recovery.statusOf(focus);

    if (ctx.lastIntentId == 'nutrition' ||
        ctx.lastIntentId == 'food_picks' ||
        ctx.lastIntentId == 'goal_strategy') {
      return TempoCoachReply(
        headline: 'How Your Nutrition Target Works',
        body:
            'Your daily target is ${_intFmt.format(s.nutritionTargets.calories)} kcal and ${s.nutritionTargets.proteinG}g protein based on your profile and current body stats. Today you have logged ${_intFmt.format(s.todayNutrition.calories)} kcal and ${s.todayNutrition.proteinG.round()}g protein so far.',
        topicLabel: 'Nutrition',
        intentId: 'nutrition',
        metrics: [
          CoachMetricChip(
            label: 'Remaining',
            value: '${_intFmt.format(math.max(0, s.remainingCalories))} kcal',
            tone: CoachMetricTone.accent,
          ),
          CoachMetricChip(
            label: 'Protein Left',
            value: '${math.max(0, s.remainingProteinG)}g',
            tone: CoachMetricTone.info,
          ),
        ],
        tips: const [
          'Protein drives muscle repair and keeps hunger steady throughout the day',
          'Logging each meal right after eating keeps your daily score accurate',
        ],
        followUps: const [
          'Give me other meal options',
          'How do I cut cleanly?',
        ],
        primaryAction: const CoachActionCta(
          label: 'Log a Meal',
          kind: CoachActionKind.logMeal,
        ),
      );
    }

    return TempoCoachReply(
      headline: 'Why ${focus.label} Was Picked',
      body:
          '${focus.label} is at ${st.recoveryPercent}% recovery with ${st.setsLast7Days} sets in the last 7 days, while your overall readiness is $readiness%.${fatigued.isNotEmpty ? ' Avoiding ${fatigued.take(2).map((m) => m.label).join(' and ')} protects your recovery window.' : ''}',
      topicLabel: 'Recovery',
      intentId: 'recovery',
      metrics: [
        CoachMetricChip(
          label: focus.label,
          value: '${st.recoveryPercent}%',
          tone: CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Readiness',
          value: '$readiness%',
          tone: readiness >= 80
              ? CoachMetricTone.positive
              : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: 'Last 72h',
          value: '${s.workoutsLast3Days} sessions',
          tone: CoachMetricTone.neutral,
        ),
      ],
      tips: const [
        'Tempo balances weekly set volume with muscle recovery windows (36 to 72h)',
        'Training fresher muscles lets you lift heavier with lower injury risk',
      ],
      followUps: const [
        'Give me an easier workout',
        'Which muscles are recovered?',
      ],
      primaryAction: const CoachActionCta(
        label: 'Open 3D Recovery Map',
        kind: CoachActionKind.openProgress,
      ),
    );
  }

  static TempoCoachReply _buildDailySummaryReply(TempoCoachSnapshot s) {
    final readiness = s.recovery.overallReadinessPercent;
    final waterPct =
        ((s.todayWaterMl / math.max(1, s.waterGoalMl)) * 100).round();
    final stepPct = ((s.todaySteps / math.max(1, s.stepsGoal)) * 100).round();
    final remPro = math.max(0, s.remainingProteinG);

    final priorities = <String>[];
    if (readiness >= 75) {
      final focus = _pickBestTrainingFocus(s.recovery);
      priorities.add('Train ${focus.label} while readiness is strong at $readiness%');
    } else {
      priorities.add('Keep effort light today while readiness rebounds from $readiness%');
    }
    if (remPro > 20) {
      priorities.add('Add ${remPro}g protein across your remaining meals');
    }
    if (waterPct < 70) {
      priorities.add(
        'Drink ${_intFmt.format(math.max(0, s.waterGoalMl - s.todayWaterMl))} ml more water to hit your hydration goal',
      );
    }
    if (stepPct < 60) {
      priorities.add(
        'Get a brisk walk in to close your ${_intFmt.format(s.stepsGoal)} step target',
      );
    }

    return TempoCoachReply(
      headline: 'Today\'s Check-In',
      body:
          'Readiness is $readiness%, you have logged ${_intFmt.format(s.todayNutrition.calories)} of ${_intFmt.format(s.nutritionTargets.calories)} kcal, ${_intFmt.format(s.todaySteps)} steps ($stepPct%), and ${_intFmt.format(s.todayWaterMl)} ml of water ($waterPct%).',
      topicLabel: 'Overview',
      intentId: 'daily_summary',
      metrics: [
        CoachMetricChip(
          label: 'Readiness',
          value: '$readiness%',
          tone: readiness >= 80
              ? CoachMetricTone.positive
              : CoachMetricTone.warning,
        ),
        CoachMetricChip(
          label: 'Calories',
          value: '${_intFmt.format(s.todayNutrition.calories)} kcal',
          tone: CoachMetricTone.accent,
        ),
        CoachMetricChip(
          label: 'Water',
          value: '$waterPct%',
          tone: waterPct >= 80 ? CoachMetricTone.positive : CoachMetricTone.info,
        ),
      ],
      tips: priorities.take(3).toList(growable: false),
      followUps: const [
        'What should I train today?',
        'What should I eat for protein?',
        'How is my progress this week?',
      ],
      primaryAction: const CoachActionCta(
        label: 'Log a Meal',
        kind: CoachActionKind.logMeal,
      ),
      secondaryAction: const CoachActionCta(
        label: 'Open Progress',
        kind: CoachActionKind.openProgress,
      ),
    );
  }

  static TempoCoachReply _buildGoalStrategyReply(
    String q,
    TempoCoachSnapshot s,
  ) {
    final isBulk = _matchesAny(q, ['bulk', 'gain muscle', 'build muscle', 'dagdag']);
    final isCut = _matchesAny(q, ['cut', 'lose weight', 'lose fat', 'fat loss', 'deficit', 'bawas']);
    final w = s.weightKg > 30 ? s.weightKg : 65.0;
    final maintenance = (w * 31.0).round();

    if (isBulk && !isCut) {
      final targetCal = (maintenance * 1.12).round();
      final targetPro = (w * 2.0).round();
      return TempoCoachReply(
        headline: 'Lean Muscle Gain Plan',
        body:
            'At ${WeightUnitHelper.format(w, s.weightUnit, decimals: 1)}, a clean surplus of ${_intFmt.format(targetCal)} kcal with ${targetPro}g protein daily builds muscle while limiting extra fat.',
        topicLabel: 'Body & Goals',
        intentId: 'goal_strategy',
        metrics: [
          CoachMetricChip(
            label: 'Target',
            value: '${_intFmt.format(targetCal)} kcal',
            tone: CoachMetricTone.accent,
          ),
          CoachMetricChip(
            label: 'Protein',
            value: '${targetPro}g / day',
            tone: CoachMetricTone.positive,
          ),
          CoachMetricChip(
            label: 'Today',
            value: '${_intFmt.format(s.todayNutrition.calories)} kcal',
            tone: CoachMetricTone.info,
          ),
        ],
        tips: const [
          'Aim for 3 to 5 progressive strength sessions per week',
          'Add 2.5% weight or 1 extra rep when you hit your top rep target',
          'Prioritize 7.5+ hours of sleep so training volume converts into growth',
        ],
        followUps: const [
          'What should I eat for protein?',
          'What should I train today?',
        ],
        primaryAction: const CoachActionCta(
          label: 'Open Nutrition',
          kind: CoachActionKind.openNutrition,
        ),
      );
    }

    final targetCal = (maintenance * 0.84).round();
    final targetPro = (w * 2.1).round();
    return TempoCoachReply(
      headline: 'Sustainable Fat-Loss Plan',
      body:
          'At ${WeightUnitHelper.format(w, s.weightUnit, decimals: 1)}, aiming near ${_intFmt.format(targetCal)} kcal and ${targetPro}g protein daily creates a steady deficit while preserving lean strength.',
      topicLabel: 'Body & Goals',
      intentId: 'goal_strategy',
      metrics: [
        CoachMetricChip(
          label: 'Cut Target',
          value: '${_intFmt.format(targetCal)} kcal',
          tone: CoachMetricTone.accent,
        ),
        CoachMetricChip(
          label: 'Protein',
          value: '${targetPro}g / day',
          tone: CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Steps Goal',
          value: _intFmt.format(s.stepsGoal),
          tone: CoachMetricTone.info,
        ),
      ],
      tips: const [
        'Keep protein high (2.0 to 2.2g per kg) to protect muscle while cutting',
        'Hit daily steps consistently instead of relying only on hard cardio',
        'Use lean Filipino staples like Grilled Tilapia, Chicken Tinola, and Boiled Eggs',
      ],
      followUps: const [
        'What should I eat for protein?',
        'Check my nutrition',
      ],
      primaryAction: const CoachActionCta(
        label: 'Open Nutrition',
        kind: CoachActionKind.openNutrition,
      ),
      secondaryAction: const CoachActionCta(
        label: 'Log a Meal',
        kind: CoachActionKind.logMeal,
      ),
    );
  }

  static TempoCoachReply _buildFallbackReply(TempoCoachSnapshot s) {
    final topGroup = _pickBestTrainingFocus(s.recovery);
    return TempoCoachReply(
      headline: 'Offline Coach Summary',
      body:
          'I read your local Tempo training, recovery, and nutrition data right on your device. Right now your readiness is ${s.recovery.overallReadinessPercent}% (${topGroup.label} is freshest), and you have logged ${_intFmt.format(s.todayNutrition.calories)} kcal today.',
      topicLabel: 'Overview',
      intentId: 'fallback',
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
          value: '${_intFmt.format(s.todayNutrition.calories)} kcal',
          tone: CoachMetricTone.info,
        ),
      ],
      tips: const [
        'Ask "What should I train today?" for a recovery-matched workout',
        'Ask "What should I eat for protein?" for local meal picks',
        'Ask about any muscle group like Chest, Back, or Legs',
      ],
      followUps: const [
        'How am I doing today?',
        'What should I train today?',
        'Check my nutrition',
      ],
      primaryAction: const CoachActionCta(
        label: 'Browse Workouts',
        kind: CoachActionKind.openWorkoutsTab,
      ),
    );
  }

  static TempoCoachReply _buildTrainTodayReply(
    TempoCoachSnapshot s, {
    bool preferEasyOverride = false,
    bool preferHardOverride = false,
    bool forceAlternative = false,
    int? maxMinutesHint,
    MuscleGroup? focusOverride,
    CoachConversationContext? context,
  }) {
    final readiness = s.recovery.overallReadinessPercent;
    final fatigued = s.recovery.fatiguedGroups;

    if (readiness < 55 &&
        fatigued.length >= 4 &&
        !preferHardOverride &&
        !forceAlternative) {
      return TempoCoachReply(
        headline: 'Active Recovery Recommended',
        body:
            'Your overall readiness is $readiness% with ${fatigued.length} muscle groups still fatigued (${fatigued.take(3).map((m) => m.label).join(', ')}). A light walk, stretching, or core mobility session will protect your strength gains today.',
        topicLabel: 'Recovery',
        intentId: 'train_today',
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
            value: _intFmt.format(s.todaySteps),
            tone: CoachMetricTone.info,
          ),
        ],
        tips: [
          'Aim for ${_intFmt.format(s.waterGoalMl)} ml of water to speed up muscle repair',
          'Hit at least ${s.nutritionTargets.proteinG}g protein even on lighter days',
        ],
        followUps: const [
          'Should I take a rest day?',
          'Which muscles are recovered?',
        ],
        primaryAction: const CoachActionCta(
          label: 'Check Recovery Map',
          kind: CoachActionKind.openProgress,
        ),
      );
    }

    final focus = focusOverride ?? _pickBestTrainingFocus(s.recovery);
    final status = s.recovery.statusOf(focus);
    final preferEasy =
        preferEasyOverride || (!preferHardOverride && (readiness < 74 || s.totalWorkouts < 3));
    final workout = _findWorkoutForGroup(
      focus,
      preferEasy: preferEasy,
      preferModerate: !preferEasy && !preferHardOverride && s.totalWorkouts < 12,
      preferHard: preferHardOverride,
      maxMinutes: maxMinutesHint,
      excludeIds: forceAlternative ? (context?.suggestedWorkoutIds ?? const {}) : const {},
    );

    final avoidText = fatigued.isEmpty
        ? 'All major muscle groups are cleared for normal intensity.'
        : 'Give ${fatigued.take(2).map((m) => m.label).join(' and ')} more time to recover before loading them heavy again.';

    return TempoCoachReply(
      headline: forceAlternative && workout != null
          ? 'Try ${workout.title}'
          : 'Train ${focus.label} Today',
      body:
          '${focus.label} is at ${status.recoveryPercent}% recovery with ${status.setsLast7Days} sets logged over the last 7 days. ${workout != null ? '${workout.title} (${workout.duration}, ${workout.level}) matches your readiness well.' : 'A focused ${focus.label} session fits your current recovery.'} $avoidText',
      topicLabel: 'Training',
      intentId: 'train_today',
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
      followUps: const [
        'Give me another workout',
        'Give me an easier one',
        'Why this muscle group?',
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
      topicLabel: 'Recovery',
      intentId: 'recovery',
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
      tips: const [
        'Large groups (Legs, Back, Chest) need 48 to 72 hours after heavy sets',
        'Smaller groups (Core, Calves, Arms) bounce back in 36 to 48 hours',
      ],
      followUps: [
        'What should I train today?',
        'Should I take a rest day?',
        'How is my ${bestGroup.label.toLowerCase()}?',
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
      topicLabel: 'Recovery',
      intentId: 'single_muscle',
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
      followUps: const [
        'Which muscles are recovered?',
        'What should I train today?',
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
        ? 'You have not logged any meals yet today. Your daily target is ${_intFmt.format(t.calories)} kcal with ${t.proteinG}g protein.'
        : remCal >= 0
            ? 'You have logged ${_intFmt.format(nut.calories)} of ${_intFmt.format(t.calories)} kcal across $entryCount ${entryCount == 1 ? 'entry' : 'entries'}. You still have ${_intFmt.format(remCal)} kcal and ${math.max(0, remPro)}g protein left.'
            : 'You are ${_intFmt.format(remCal.abs())} kcal over your ${_intFmt.format(t.calories)} kcal target today, with ${nut.proteinG.round()}g of ${t.proteinG}g protein logged.';

    final picks = _pickOfflineFoodsForTarget(
      remainingCalories: remCal > 100 ? remCal : 450,
      remainingProteinG: remPro > 10 ? remPro : 25,
    );

    return TempoCoachReply(
      headline: entryCount == 0
          ? 'Start Today\'s Nutrition Log'
          : 'Nutrition Score ${nut.nutritionScore}/100',
      body: statusLine,
      topicLabel: 'Nutrition',
      intentId: 'nutrition',
      metrics: [
        CoachMetricChip(
          label: 'Calories',
          value: '${_intFmt.format(nut.calories)}/${_intFmt.format(t.calories)}',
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
      followUps: const [
        'What should I eat for protein?',
        'How do I cut cleanly?',
        'Check my water intake',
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

  static TempoCoachReply _buildFoodSuggestionReply(
    TempoCoachSnapshot s, {
    String? mealSlotHint,
    int? calorieCapHint,
    bool excludePreviouslySuggested = false,
    CoachConversationContext? context,
  }) {
    final remCal = calorieCapHint ?? s.remainingCalories;
    final remPro = s.remainingProteinG;
    final excludeIds = excludePreviouslySuggested
        ? (context?.suggestedFoodIds ?? const <String>{})
        : const <String>{};

    final picks = _pickOfflineFoodsForTarget(
      remainingCalories: remCal > 120 ? remCal : 420,
      remainingProteinG: remPro > 10 ? remPro : 28,
      mealSlotHint: mealSlotHint,
      excludeIds: excludeIds,
    );

    final chosen = picks.take(3).toList(growable: false);
    if (context != null) {
      for (final f in chosen) {
        context.suggestedFoodIds.add(f.id);
      }
    }

    final slotPrefix = mealSlotHint != null ? '$mealSlotHint ' : '';
    final lead = remPro > 15
        ? 'You need ${remPro}g more protein${remCal > 0 ? ' within ${_intFmt.format(remCal)} kcal' : ''} to stay on target today. Here are high-protein ${slotPrefix.toLowerCase()}picks from Tempo\'s offline catalog:'
        : 'Your protein intake (${s.todayNutrition.proteinG.round()}g of ${s.nutritionTargets.proteinG}g) is in strong shape. Balanced ${slotPrefix.toLowerCase()}options if you need another meal:';

    return TempoCoachReply(
      headline: mealSlotHint != null
          ? '$mealSlotHint Meal Picks'
          : (remPro > 15
              ? 'Smart Picks for ${remPro}g Protein'
              : 'Balanced Meal Ideas'),
      body: lead,
      topicLabel: 'Meal Picks',
      intentId: 'food_picks',
      metrics: [
        CoachMetricChip(
          label: 'Protein Left',
          value: '${math.max(0, remPro)}g',
          tone: remPro > 20 ? CoachMetricTone.info : CoachMetricTone.positive,
        ),
        CoachMetricChip(
          label: 'Calories Left',
          value: '${_intFmt.format(math.max(0, remCal))} kcal',
          tone: CoachMetricTone.accent,
        ),
      ],
      tips: [
        for (final food in chosen)
          '${food.name} (${food.servingLabel}): ${food.calories} kcal, ${food.proteinG.round()}g P, ${food.carbsG.round()}g C, ${food.fatG.round()}g F',
      ],
      followUps: const [
        'Give me other meal options',
        'Check my nutrition',
        'How is my water intake?',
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
        topicLabel: 'Fasting',
        intentId: 'fasting',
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
        followUps: const [
          'What should I eat to break my fast?',
          'Check my water intake',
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
      topicLabel: 'Fasting',
      intentId: 'fasting',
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
      followUps: const [
        'Check my nutrition',
        'How am I doing today?',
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
      topicLabel: 'Progress',
      intentId: 'progress',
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
      followUps: const [
        'What should I train today?',
        'Which muscles are recovered?',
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

    final needsRest = readiness < 65 ||
        fatiguedCount >= 4 ||
        (s.workoutsLast3Days >= 3 && lowSleep);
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
      reasons.add(
          '$fatiguedCount muscle group${fatiguedCount == 1 ? ' is' : 's are'} fatigued');
    }
    if (s.workoutsLast3Days > 0) {
      reasons.add(
          '${s.workoutsLast3Days} workout${s.workoutsLast3Days == 1 ? '' : 's'} logged in the last 72h');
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
      topicLabel: 'Recovery',
      intentId: 'rest_day',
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
      followUps: const [
        'How is my sleep?',
        'Check my nutrition',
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
        topicLabel: 'Rest & Sleep',
        intentId: 'sleep',
        metrics: [
          CoachMetricChip(
            label: 'Target',
            value: '7.5 to 8.5h',
            tone: CoachMetricTone.info,
          ),
        ],
        followUps: [
          'Should I take a rest day?',
          'How am I doing today?',
        ],
      );
    }

    final good = avg >= 7.0;
    return TempoCoachReply(
      headline: '${avg.toStringAsFixed(1)}h Average Sleep',
      body: good
          ? 'Your recent sleep average supports solid recovery and hormone balance for strength gains.'
          : 'Averaging under 7 hours slows muscle repair and lowers training output. Aim for 30 to 45 minutes earlier lights-out tonight.',
      topicLabel: 'Rest & Sleep',
      intentId: 'sleep',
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
      followUps: const [
        'Should I take a rest day?',
        'What should I train today?',
      ],
    );
  }

  static TempoCoachReply _buildHydrationReply(TempoCoachSnapshot s) {
    final pct = ((s.todayWaterMl / math.max(1, s.waterGoalMl)) * 100).round();
    final rem = math.max(0, s.waterGoalMl - s.todayWaterMl);
    return TempoCoachReply(
      headline: pct >= 100
          ? 'Hydration Goal Hit'
          : '${_intFmt.format(rem)} ml Remaining',
      body: pct >= 100
          ? 'You have logged ${_intFmt.format(s.todayWaterMl)} ml today, meeting your ${_intFmt.format(s.waterGoalMl)} ml daily water target.'
          : 'You are at ${_intFmt.format(s.todayWaterMl)} of ${_intFmt.format(s.waterGoalMl)} ml ($pct%). Staying hydrated keeps workout performance and recovery sharp.',
      topicLabel: 'Hydration',
      intentId: 'hydration',
      metrics: [
        CoachMetricChip(
          label: 'Today',
          value: '${_intFmt.format(s.todayWaterMl)} ml',
          tone: pct >= 100 ? CoachMetricTone.positive : CoachMetricTone.info,
        ),
        CoachMetricChip(
          label: 'Goal',
          value: '${_intFmt.format(s.waterGoalMl)} ml',
          tone: CoachMetricTone.neutral,
        ),
      ],
      followUps: const [
        'How am I doing today?',
        'Check my nutrition',
      ],
    );
  }

  static TempoCoachReply _buildWeightReply(TempoCoachSnapshot s) {
    if (s.weightKg <= 0) {
      return const TempoCoachReply(
        headline: 'Add Your Weight',
        body:
            'Log your weight in Summary so Tempo can calibrate your daily calories, protein targets, and BMI accurately.',
        topicLabel: 'Body & Goals',
        intentId: 'weight',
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
          'Your current BMI is ${s.bmi > 0 ? s.bmi.toStringAsFixed(1) : '--'} ($bmiZone). Your nutrition targets are calibrated to ${_intFmt.format(s.nutritionTargets.calories)} kcal and ${s.nutritionTargets.proteinG}g protein daily.',
      topicLabel: 'Body & Goals',
      intentId: 'weight',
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
      followUps: const [
        'How do I lose fat cleanly?',
        'How do I build muscle?',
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
    bool preferHard = false,
    int? maxMinutes,
    Set<String> excludeIds = const {},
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

    var matches = exerciseWorkouts
        .where((w) => targetFocuses.contains(w.bodyFocus.toLowerCase().trim()))
        .toList();
    if (matches.isEmpty) {
      matches = List<Workout>.from(exerciseWorkouts);
    }
    if (matches.isEmpty) return null;

    if (excludeIds.isNotEmpty) {
      final filtered =
          matches.where((w) => !excludeIds.contains(w.id)).toList();
      if (filtered.isNotEmpty) {
        matches = filtered;
      }
    }

    if (maxMinutes != null && maxMinutes > 0) {
      final shortMatches = matches.where((w) {
        final mins = _parseMinutes(w.duration);
        return mins > 0 && mins <= maxMinutes + 5;
      }).toList();
      if (shortMatches.isNotEmpty) {
        matches = shortMatches;
      }
    }

    final preferredLevel =
        preferEasy ? 'easy' : (preferHard ? 'hard' : (preferModerate ? 'medium' : 'hard'));
    for (final w in matches) {
      if (w.level.toLowerCase() == preferredLevel) return w;
    }
    return matches.first;
  }

  static List<OfflineFoodItem> _pickOfflineFoodsForTarget({
    required int remainingCalories,
    required int remainingProteinG,
    String? mealSlotHint,
    Set<String> excludeIds = const {},
  }) {
    final maxCal = math.max(220, remainingCalories + 80);
    var candidates = OfflineFoodCatalog.items
        .where((item) => item.proteinG >= 10.0 && item.calories <= maxCal)
        .toList();
    if (candidates.isEmpty) {
      candidates = OfflineFoodCatalog.items
          .where((item) => item.proteinG >= 8.0)
          .toList();
    }
    if (excludeIds.isNotEmpty) {
      final fresh =
          candidates.where((item) => !excludeIds.contains(item.id)).toList();
      if (fresh.length >= 2) {
        candidates = fresh;
      }
    }

    final slotLower = mealSlotHint?.toLowerCase();
    candidates.sort((a, b) {
      final aDensity = a.proteinG / math.max(80, a.calories);
      final bDensity = b.proteinG / math.max(80, b.calories);
      double slotBonus(OfflineFoodItem item) {
        if (slotLower == null) return 0.0;
        final text = '${item.name} ${item.keywords.join(' ')}'.toLowerCase();
        if (slotLower == 'breakfast' &&
            (text.contains('breakfast') ||
                text.contains('egg') ||
                text.contains('oat') ||
                text.contains('silog') ||
                text.contains('taho'))) {
          return 12.0;
        }
        if (slotLower == 'snack' &&
            (item.category == 'Snacks' ||
                text.contains('snack') ||
                text.contains('shake') ||
                text.contains('yogurt'))) {
          return 12.0;
        }
        if (slotLower == 'post-workout' &&
            (text.contains('post workout') || item.proteinG >= 24)) {
          return 12.0;
        }
        if ((slotLower == 'lunch' || slotLower == 'dinner') &&
            (item.isPhilippineStaple || item.category == 'Protein')) {
          return 8.0;
        }
        return 0.0;
      }

      final aScore = aDensity * 100 +
          (a.proteinG >= remainingProteinG * 0.4 ? 4.0 : 0.0) +
          (a.isPhilippineStaple ? 1.5 : 0.0) +
          slotBonus(a);
      final bScore = bDensity * 100 +
          (b.proteinG >= remainingProteinG * 0.4 ? 4.0 : 0.0) +
          (b.isPhilippineStaple ? 1.5 : 0.0) +
          slotBonus(b);
      return bScore.compareTo(aScore);
    });
    return candidates;
  }

  static String? _detectMealSlotHint(String q) {
    if (q.contains('breakfast') || q.contains('almusal')) return 'Breakfast';
    if (q.contains('lunch') || q.contains('tanghalian')) return 'Lunch';
    if (q.contains('dinner') || q.contains('hapunan')) return 'Dinner';
    if (q.contains('post-workout') || q.contains('post workout')) {
      return 'Post-Workout';
    }
    if (q.contains('snack') || q.contains('merienda')) return 'Snack';
    return null;
  }

  static int? _extractNumberBeforeUnit(String q, List<String> units) {
    for (final unit in units) {
      final match = RegExp('(\\d+)\\s*$unit').firstMatch(q);
      if (match != null) {
        return int.tryParse(match.group(1)!);
      }
    }
    return null;
  }

  static int _parseMinutes(String duration) {
    final match = RegExp(r'(\d+)').firstMatch(duration);
    return match != null ? (int.tryParse(match.group(1)!) ?? 0) : 0;
  }

  static int _scoreTerms(String q, Map<String, int> weightedTerms) {
    int score = 0;
    for (final entry in weightedTerms.entries) {
      if (q.contains(entry.key)) {
        score += entry.value;
      }
    }
    return score;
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
