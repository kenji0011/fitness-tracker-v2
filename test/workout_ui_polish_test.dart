import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/models/workout_model.dart';
import 'package:tempo_fitness/screens/custom_workout_builder_screen.dart';
import 'package:tempo_fitness/services/active_profile_provider.dart';
import 'package:tempo_fitness/services/appearance_service.dart';
import 'package:tempo_fitness/theme/app_theme.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/liquid_glass_surface.dart';
import 'package:tempo_fitness/widgets/tempo_sliver_header.dart';
import 'package:tempo_fitness/widgets/workout_guided_stage.dart';

void main() {
  group('Tempo UI Polish — Touch-Light, Glass Mark Done, Slide & Custom Builder',
      () {
    testWidgets(
      'Touch-light is restricted to floating glass circle buttons and omitted on cards/pills/inline circles',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final appearance = TempoAppearanceService.instance;
        appearance.resetForTest();
        final themeProvider = ThemeProvider();

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Column(
                  children: [
                    AppleCard(
                      onTap: () {},
                      child: const Text('Tappable Card'),
                    ),
                    TempoLiquidButton(
                      onPressed: () {},
                      child: const Text('Pill CTA'),
                    ),
                    TempoBouncyButton(
                      onPressed: () {},
                      child: const Text('Bouncy CTA'),
                    ),
                    TempoGlassCircleButton(
                      enableBlur: false,
                      tooltip: 'Inline Close',
                      icon: const Icon(CupertinoIcons.xmark, size: 15),
                      onPressed: () {},
                    ),
                    TempoGlassCircleButton(
                      enableBlur: true,
                      tooltip: 'Plus Action',
                      icon: const Icon(CupertinoIcons.add, size: 20),
                      onPressed: () {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(AppTheme.lightTheme.splashFactory, equals(NoSplash.splashFactory));
        expect(AppTheme.darkTheme.splashFactory, equals(NoSplash.splashFactory));
        // Only the floating glass circle button (enableBlur: true) retains TempoTouchLightEffect
        expect(find.byType(TempoTouchLightEffect), findsOneWidget);
        // Pill CTA buttons are solid (zero BackdropFilter)
        expect(
          find.descendant(
            of: find.byType(TempoLiquidButton),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byTooltip('Plus Action'),
            matching: find.byType(TempoTouchLightEffect),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byTooltip('Inline Close'),
            matching: find.byType(TempoTouchLightEffect),
          ),
          findsNothing,
        );
      },
    );

    testWidgets(
      'TempoSlideActionBar springs back on incomplete drag and locks & confirms on full slide',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        TempoAppearanceService.instance.resetForTest();
        final themeProvider = ThemeProvider();
        int confirmed = 0;

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: TempoSlideActionBar(
                      label: 'Slide to skip rest',
                      icon: CupertinoIcons.forward_fill,
                      accentColor: const Color(0xFFFF6A24),
                      onConfirmed: () => confirmed++,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();

        final barRect = tester.getRect(find.byType(TempoSlideActionBar));
        final thumbStart = Offset(barRect.left + 26, barRect.center.dy);

        // 1. Incomplete drag (< 50%) should spring back without confirming
        final partial = await tester.startGesture(thumbStart);
        await partial.moveBy(const Offset(24, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await partial.moveBy(const Offset(70, 0));
        await tester.pump(const Duration(milliseconds: 32));
        await partial.up();
        // Tick spring start frame + spring settle duration
        await tester.pump(const Duration(milliseconds: 16));
        await tester.pump(const Duration(milliseconds: 500));
        expect(confirmed, equals(0));

        // 2. Full drag past arm threshold should trigger confirmation bloom & callback
        final full = await tester.startGesture(thumbStart);
        await full.moveBy(const Offset(24, 0));
        await tester.pump(const Duration(milliseconds: 16));
        await full.moveBy(Offset(barRect.width - 54, 0));
        await tester.pump(const Duration(milliseconds: 32));
        expect(find.text('Release to confirm'), findsOneWidget);
        await full.up();
        // Wait for confirmation bloom (~230ms) + callback fire
        await tester.pump(const Duration(milliseconds: 260));
        expect(confirmed, equals(1));

        // Allow idle reset timer to settle cleanly before test teardown
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'WorkoutGuidedStage renders solid Mark Done and Rest stage cleanly on compact screens',
      (tester) async {
        tester.view.physicalSize = const Size(360, 740);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        TempoAppearanceService.instance.resetForTest();
        final themeProvider = ThemeProvider();
        final exercises = [
          Exercise(
            name: 'Push-Up',
            baseCaloriesPerMinute: 7,
            duration: 45,
            description: 'Chest press.',
          ),
          Exercise(
            name: 'Bodyweight Squat',
            baseCaloriesPerMinute: 8,
            duration: 45,
            description: 'Leg compound.',
          ),
        ];
        final workout = Workout(
          id: 'guided_test',
          title: 'Quick Strength',
          duration: '10 min',
          exercises: '2 exercises',
          level: 'Medium',
          bodyFocus: 'Full Body',
          videoAsset: '',
          thumbnailAsset: 'assets/defaultVid.jpg',
          exerciseList: exercises,
        );

        int doneTaps = 0;

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: WorkoutGuidedStage(
                  workout: workout,
                  exercises: exercises,
                  focusedIndex: 0,
                  verifiedIndices: const {},
                  loggedSetChips: const {},
                  isRunning: true,
                  sessionElapsedSeconds: 65,
                  exerciseRemainingSeconds: 22,
                  exerciseTotalSeconds: 45,
                  restRemainingSeconds: 0,
                  restTotalSeconds: 30,
                  lastCompletedExercise: null,
                  lastCompletedIndex: null,
                  nextUpExercise: exercises[1],
                  isSaving: false,
                  resolveVideoAsset: (_) => null,
                  onBackPressed: () {},
                  onTogglePause: () {},
                  onOpenQueueSheet: () {},
                  onSelectExercise: (_) {},
                  onCompleteFocusedExercise: () => doneTaps++,
                  onCompleteWorkout: () {},
                  onAddRest15s: () {},
                  onSkipRest: () {},
                  onQuickLogExercise: (_, __) {},
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));

        // Solid Mark Done renders cleanly (floating header circles keep BackdropFilter)
        expect(find.text('Mark Done'), findsWidgets);
        expect(find.text('Log sets & weight'), findsOneWidget);
        await tester.tap(find.text('Mark Done').first);
        await tester.pump();
        expect(doneTaps, equals(1));
        expect(tester.takeException(), isNull);

        // Verify minimal Rest Stage renders side-by-side pills with zero redundancy
        int add15Taps = 0;
        int logSetTaps = 0;
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: Scaffold(
                body: WorkoutGuidedStage(
                  workout: workout,
                  exercises: exercises,
                  focusedIndex: 1,
                  verifiedIndices: const {0},
                  loggedSetChips: const {},
                  isRunning: true,
                  sessionElapsedSeconds: 87,
                  exerciseRemainingSeconds: 45,
                  exerciseTotalSeconds: 45,
                  restRemainingSeconds: 17,
                  restTotalSeconds: 30,
                  lastCompletedExercise: exercises[0],
                  lastCompletedIndex: 0,
                  nextUpExercise: exercises[1],
                  isSaving: false,
                  resolveVideoAsset: (_) => null,
                  onBackPressed: () {},
                  onTogglePause: () {},
                  onOpenQueueSheet: () {},
                  onSelectExercise: (_) {},
                  onCompleteFocusedExercise: () {},
                  onCompleteWorkout: () {},
                  onAddRest15s: () => add15Taps++,
                  onSkipRest: () {},
                  onQuickLogExercise: (_, __) => logSetTaps++,
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 320));

        expect(find.text('REST'), findsOneWidget);
        expect(find.text('REST BREAK'), findsNothing);
        expect(find.text('00:17'), findsOneWidget);
        expect(find.text('+15s'), findsOneWidget);
        expect(find.text('Log set'), findsOneWidget);
        expect(find.text('Up next'), findsOneWidget);
        expect(find.text('Bodyweight Squat'), findsOneWidget);

        // Confirm +15s and Log set sit side-by-side on the same row (never stacked full-width slabs)
        final addRect = tester.getRect(find.text('+15s'));
        final logRect = tester.getRect(find.text('Log set'));
        expect((addRect.center.dy - logRect.center.dy).abs(), lessThan(4.0));

        await tester.tap(find.text('+15s'));
        await tester.tap(find.text('Log set'));
        await tester.pump();
        expect(add15Taps, equals(1));
        expect(logSetTaps, equals(1));
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'CustomWorkoutBuilderScreen minimal layout uses anchored popup dropdowns and borderless search',
      (tester) async {
        tester.view.physicalSize = const Size(1080, 2200);
        tester.view.devicePixelRatio = 2.5;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final themeProvider = ThemeProvider();
        final activeProfileProvider = ActiveProfileProvider();

        await tester.pumpWidget(
          MultiProvider(
            providers: [
              ChangeNotifierProvider.value(value: themeProvider),
              ChangeNotifierProvider.value(value: activeProfileProvider),
            ],
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: const CustomWorkoutBuilderScreen(),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Custom Workout'), findsOneWidget);
        expect(find.text('Routine name'), findsOneWidget);
        expect(find.text('Save Routine'), findsOneWidget);

        // Verify exercise search bar has zero ghost enabledBorder
        final searchField = tester.widget<TextField>(
          find.byKey(const ValueKey('builder_exercise_search')),
        );
        expect(searchField.decoration?.border, equals(InputBorder.none));
        expect(searchField.decoration?.enabledBorder, equals(InputBorder.none));
        expect(searchField.decoration?.focusedBorder, equals(InputBorder.none));

        // Open Focus anchored popup dropdown and pick Chest
        await tester.tap(find.text('Full Body'));
        await tester.pumpAndSettle();
        expect(find.text('Shoulders'), findsWidgets);
        await tester.tap(find.text('Chest').last);
        await tester.pumpAndSettle();
        expect(find.text('Chest'), findsWidgets);

        // Pick an exercise and verify live Selected lineup strip appears
        await tester.enterText(
          find.byKey(const ValueKey('builder_exercise_search')),
          'Bench Press',
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Bench Press').last);
        await tester.pumpAndSettle();

        expect(find.textContaining('Selected (1)'), findsOneWidget);
        expect(find.text('Save Routine (1)'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'TempoSliverHeader rebuilds when actions change with identical list length',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final themeProvider = ThemeProvider();
        bool showAdd = false;

        Widget buildHarness(StateSetter? _) {
          return ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              theme: AppTheme.lightTheme,
              home: StatefulBuilder(
                builder: (ctx, setState) {
                  return Scaffold(
                    body: CustomScrollView(
                      slivers: [
                        TempoSliverHeader(
                          title: 'Workout',
                          actions: [
                            if (showAdd)
                              TempoHeaderAction(
                                tooltip: 'Create Custom Workout',
                                icon: const Icon(CupertinoIcons.add, size: 22),
                                onPressed: () {},
                              )
                            else
                              TempoHeaderAction(
                                tooltip: 'Search',
                                icon: const Icon(
                                  CupertinoIcons.search,
                                  size: 20,
                                ),
                                onPressed: () {},
                              ),
                            TempoHeaderAction(
                              tooltip: 'History',
                              icon: const Icon(CupertinoIcons.clock, size: 20),
                              onPressed: () {},
                            ),
                          ],
                        ),
                        SliverToBoxAdapter(
                          child: TextButton(
                            onPressed: () => setState(() => showAdd = !showAdd),
                            child: const Text('Toggle Tab'),
                          ),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          );
        }

        await tester.pumpWidget(buildHarness(null));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Search'), findsOneWidget);
        expect(find.byTooltip('Create Custom Workout'), findsNothing);

        await tester.tap(find.text('Toggle Tab'));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Create Custom Workout'), findsOneWidget);
        expect(find.byTooltip('Search'), findsNothing);
      },
    );
  });
}
