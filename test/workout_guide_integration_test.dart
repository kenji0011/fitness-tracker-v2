import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/models/workout_guide_entry.dart';
import 'package:tempo_fitness/models/workout_model.dart';
import 'package:tempo_fitness/screens/about_app_screen.dart';
import 'package:tempo_fitness/screens/custom_workout_builder_screen.dart';
import 'package:tempo_fitness/services/active_profile_provider.dart';
import 'package:tempo_fitness/services/muscle_recovery_service.dart';
import 'package:tempo_fitness/services/tempo_rust_db.dart';
import 'package:tempo_fitness/services/workout_guide_service.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/quick_set_log_sheet.dart';
import 'package:tempo_fitness/widgets/workout_guide_pose_player.dart';

void main() {
  group('WorkoutGuideService catalog, search & muscle mapping', () {
    test('bundles all 302 exercises and all 906 lossless WebP frames on disk', () {
      final all = WorkoutGuideService.all;
      expect(all.length, equals(302));

      final slugs = <String>{};
      for (final entry in all) {
        expect(slugs.add(entry.slug), isTrue, reason: 'Duplicate slug ${entry.slug}');
        for (final idx in const [1, 2, 3]) {
          final path = entry.frameAssetPath(idx);
          expect(
            File(path).existsSync(),
            isTrue,
            reason: 'Missing bundled frame asset: $path',
          );
        }
      }
      expect(File('assets/workout_guide/manifest.json').existsSync(), isTrue);
      expect(File('assets/workout_guide/ATTRIBUTION.md').existsSync(), isTrue);
      expect(File('assets/workout_guide/LICENSE-ASSETS').existsSync(), isTrue);
    });

    test('matches legacy Tempo exercise names via aliases & plural normalization', () {
      expect(WorkoutGuideService.matchByName('Barbell Bench Press')?.slug, 'bench-press');
      expect(WorkoutGuideService.matchByName('Incline Dumbbell Bench Press')?.slug, 'incline-dumbbell-press');
      expect(WorkoutGuideService.matchByName("Farmer's Walk")?.slug, 'farmer-carry');
      expect(WorkoutGuideService.matchByName('Dumbbell Flyes')?.slug, 'dumbbell-fly');
      expect(WorkoutGuideService.matchByName('Cable Crossover')?.slug, 'cable-fly');
      expect(WorkoutGuideService.matchByName('Single-Arm Dumbbell Rows')?.slug, 'one-arm-dumbbell-row');
      expect(WorkoutGuideService.matchByName('Push-ups')?.slug, 'push-up');
      expect(WorkoutGuideService.matchByName('Lat Pulldowns')?.slug, 'lat-pulldown');
    });

    test('supports multi-token search, equipment, and stretch filtering', () {
      final dbChest = WorkoutGuideService.search(
        query: 'dumbbell chest',
      );
      expect(dbChest, isNotEmpty);
      expect(
        dbChest.every(
          (e) =>
              e.equipment.toLowerCase() == 'dumbbell' ||
              e.name.toLowerCase().contains('dumbbell'),
        ),
        isTrue,
      );

      final stretches = WorkoutGuideService.search(isStretch: true);
      expect(stretches.length, equals(14));

      final kb = WorkoutGuideService.search(equipment: 'Kettlebell');
      expect(kb, isNotEmpty);
      expect(kb.every((e) => e.equipment == 'Kettlebell'), isTrue);
    });

    test('resolves adaptive ExerciseType and accurate MuscleRecoveryService profiles', () {
      final plank = WorkoutGuideService.getBySlugOrId('plank')!.toExercise();
      expect(plank.resolvedExerciseType, WorkoutGuideExerciseType.duration);
      expect(plank.isTimedExercise, isTrue);
      expect(plank.requiresWeightInput, isFalse);

      final assistedPullUp =
          WorkoutGuideService.getBySlugOrId('assisted-pull-up')!.toExercise();
      expect(
        assistedPullUp.resolvedExerciseType,
        WorkoutGuideExerciseType.assistedBodyweight,
      );
      expect(assistedPullUp.isAssistedWeight, isTrue);
      expect(assistedPullUp.requiresWeightInput, isTrue);

      final pushUp = WorkoutGuideService.getBySlugOrId('push-up')!.toExercise();
      expect(pushUp.resolvedExerciseType, WorkoutGuideExerciseType.bodyweightReps);
      expect(pushUp.requiresWeightInput, isFalse);

      final nordic = MuscleRecoveryService.musclesForExercise('Nordic Hamstring Curl');
      expect(nordic.primary, contains(MuscleGroup.hamstrings));
      expect(nordic.secondary, contains(MuscleGroup.glutes));
    });
  });

  group('WorkoutGuide UI widgets (Light, Dark & Reduced Motion)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('WorkoutGuidePosePlayer cycles frames, toggles pause, and respects reduced motion', (tester) async {
      final entry = WorkoutGuideService.getBySlugOrId('bench-press')!;
      final themeProvider = ThemeProvider(autoLoad: false);

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: WorkoutGuidePosePlayer(entry: entry),
              ),
            ),
          ),
        ),
      );

      expect(find.text('2/3'), findsOneWidget);
      expect(find.text('Pause'), findsOneWidget);

      // Advances ping-pong frame sequence on timer tick
      await tester.pump(const Duration(milliseconds: 700));
      await tester.pump();
      expect(find.text('3/3'), findsOneWidget);

      // Pause freezes playback
      await tester.tap(find.text('Pause'));
      await tester.pump();
      expect(find.text('Play'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump();
      expect(find.text('3/3'), findsOneWidget);

      // Dark Mode renders cleanly
      await themeProvider.toggleTheme(true);
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Reduced motion keeps static frame and exposes manual Step control
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: MaterialApp(
              home: Scaffold(
                body: Center(
                  child: WorkoutGuidePosePlayer(entry: entry),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.text('Step'), findsOneWidget);
      expect(find.text('2/3'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 1400));
      await tester.pump();
      expect(find.text('2/3'), findsOneWidget);

      // Manual tap on Step advances under reduced motion
      await tester.tap(find.text('Step'));
      await tester.pump();
      expect(find.text('3/3'), findsOneWidget);
    });

    testWidgets('CustomWorkoutBuilderScreen filters 302+ catalog & toggles inline pose preview', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);

      final db = TempoRustDb.instance;
      await db.init();
      final profile = await db.createProfile(
        displayName: 'GuideTester',
        pin: '1234',
        heightCm: 175,
        weightKg: 70,
      );
      final activeProfile = ActiveProfileProvider();
      await activeProfile.initialize();
      await activeProfile.switchProfileWithPin(profile.id, '1234');
      final themeProvider = ThemeProvider(autoLoad: false);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider.value(value: activeProfile),
          ],
          child: const MaterialApp(home: CustomWorkoutBuilderScreen()),
        ),
      );
      await tester.pumpAndSettle();

      // Search for a Workout Guide-only exercise not in legacy exercise_data2.dart
      await tester.enterText(
        find.byKey(const ValueKey('builder_exercise_search')),
        'Nordic Hamstring',
      );
      await tester.pumpAndSettle();
      expect(find.text('Nordic Hamstring Curl'), findsOneWidget);

      // Tap inline preview button without navigating away
      await tester.tap(find.byTooltip('Preview form').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      expect(find.byType(WorkoutGuidePosePlayer), findsOneWidget);

      // Close inline preview before disposing
      await tester.tap(find.byTooltip('Hide form preview').first);
      await tester.pumpAndSettle();
      expect(find.byType(WorkoutGuidePosePlayer), findsNothing);

      await db.deleteProfile(profile.id);
    });

    testWidgets('QuickSetLogSheet adapts labels for timed and assisted exercises', (tester) async {
      final db = TempoRustDb.instance;
      await db.init();
      final profile = await db.createProfile(
        displayName: 'TypeTester',
        pin: '1234',
        heightCm: 175,
        weightKg: 70,
      );
      final activeProfile = ActiveProfileProvider();
      await activeProfile.initialize();
      await activeProfile.switchProfileWithPin(profile.id, '1234');
      final themeProvider = ThemeProvider(autoLoad: false);

      final plank = WorkoutGuideService.getBySlugOrId('plank')!.toExercise();
      final workout = Workout(
        id: 'w_core',
        title: 'Core',
        duration: '10 min',
        exercises: '1 exercises',
        level: 'Custom',
        bodyFocus: 'Core',
        videoAsset: '',
        thumbnailAsset: '',
        exerciseList: [plank],
      );

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider.value(value: activeProfile),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showQuickSetLogSheet(
                    context: ctx,
                    exercise: plank,
                    workout: workout,
                  ),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Duration'), findsOneWidget);
      expect(find.text('60s'), findsOneWidget);
      expect(find.text('Weight'), findsNothing);

      await db.deleteProfile(profile.id);
    });

    testWidgets('AboutAppScreen displays CC BY-SA 4.0 attribution for Bryl Lim & Everkinetic', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.5;
      addTearDown(tester.view.reset);

      final themeProvider = ThemeProvider(autoLoad: false);
      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: const MaterialApp(home: AboutAppScreen()),
        ),
      );
      await tester.pumpAndSettle();

      await tester.drag(find.byType(CustomScrollView), const Offset(0, -600));
      await tester.pumpAndSettle();

      expect(find.text('Exercise Pose Illustrations'), findsOneWidget);
      expect(find.textContaining('Bryl Lim'), findsOneWidget);
      expect(find.textContaining('Everkinetic'), findsOneWidget);
      expect(find.textContaining('CC BY-SA 4.0'), findsOneWidget);
    });
  });
}
