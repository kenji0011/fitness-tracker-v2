import 'dart:math' as math;

import '../models/local_profile.dart';
import 'progress_tracking_service.dart';
import 'workout_guide_service.dart';
import 'workout_history_service.dart';

/// Major anatomical muscle groups tracked by Tempo's interactive body map
/// and recovery engine.
enum MuscleGroup {
  chest,
  shoulders,
  biceps,
  triceps,
  forearms,
  abs,
  quads,
  back,
  glutes,
  hamstrings,
  calves;

  String get label => switch (this) {
        MuscleGroup.chest => 'Chest',
        MuscleGroup.shoulders => 'Shoulders',
        MuscleGroup.biceps => 'Biceps',
        MuscleGroup.triceps => 'Triceps',
        MuscleGroup.forearms => 'Forearms',
        MuscleGroup.abs => 'Core & Abs',
        MuscleGroup.quads => 'Quads',
        MuscleGroup.back => 'Back',
        MuscleGroup.glutes => 'Glutes',
        MuscleGroup.hamstrings => 'Hamstrings',
        MuscleGroup.calves => 'Calves',
      };

  /// Standard recovery window in hours for a full working session.
  double get recoveryWindowHours => switch (this) {
        MuscleGroup.abs || MuscleGroup.calves || MuscleGroup.forearms => 36.0,
        MuscleGroup.biceps ||
        MuscleGroup.triceps ||
        MuscleGroup.shoulders =>
          48.0,
        MuscleGroup.chest || MuscleGroup.back => 60.0,
        MuscleGroup.quads || MuscleGroup.hamstrings || MuscleGroup.glutes => 72.0,
      };
}

class ExerciseMuscleProfile {
  final List<MuscleGroup> primary;
  final List<MuscleGroup> secondary;

  const ExerciseMuscleProfile({
    required this.primary,
    this.secondary = const [],
  });
}

class MuscleRecoveryStatus {
  final MuscleGroup group;

  /// 0 (heavily fatigued) .. 100 (fully recovered / fresh).
  final int recoveryPercent;

  /// 0.0 (fresh) .. 1.0 (heavily fatigued), used for body-map heat intensity.
  final double fatigueIntensity;
  final DateTime? lastTrainedAt;
  final int setsLast7Days;

  const MuscleRecoveryStatus({
    required this.group,
    required this.recoveryPercent,
    required this.fatigueIntensity,
    required this.lastTrainedAt,
    required this.setsLast7Days,
  });

  String get statusLabel {
    if (lastTrainedAt == null || recoveryPercent >= 85) return 'Recovered';
    if (recoveryPercent >= 50) return 'Recovering';
    return 'Fatigued';
  }
}

class MuscleRecoveryReport {
  final Map<MuscleGroup, MuscleRecoveryStatus> byGroup;
  final List<MuscleGroup> freshestGroups;
  final List<MuscleGroup> fatiguedGroups;
  final int overallReadinessPercent;

  const MuscleRecoveryReport({
    required this.byGroup,
    required this.freshestGroups,
    required this.fatiguedGroups,
    required this.overallReadinessPercent,
  });

  MuscleRecoveryStatus statusOf(MuscleGroup group) =>
      byGroup[group] ??
      MuscleRecoveryStatus(
        group: group,
        recoveryPercent: 100,
        fatigueIntensity: 0.0,
        lastTrainedAt: null,
        setsLast7Days: 0,
      );
}

class SessionLoadPoint {
  final String label;
  final double loadKg;
  final DateTime date;

  const SessionLoadPoint({
    required this.label,
    required this.loadKg,
    required this.date,
  });
}

class StrengthAnalyticsSnapshot {
  final double weeklyVolumeKg;
  final double previousWeekVolumeKg;
  final int weeklySessionCount;

  /// 7-day daily tonnage ordered Mon..Sun (or trailing 7 days ending today).
  final List<double> dailyVolumeKg;
  final List<String> dailyLabels;

  /// Recent session loads (up to 7 points) for the Training Load spline chart.
  final List<SessionLoadPoint> trainingLoadPoints;

  /// Unified 0..100 strength score based on estimated 1RMs and consistency.
  final int strengthScore;
  final double bestEstimated1RmKg;

  const StrengthAnalyticsSnapshot({
    required this.weeklyVolumeKg,
    required this.previousWeekVolumeKg,
    required this.weeklySessionCount,
    required this.dailyVolumeKg,
    required this.dailyLabels,
    required this.trainingLoadPoints,
    required this.strengthScore,
    required this.bestEstimated1RmKg,
  });

  double get weekDeltaKg => weeklyVolumeKg - previousWeekVolumeKg;
}

enum PersonalRecordKind { weight, estimated1Rm, volume }

class PersonalRecordResult {
  final PersonalRecordKind kind;
  final String label;
  final double improvementValue;

  const PersonalRecordResult({
    required this.kind,
    required this.label,
    required this.improvementValue,
  });
}

/// Offline-first anatomy, muscle recovery, training volume, strength score,
/// and automatic Personal Record (PR) analytics engine.
class MuscleRecoveryService {
  MuscleRecoveryService._();

  /// Epley estimated 1-Rep Max formula.
  static double estimate1Rm(double weightKg, int reps) {
    if (weightKg <= 0 || reps <= 0) return 0.0;
    if (reps == 1) return weightKg;
    return weightKg * (1.0 + (reps.clamp(1, 30) / 30.0));
  }

  /// Resolves primary & secondary muscles targeted by an exercise name and
  /// optional workout body focus. Prefers the curated 302-exercise
  /// `workout-guide` catalog before falling back to keyword heuristics.
  static ExerciseMuscleProfile musclesForExercise(
    String exerciseName, {
    String? bodyFocus,
  }) {
    final guide = WorkoutGuideService.matchByName(exerciseName);
    if (guide != null) {
      return WorkoutGuideService.muscleProfileForEntry(guide);
    }

    final n = exerciseName.toLowerCase().trim();
    final f = (bodyFocus ?? '').toLowerCase().trim();

    // Chest compounds & isolations
    if (n.contains('bench') ||
        n.contains('chest press') ||
        n.contains('push-up') ||
        n.contains('push up') ||
        n.contains('pushup') ||
        n.contains('dip')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.chest],
        secondary: [MuscleGroup.shoulders, MuscleGroup.triceps],
      );
    }
    if (n.contains('fly') ||
        n.contains('crossover') ||
        n.contains('pec') ||
        n.contains('chest')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.chest],
        secondary: [MuscleGroup.shoulders],
      );
    }

    // Back & posterior chain
    if (n.contains('deadlift') || n.contains('rdl')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.back, MuscleGroup.hamstrings, MuscleGroup.glutes],
        secondary: [MuscleGroup.forearms, MuscleGroup.abs],
      );
    }
    if (n.contains('pull-up') ||
        n.contains('pull up') ||
        n.contains('pullup') ||
        n.contains('chin-up') ||
        n.contains('pulldown') ||
        n.contains('lat') ||
        n.contains('row')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.back],
        secondary: [MuscleGroup.biceps, MuscleGroup.forearms, MuscleGroup.shoulders],
      );
    }
    if (n.contains('shrug') || n.contains('back extension') || n.contains('superman')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.back],
        secondary: [MuscleGroup.shoulders, MuscleGroup.glutes],
      );
    }

    // Shoulders
    if (n.contains('overhead') ||
        n.contains('shoulder press') ||
        n.contains('military') ||
        n.contains('arnold') ||
        n.contains('lateral raise') ||
        n.contains('front raise') ||
        n.contains('rear delt') ||
        n.contains('face pull') ||
        n.contains('shoulder') ||
        n.contains('delt')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.shoulders],
        secondary: [MuscleGroup.triceps, MuscleGroup.back],
      );
    }

    // Arms (Biceps / Triceps / Forearms)
    if (n.contains('bicep') ||
        n.contains('hammer curl') ||
        n.contains('preacher') ||
        n.contains('concentration curl') ||
        (n.contains('curl') && !n.contains('leg') && !n.contains('hamstring'))) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.biceps],
        secondary: [MuscleGroup.forearms],
      );
    }
    if (n.contains('tricep') ||
        n.contains('pushdown') ||
        n.contains('skull') ||
        n.contains('kickback') ||
        n.contains('close-grip') ||
        n.contains('overhead extension')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.triceps],
        secondary: [MuscleGroup.shoulders],
      );
    }
    if (n.contains('wrist') || n.contains('forearm') || n.contains('farmer')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.forearms],
        secondary: [MuscleGroup.biceps],
      );
    }

    // Legs (Quads / Hamstrings / Glutes / Calves)
    if (n.contains('squat') ||
        n.contains('leg press') ||
        n.contains('lunge') ||
        n.contains('split squat') ||
        n.contains('step-up') ||
        n.contains('leg extension') ||
        n.contains('wall sit')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.quads, MuscleGroup.glutes],
        secondary: [MuscleGroup.hamstrings, MuscleGroup.abs],
      );
    }
    if (n.contains('leg curl') || n.contains('hamstring') || n.contains('good morning')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.hamstrings],
        secondary: [MuscleGroup.glutes, MuscleGroup.calves],
      );
    }
    if (n.contains('hip thrust') || n.contains('glute') || n.contains('bridge')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.glutes],
        secondary: [MuscleGroup.hamstrings, MuscleGroup.abs],
      );
    }
    if (n.contains('calf') || n.contains('calves')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.calves],
        secondary: [MuscleGroup.hamstrings],
      );
    }

    // Core & Abs
    if (n.contains('plank') ||
        n.contains('crunch') ||
        n.contains('sit-up') ||
        n.contains('sit up') ||
        n.contains('leg raise') ||
        n.contains('russian twist') ||
        n.contains('mountain climber') ||
        n.contains('ab') ||
        n.contains('core') ||
        n.contains('hollow') ||
        n.contains('bicycle')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.abs],
        secondary: [MuscleGroup.shoulders],
      );
    }

    // Cardio / Full-body conditioning
    if (n.contains('burpee') ||
        n.contains('jumping jack') ||
        n.contains('high knee') ||
        n.contains('sprint') ||
        n.contains('jump rope') ||
        n.contains('box jump')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.quads, MuscleGroup.calves],
        secondary: [MuscleGroup.abs, MuscleGroup.shoulders],
      );
    }

    // Fallback from workout bodyFocus
    if (f.contains('chest')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.chest],
        secondary: [MuscleGroup.shoulders, MuscleGroup.triceps],
      );
    }
    if (f.contains('back')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.back],
        secondary: [MuscleGroup.biceps],
      );
    }
    if (f.contains('shoulder')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.shoulders],
        secondary: [MuscleGroup.triceps],
      );
    }
    if (f.contains('arm')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.biceps, MuscleGroup.triceps],
        secondary: [MuscleGroup.forearms],
      );
    }
    if (f.contains('leg') || f.contains('lower')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.quads, MuscleGroup.glutes, MuscleGroup.hamstrings],
        secondary: [MuscleGroup.calves],
      );
    }
    if (f.contains('abs') || f.contains('core')) {
      return const ExerciseMuscleProfile(
        primary: [MuscleGroup.abs],
      );
    }

    return const ExerciseMuscleProfile(
      primary: [MuscleGroup.chest, MuscleGroup.quads],
      secondary: [MuscleGroup.abs, MuscleGroup.back],
    );
  }

  /// Computes per-muscle recovery percentages from logged exercise records and
  /// completed workouts over the last 7 days.
  static MuscleRecoveryReport computeRecovery({
    required List<ExerciseRecord> records,
    required List<WorkoutHistory> workouts,
    DateTime? nowOverride,
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final fatigueMap = <MuscleGroup, double>{
      for (final m in MuscleGroup.values) m: 0.0,
    };
    final lastTrained = <MuscleGroup, DateTime?>{
      for (final m in MuscleGroup.values) m: null,
    };
    final sets7d = <MuscleGroup, int>{
      for (final m in MuscleGroup.values) m: 0,
    };

    void applyLoad({
      required MuscleGroup group,
      required double rawDose,
      required DateTime when,
      required int setsContribution,
    }) {
      final ageHours = now.difference(when).inMinutes / 60.0;
      if (ageHours < -1 || ageHours > 168) return; // Ignore > 7 days old

      sets7d[group] = (sets7d[group] ?? 0) + setsContribution;
      final prev = lastTrained[group];
      if (prev == null || when.isAfter(prev)) {
        lastTrained[group] = when;
      }

      // Exponential recovery decay across the muscle's recovery window
      final safeAge = math.max(0.0, ageHours);
      final decay = math.exp(-safeAge / (group.recoveryWindowHours * 0.52));
      fatigueMap[group] = ((fatigueMap[group] ?? 0.0) + rawDose * decay)
          .clamp(0.0, 1.0);
    }

    for (final rec in records) {
      final dt = rec.timestamp?.toLocal();
      if (dt == null) continue;
      final profile = musclesForExercise(
        rec.exerciseName,
        bodyFocus: rec.bodyFocus,
      );
      final sets = rec.setsPerformed.clamp(1, 20);
      final primaryDose = (0.22 + sets * 0.14).clamp(0.25, 0.88);
      for (final m in profile.primary) {
        applyLoad(
          group: m,
          rawDose: primaryDose,
          when: dt,
          setsContribution: sets,
        );
      }
      for (final m in profile.secondary) {
        applyLoad(
          group: m,
          rawDose: primaryDose * 0.45,
          when: dt,
          setsContribution: math.max(1, (sets / 2).round()),
        );
      }
    }

    for (final w in workouts) {
      if (w.isCheated) continue;
      final dt = w.completedAt.toLocal();
      final profile = musclesForExercise(
        w.workout.title,
        bodyFocus: w.workout.bodyFocus,
      );
      final durMin = (w.actualDuration / 60.0).clamp(5.0, 90.0);
      final dose = (0.35 + (durMin / 60.0) * 0.45).clamp(0.35, 0.85);
      for (final m in profile.primary) {
        applyLoad(
          group: m,
          rawDose: dose,
          when: dt,
          setsContribution: 3,
        );
      }
      for (final m in profile.secondary) {
        applyLoad(
          group: m,
          rawDose: dose * 0.42,
          when: dt,
          setsContribution: 1,
        );
      }
    }

    final byGroup = <MuscleGroup, MuscleRecoveryStatus>{};
    int readinessSum = 0;
    for (final m in MuscleGroup.values) {
      final fatigue = (fatigueMap[m] ?? 0.0).clamp(0.0, 1.0);
      final recoveryPct = ((1.0 - fatigue) * 100.0).round().clamp(0, 100);
      readinessSum += recoveryPct;
      byGroup[m] = MuscleRecoveryStatus(
        group: m,
        recoveryPercent: recoveryPct,
        fatigueIntensity: fatigue,
        lastTrainedAt: lastTrained[m],
        setsLast7Days: sets7d[m] ?? 0,
      );
    }

    final sorted = byGroup.values.toList()
      ..sort((a, b) => a.recoveryPercent.compareTo(b.recoveryPercent));
    final fatigued = sorted
        .where((s) => s.recoveryPercent < 80)
        .map((s) => s.group)
        .toList();
    final freshest = sorted.reversed
        .where((s) => s.recoveryPercent >= 85)
        .map((s) => s.group)
        .toList();

    return MuscleRecoveryReport(
      byGroup: byGroup,
      freshestGroups: freshest,
      fatiguedGroups: fatigued,
      overallReadinessPercent:
          (readinessSum / MuscleGroup.values.length).round().clamp(0, 100),
    );
  }

  /// Computes weekly volume (`kg`), 7-day pixel-matrix bar series, per-session
  /// training load curve, and unified 0..100 Strength Score.
  static StrengthAnalyticsSnapshot computeStrengthAnalytics({
    required List<ExerciseRecord> records,
    required List<WorkoutHistory> workouts,
    DateTime? nowOverride,
  }) {
    final now = (nowOverride ?? DateTime.now()).toLocal();
    final todayStart = DateTime(now.year, now.month, now.day);
    final weekStart = todayStart.subtract(const Duration(days: 6));
    final prevWeekStart = todayStart.subtract(const Duration(days: 13));

    const weekdayLetters = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    final dailyVol = List<double>.filled(7, 0.0);
    final dailyLabels = List<String>.generate(7, (i) {
      final day = weekStart.add(Duration(days: i));
      return weekdayLetters[(day.weekday - 1).clamp(0, 6)];
    });

    double weeklyVolume = 0.0;
    double prevWeekVolume = 0.0;
    double best1Rm = 0.0;
    final top1RmByExercise = <String, double>{};

    // Group volume by date key for session training load curve
    final volumeByDay = <DateTime, double>{};

    for (final rec in records) {
      final effWeight = rec.weightUsed > 0 ? rec.weightUsed : 12.0;
      final vol = effWeight *
          rec.repsPerformed.clamp(1, 200) *
          rec.setsPerformed.clamp(1, 50);

      if (rec.weightUsed > 0) {
        final e1rm = estimate1Rm(rec.weightUsed, rec.repsPerformed);
        if (e1rm > best1Rm) best1Rm = e1rm;
        final key = rec.exerciseName.toLowerCase().trim();
        final prevBest = top1RmByExercise[key] ?? 0.0;
        if (e1rm > prevBest) top1RmByExercise[key] = e1rm;
      }

      final dt = rec.timestamp?.toLocal();
      if (dt == null) continue;
      final dayOnly = DateTime(dt.year, dt.month, dt.day);
      volumeByDay[dayOnly] = (volumeByDay[dayOnly] ?? 0.0) + vol;

      if (!dayOnly.isBefore(weekStart) && !dayOnly.isAfter(todayStart)) {
        final idx = dayOnly.difference(weekStart).inDays.clamp(0, 6);
        dailyVol[idx] += vol;
        weeklyVolume += vol;
      } else if (!dayOnly.isBefore(prevWeekStart) && dayOnly.isBefore(weekStart)) {
        prevWeekVolume += vol;
      }
    }

    int weeklySessions = 0;
    for (final w in workouts) {
      if (w.isCheated) continue;
      final dt = w.completedAt.toLocal();
      final dayOnly = DateTime(dt.year, dt.month, dt.day);

      // Add modest bodyweight/cardio load credit for completed sessions that
      // had no manual barbell logs so the charts stay informative for everyone.
      if (!volumeByDay.containsKey(dayOnly)) {
        final durMin = (w.actualDuration / 60.0).clamp(5.0, 90.0);
        final inferredLoad = (durMin * 36.0).clamp(180.0, 2400.0);
        volumeByDay[dayOnly] = inferredLoad;
        if (!dayOnly.isBefore(weekStart) && !dayOnly.isAfter(todayStart)) {
          final idx = dayOnly.difference(weekStart).inDays.clamp(0, 6);
          dailyVol[idx] += inferredLoad;
          weeklyVolume += inferredLoad;
        } else if (!dayOnly.isBefore(prevWeekStart) &&
            dayOnly.isBefore(weekStart)) {
          prevWeekVolume += inferredLoad;
        }
      }

      if (!dayOnly.isBefore(weekStart) && !dayOnly.isAfter(todayStart)) {
        weeklySessions++;
      }
    }

    // Build up to 7 chronological session load points
    final sortedDays = volumeByDay.keys.toList()..sort();
    final recentDays = sortedDays.length > 7
        ? sortedDays.sublist(sortedDays.length - 7)
        : sortedDays;
    final loadPoints = List<SessionLoadPoint>.generate(recentDays.length, (i) {
      final d = recentDays[i];
      return SessionLoadPoint(
        label: 'S${i + 1}',
        loadKg: volumeByDay[d] ?? 0.0,
        date: d,
      );
    });

    // Unified Strength Score (0..100): combines best tracked lift strength,
    // variety of exercises tracked, and weekly training volume/consistency.
    int score = 0;
    if (records.isNotEmpty || workouts.any((w) => !w.isCheated)) {
      final liftAvg = top1RmByExercise.isEmpty
          ? 0.0
          : top1RmByExercise.values.reduce((a, b) => a + b) /
              top1RmByExercise.length;
      final strengthPart = ((liftAvg / 100.0) * 52.0).clamp(0.0, 52.0);
      final varietyPart =
          ((top1RmByExercise.length / 6.0) * 20.0).clamp(0.0, 20.0);
      final consistencyPart =
          ((weeklySessions / 4.0) * 18.0).clamp(0.0, 18.0);
      final volumePart =
          ((weeklyVolume / 8000.0) * 10.0).clamp(0.0, 10.0);
      score = (10 + strengthPart + varietyPart + consistencyPart + volumePart)
          .round()
          .clamp(12, 99);
    }

    return StrengthAnalyticsSnapshot(
      weeklyVolumeKg: weeklyVolume,
      previousWeekVolumeKg: prevWeekVolume,
      weeklySessionCount: weeklySessions,
      dailyVolumeKg: dailyVol,
      dailyLabels: dailyLabels,
      trainingLoadPoints: loadPoints,
      strengthScore: score,
      bestEstimated1RmKg: best1Rm,
    );
  }

  /// Evaluates whether a newly logged set achieves a Personal Record compared
  /// against prior records for the same exercise.
  static PersonalRecordResult? evaluatePersonalRecord({
    required List<LocalExerciseRecord> priorRecords,
    required double newWeightKg,
    required int newSets,
    required int newReps,
  }) {
    if (priorRecords.isEmpty) return null;

    double maxPrevWeight = 0.0;
    double maxPrev1Rm = 0.0;
    double maxPrevVol = 0.0;

    for (final r in priorRecords) {
      if (r.weightUsed > maxPrevWeight) maxPrevWeight = r.weightUsed;
      final e1rm = estimate1Rm(r.weightUsed, r.repsPerformed);
      if (e1rm > maxPrev1Rm) maxPrev1Rm = e1rm;
      final effW = r.weightUsed > 0 ? r.weightUsed : 1.0;
      final vol = effW * r.setsPerformed * r.repsPerformed;
      if (vol > maxPrevVol) maxPrevVol = vol;
    }

    if (newWeightKg > 0 && maxPrevWeight > 0 && newWeightKg > maxPrevWeight + 0.05) {
      return PersonalRecordResult(
        kind: PersonalRecordKind.weight,
        label: 'New Weight PR',
        improvementValue: newWeightKg - maxPrevWeight,
      );
    }

    final new1Rm = estimate1Rm(newWeightKg, newReps);
    if (newWeightKg > 0 && maxPrev1Rm > 0 && new1Rm > maxPrev1Rm + 0.25) {
      return PersonalRecordResult(
        kind: PersonalRecordKind.estimated1Rm,
        label: 'New 1RM PR',
        improvementValue: new1Rm - maxPrev1Rm,
      );
    }

    final effNewW = newWeightKg > 0 ? newWeightKg : 1.0;
    final newVol = effNewW * newSets * newReps;
    if (maxPrevVol > 0 && newVol > maxPrevVol + 0.5) {
      return PersonalRecordResult(
        kind: PersonalRecordKind.volume,
        label: 'New Volume PR',
        improvementValue: newVol - maxPrevVol,
      );
    }

    return null;
  }
}
