import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/models/local_profile.dart';
import 'package:tempo_fitness/services/muscle_recovery_service.dart';
import 'package:tempo_fitness/services/progress_tracking_service.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/muscle_recovery_body_map.dart';
import 'package:tempo_fitness/widgets/strength_analytics_cards.dart';

void main() {
  group('MuscleRecoveryService analytics & PR engine', () {
    test('maps primary and secondary muscles accurately across major movements', () {
      final bench = MuscleRecoveryService.musclesForExercise(
        'Incline Dumbbell Bench Press',
      );
      expect(bench.primary, contains(MuscleGroup.chest));
      expect(bench.secondary, containsAll([MuscleGroup.shoulders, MuscleGroup.triceps]));

      final deadlift = MuscleRecoveryService.musclesForExercise('Barbell Deadlift');
      expect(deadlift.primary, containsAll([MuscleGroup.back, MuscleGroup.hamstrings, MuscleGroup.glutes]));

      final squat = MuscleRecoveryService.musclesForExercise('Goblet Squat');
      expect(squat.primary, containsAll([MuscleGroup.quads, MuscleGroup.glutes]));
    });

    test('computes realistic muscle recovery decay and fresher recommendations', () {
      final now = DateTime(2026, 12, 13, 14, 0);
      final report = MuscleRecoveryService.computeRecovery(
        nowOverride: now,
        workouts: const [],
        records: [
          ExerciseRecord(
            workoutId: 'w1',
            exerciseName: 'Incline Dumbbell Bench Press',
            weightUsed: 60,
            repsPerformed: 10,
            setsPerformed: 4,
            timestamp: now.subtract(const Duration(hours: 3)),
            bodyFocus: 'Chest',
          ),
          ExerciseRecord(
            workoutId: 'w2',
            exerciseName: 'Goblet Squat',
            weightUsed: 40,
            repsPerformed: 12,
            setsPerformed: 3,
            timestamp: now.subtract(const Duration(days: 5)),
            bodyFocus: 'Legs',
          ),
        ],
      );

      final chest = report.statusOf(MuscleGroup.chest);
      final quads = report.statusOf(MuscleGroup.quads);
      expect(chest.recoveryPercent, lessThan(50));
      expect(chest.statusLabel, equals('Fatigued'));
      expect(quads.recoveryPercent, greaterThanOrEqualTo(85));
      expect(quads.statusLabel, equals('Recovered'));
      expect(report.fatiguedGroups, contains(MuscleGroup.chest));
    });

    test('calculates weekly volume, training load points, and Strength Score', () {
      final now = DateTime(2026, 12, 13, 14, 0);
      final snap = MuscleRecoveryService.computeStrengthAnalytics(
        nowOverride: now,
        workouts: const [],
        records: [
          ExerciseRecord(
            workoutId: 'w1',
            exerciseName: 'Bench Press',
            weightUsed: 80,
            repsPerformed: 8,
            setsPerformed: 4,
            timestamp: now.subtract(const Duration(days: 1)),
            bodyFocus: 'Chest',
          ),
          ExerciseRecord(
            workoutId: 'w2',
            exerciseName: 'Barbell Row',
            weightUsed: 70,
            repsPerformed: 10,
            setsPerformed: 3,
            timestamp: now.subtract(const Duration(days: 3)),
            bodyFocus: 'Back',
          ),
        ],
      );

      // 80*8*4 (2560) + 70*10*3 (2100) = 4660 kg
      expect(snap.weeklyVolumeKg, closeTo(4660.0, 0.1));
      expect(snap.dailyVolumeKg.length, equals(7));
      expect(snap.trainingLoadPoints.length, equals(2));
      expect(snap.strengthScore, inInclusiveRange(20, 99));
      expect(snap.bestEstimated1RmKg, greaterThan(95.0));
    });

    test('detects Weight PR, 1RM PR, Volume PR, and ignores non-PRs', () {
      final prior = [
        LocalExerciseRecord(
          id: 1,
          profileId: 'p1',
          exerciseName: 'Bench Press',
          workoutId: 'w1',
          weightUsed: 60.0,
          repsPerformed: 8,
          setsPerformed: 3,
          recordedAt: DateTime(2026, 12, 10),
        ),
      ];

      final weightPr = MuscleRecoveryService.evaluatePersonalRecord(
        priorRecords: prior,
        newWeightKg: 65.0,
        newSets: 3,
        newReps: 8,
      );
      expect(weightPr?.kind, equals(PersonalRecordKind.weight));

      final rmPr = MuscleRecoveryService.evaluatePersonalRecord(
        priorRecords: prior,
        newWeightKg: 60.0,
        newSets: 3,
        newReps: 12,
      );
      expect(rmPr?.kind, equals(PersonalRecordKind.estimated1Rm));

      final volPr = MuscleRecoveryService.evaluatePersonalRecord(
        priorRecords: prior,
        newWeightKg: 55.0,
        newSets: 5,
        newReps: 8,
      );
      expect(volPr?.kind, equals(PersonalRecordKind.volume));

      final noPr = MuscleRecoveryService.evaluatePersonalRecord(
        priorRecords: prior,
        newWeightKg: 50.0,
        newSets: 3,
        newReps: 8,
      );
      expect(noPr, isNull);
    });
  });

  group('Phase 1 UI cards (Light & Dark Mode)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('MuscleRecoveryCard, WeeklyVolumeMatrixCard, and StrengthOverviewRow render cleanly', (tester) async {
      final now = DateTime(2026, 12, 13, 14, 0);
      final records = [
        ExerciseRecord(
          workoutId: 'w1',
          exerciseName: 'Incline Bench Press',
          weightUsed: 60,
          repsPerformed: 10,
          setsPerformed: 4,
          timestamp: now.subtract(const Duration(hours: 6)),
          bodyFocus: 'Chest',
        ),
      ];
      final report = MuscleRecoveryService.computeRecovery(
        records: records,
        workouts: const [],
        nowOverride: now,
      );
      final analytics = MuscleRecoveryService.computeStrengthAnalytics(
        records: records,
        workouts: const [],
        nowOverride: now,
      );
      final themeProvider = ThemeProvider(autoLoad: false);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: Consumer<ThemeProvider>(
            builder: (context, theme, _) => MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: theme.themeMode,
              home: Scaffold(
                body: SingleChildScrollView(
                  child: Column(
                    children: [
                      MuscleRecoveryCard(report: report),
                      WeeklyVolumeMatrixCard(analytics: analytics, weightUnit: 'kg'),
                      StrengthOverviewRow(analytics: analytics, weightUnit: 'kg'),
                      ExerciseMuscleFocusStrip(
                        profile: MuscleRecoveryService.musclesForExercise(
                          'Incline Dumbbell Bench Press',
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Readiness'), findsOneWidget);
      expect(find.text('Weekly Volume'), findsOneWidget);
      expect(find.text('Training Load'), findsOneWidget);
      expect(find.text('Strength Score'), findsOneWidget);
      expect(find.text('TARGET MUSCLES'), findsOneWidget);

      // Tap Glutes muscle button to orbit to posterior 3D view & zoom in cleanly
      await tester.ensureVisible(find.byKey(const ValueKey('muscle_btn_glutes')));
      await tester.tap(find.byKey(const ValueKey('muscle_btn_glutes')));
      await tester.pumpAndSettle();
      expect(find.text('Glutes'), findsAtLeastNWidgets(1));

      // Verify Dark Mode parity
      await themeProvider.toggleTheme(true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
