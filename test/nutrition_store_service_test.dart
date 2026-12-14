import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/data/offline_food_catalog.dart';
import 'package:tempo_fitness/screens/nutrition_detail_screen.dart';
import 'package:tempo_fitness/services/active_profile_provider.dart';
import 'package:tempo_fitness/services/nutrition_store_service.dart';
import 'package:tempo_fitness/services/tempo_rust_db.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('OfflineFoodCatalog & NutritionStoreService', () {
    test('searches Philippine FNRI staples and fitness foods offline', () {
      final adobo = OfflineFoodCatalog.search(query: 'adobo');
      expect(adobo.length, greaterThanOrEqualTo(2));
      expect(adobo.any((f) => f.name.contains('Chicken Adobo')), isTrue);

      final filipino = OfflineFoodCatalog.search(category: 'Filipino');
      expect(filipino.length, greaterThanOrEqualTo(18));
      expect(filipino.every((f) => f.isPhilippineStaple), isTrue);

      final kanin = OfflineFoodCatalog.search(query: 'kanin');
      expect(kanin.any((f) => f.id == 'ph_white_rice'), isTrue);

      final protein = OfflineFoodCatalog.search(category: 'Protein');
      expect(protein.any((f) => f.id == 'fit_chicken_breast'), isTrue);
    });

    test('computes daily macro totals and realistic 0-100 Nutrition Score', () {
      const targets = NutritionTargets(
        calories: 2000,
        proteinG: 140,
        carbsG: 220,
        fatG: 65,
      );

      final empty = NutritionStoreService.summarizeDay(
        dateKey: '2026-12-13',
        allEntries: const [],
        targets: targets,
      );
      expect(empty.nutritionScore, equals(0));
      expect(empty.scoreLabel, equals('No meals yet'));

      final entries = [
        NutritionEntry(
          id: 'e1',
          dateKey: '2026-12-13',
          name: 'Chicken Adobo',
          servingLabel: '2 servings',
          servings: 2,
          calories: 630,
          proteinG: 56,
          carbsG: 12,
          fatG: 38,
          slot: MealSlot.lunch,
          loggedAt: DateTime(2026, 12, 13, 12, 30),
        ),
        NutritionEntry(
          id: 'e2',
          dateKey: '2026-12-13',
          name: 'White Rice + Chicken Breast',
          servingLabel: '1 bowl',
          servings: 1,
          calories: 1280,
          proteinG: 86,
          carbsG: 195,
          fatG: 22,
          slot: MealSlot.dinner,
          loggedAt: DateTime(2026, 12, 13, 19, 0),
        ),
      ];

      final day = NutritionStoreService.summarizeDay(
        dateKey: '2026-12-13',
        allEntries: entries,
        targets: targets,
      );
      expect(day.calories, equals(1910));
      expect(day.proteinG, closeTo(142.0, 0.1));
      expect(day.nutritionScore, greaterThanOrEqualTo(90));
      expect(day.scoreLabel, equals('Dialed in'));
    });

    test('persists meals, saved custom meals, targets, and fasting state offline', () async {
      final db = TempoRustDb.instance;
      await db.init();
      final pid = 'nut_test_${DateTime.now().microsecondsSinceEpoch}';
      final store = NutritionStoreService.instance;

      const customTargets = NutritionTargets(
        calories: 2400,
        proteinG: 165,
        carbsG: 270,
        fatG: 72,
      );
      await store.saveTargets(pid, customTargets);
      final loadedTargets = await store.loadTargets(pid);
      expect(loadedTargets.calories, equals(2400));
      expect(loadedTargets.proteinG, equals(165));

      const saved = SavedCustomMeal(
        id: 'm1',
        name: 'Post-Workout Shake',
        servingLabel: '1 shaker',
        calories: 280,
        proteinG: 32,
        carbsG: 28,
        fatG: 4,
      );
      await store.saveCustomMeal(pid, saved);
      final savedList = await store.loadSavedMeals(pid);
      expect(savedList.length, equals(1));
      expect(savedList.first.name, equals('Post-Workout Shake'));

      final now = DateTime(2026, 12, 13, 20, 0);
      final started = await store.startFast(pid, targetHours: 16, startedAt: now);
      expect(started.isActive, isTrue);
      expect(started.protocolLabel, equals('16:8'));
      expect(started.progress(now.add(const Duration(hours: 8))), closeTo(0.5, 0.01));
      expect(started.stageLabel(now.add(const Duration(hours: 13))), equals('Fat burning'));

      final ended = await store.endFast(
        pid,
        endedAt: now.add(const Duration(hours: 16, minutes: 10)),
      );
      expect(ended.isActive, isFalse);
      expect(ended.completedFasts, equals(1));
      expect(ended.lastCompletedMinutes, equals(970));
    });
  });

  group('Phase 2 UI (NutritionDetailScreen & QuickLogMealSheet)', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets('renders NutritionDetailScreen, logs a Filipino meal, toggles Fasting, and supports Dark Mode', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      final db = TempoRustDb.instance;
      await db.init();
      final profile = await db.createProfile(
        displayName: 'NutritionUser',
        pin: '1234',
        heightCm: 173,
        weightKg: 65,
        age: 22,
        gender: 'Male',
      );
      final activeProfileProvider = ActiveProfileProvider();
      await activeProfileProvider.initialize();
      await activeProfileProvider.switchProfileWithPin(profile.id, '1234');
      final themeProvider = ThemeProvider(autoLoad: false);

      await tester.pumpWidget(
        MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: themeProvider),
            ChangeNotifierProvider.value(value: activeProfileProvider),
          ],
          child: Consumer<ThemeProvider>(
            builder: (context, theme, _) => MaterialApp(
              theme: ThemeData.light(),
              darkTheme: ThemeData.dark(),
              themeMode: theme.themeMode,
              home: const NutritionDetailScreen(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Nutrition'), findsWidgets);
      expect(find.text('Calories'), findsOneWidget);
      expect(find.text('Protein'), findsOneWidget);
      expect(find.text('Carbs'), findsOneWidget);
      expect(find.text('Fat'), findsOneWidget);
      expect(find.text('Intermittent Fasting'), findsOneWidget);

      // Start a fast and switch protocol
      await tester.ensureVisible(find.text('Start Fast'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Start Fast'));
      await tester.pumpAndSettle();
      expect(find.text('End Fast'), findsOneWidget);

      // End fast so no periodic timer remains active after settle
      await tester.tap(find.text('End Fast'));
      await tester.pumpAndSettle();
      expect(find.text('Start Fast'), findsOneWidget);

      // Open Quick Log Meal sheet and log Chicken Adobo
      await tester.ensureVisible(find.text('Log First Meal'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log First Meal'));
      await tester.pumpAndSettle();

      expect(find.text('Log Meal'), findsAtLeastNWidgets(1));
      await tester.tap(find.text('Chicken Adobo'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Log 315 kcal'));
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.text('Chicken Adobo'));
      expect(find.text('Chicken Adobo'), findsOneWidget);

      // Verify Dark Mode parity
      await themeProvider.toggleTheme(true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await db.deleteProfile(profile.id);
    });
  });
}
