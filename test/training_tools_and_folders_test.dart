import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/models/workout_model.dart';
import 'package:tempo_fitness/screens/custom_workout_builder_screen.dart';
import 'package:tempo_fitness/screens/workout_screen.dart';
import 'package:tempo_fitness/services/active_profile_provider.dart';
import 'package:tempo_fitness/services/tempo_rust_db.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';

void main() {
  group('Custom Routine Folders & WorkoutScreen', () {
    test('persists custom routine folders per profile', () async {
      SharedPreferences.setMockInitialValues({});
      final db = TempoRustDb.instance;
      await db.init();
      final profile = await db.createProfile(
        displayName: 'FolderTester',
        pin: '1234',
        heightCm: 175,
        weightKg: 72,
      );

      final customRoutines = [
        Workout(
          id: 'c_push',
          title: 'Push A',
          duration: '20 min',
          exercises: '1 exercises',
          level: 'Custom',
          bodyFocus: 'Chest',
          videoAsset: '',
          thumbnailAsset: 'assets/defaultVid.jpg',
          journeyName: 'Custom',
          folder: 'Push / Pull / Legs',
          exerciseList: [
            Exercise(
              name: 'Barbell Bench Press',
              baseCaloriesPerMinute: 7,
              duration: 45,
              description: 'Chest compound.',
            ),
          ],
        ),
        Workout(
          id: 'c_upper',
          title: 'Upper Power',
          duration: '25 min',
          exercises: '1 exercises',
          level: 'Custom',
          bodyFocus: 'Back',
          videoAsset: '',
          thumbnailAsset: 'assets/defaultVid.jpg',
          journeyName: 'Custom',
          folder: 'Upper / Lower',
          exerciseList: [
            Exercise(
              name: 'Pull-Ups',
              baseCaloriesPerMinute: 8,
              duration: 45,
              description: 'Back compound.',
            ),
          ],
        ),
      ];

      await CustomWorkoutsStore.save(profile.id, customRoutines);
      final loaded = await CustomWorkoutsStore.load(profile.id);
      expect(loaded.length, equals(2));
      expect(loaded[0].folder, equals('Push / Pull / Legs'));
      expect(loaded[1].folder, equals('Upper / Lower'));
      expect(
        CustomWorkoutsStore.collectFolders(loaded),
        equals(['Push / Pull / Legs', 'Upper / Lower']),
      );

      await db.deleteProfile(profile.id);
    });

    testWidgets(
      'WorkoutScreen omits Training Tools and groups custom routines by folder',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2400);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final db = TempoRustDb.instance;
        await db.init();
        final profile = await db.createProfile(
          displayName: 'FolderUIUser',
          pin: '1234',
          heightCm: 174,
          weightKg: 70,
        );

        await CustomWorkoutsStore.save(profile.id, [
          Workout(
            id: 'custom_ppl_1',
            title: 'Push Strength',
            duration: '20 min',
            exercises: '1 exercises',
            level: 'Custom',
            bodyFocus: 'Chest',
            videoAsset: '',
            thumbnailAsset: 'assets/defaultVid.jpg',
            journeyName: 'Custom',
            folder: 'Push / Pull / Legs',
            exerciseList: [
              Exercise(
                name: 'Barbell Bench Press',
                baseCaloriesPerMinute: 7,
                duration: 45,
                description: 'Chest press.',
              ),
            ],
          ),
        ]);

        final activeProfileProvider = ActiveProfileProvider();
        await activeProfileProvider.initialize();
        await activeProfileProvider.switchProfileWithPin(profile.id, '1234');
        final themeProvider = ThemeProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: themeProvider),
              ChangeNotifierProvider.value(value: activeProfileProvider),
            ],
            child: const MaterialApp(home: WorkoutScreen()),
          ),
        );

        await tester.pumpAndSettle();

        // Training Tools pill is removed from Workout
        expect(find.text('Training Tools'), findsNothing);

        // Switch to Custom tab and verify folder chip + routine
        await tester.tap(find.text('Custom'));
        await tester.pumpAndSettle();

        expect(find.text('Push / Pull / Legs'), findsAtLeastNWidgets(1));
        expect(find.text('Push Strength'), findsOneWidget);

        await db.deleteProfile(profile.id);
      },
    );
  });
}
