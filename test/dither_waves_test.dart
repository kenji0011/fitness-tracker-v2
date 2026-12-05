import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tempo_fitness/models/workout_model.dart';
import 'package:tempo_fitness/screens/appearance_settings_screen.dart';
import 'package:tempo_fitness/screens/workout_detail_screen.dart';
import 'package:tempo_fitness/services/active_profile_provider.dart';
import 'package:tempo_fitness/services/appearance_service.dart';
import 'package:tempo_fitness/services/tempo_rust_db.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/tempo_dither_wave_overlay.dart';

class _DeactivateProbe extends StatefulWidget {
  final VoidCallback onDeactivate;
  final Widget child;

  const _DeactivateProbe({
    required this.onDeactivate,
    required this.child,
  });

  @override
  State<_DeactivateProbe> createState() => _DeactivateProbeState();
}

class _DeactivateProbeState extends State<_DeactivateProbe> {
  @override
  void deactivate() {
    widget.onDeactivate();
    super.deactivate();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TempoAppearanceService.instance.resetForTest();
  });

  testWidgets(
      'TempoDitherWaveCard sweeps cleanly, settles to zero idle cost, and preserves child state',
      (tester) async {
    final themeProvider = ThemeProvider();
    final ctrl = TempoDitherWaveController();
    addTearDown(ctrl.dispose);

    int deactivateCount = 0;

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: themeProvider,
        child: MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 320,
                height: 160,
                child: TempoDitherWaveCard(
                  controller: ctrl,
                  borderRadius: 26,
                  child: _DeactivateProbe(
                    onDeactivate: () => deactivateCount++,
                    child: Container(
                      color: Colors.white,
                      alignment: Alignment.center,
                      child: const Text('Session Command Deck'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(ctrl.isAnimating, isFalse);
    expect(deactivateCount, 0);

    // Trigger wave in Light Mode
    ctrl.trigger(
      origin: const Offset(0.8, 0.8),
      palette: TempoDitherWavePalette.workoutIgnite,
      duration: const Duration(milliseconds: 600),
    );
    expect(ctrl.isAnimating, isTrue);

    await tester.pump(const Duration(milliseconds: 240));
    expect(ctrl.isAnimating, isTrue);
    expect(deactivateCount, 0);

    await tester.pumpAndSettle();
    expect(ctrl.isAnimating, isFalse);
    expect(deactivateCount, 0);

    // Trigger wave in Dark Mode with fromAccent palette
    await themeProvider.toggleTheme(true);
    await tester.pumpAndSettle();
    ctrl.trigger(
      origin: const Offset(0.2, 0.5),
      palette: TempoDitherWavePalette.fromAccent(const Color(0xFF7A6FF0)),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    expect(ctrl.isAnimating, isFalse);
    expect(deactivateCount, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'TempoDitherWaveCard respects Appearance ditherWaves toggle and reduceAnimation',
      (tester) async {
    final themeProvider = ThemeProvider();
    final ctrl = TempoDitherWaveController();
    addTearDown(ctrl.dispose);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: themeProvider,
        child: MaterialApp(
          home: Scaffold(
            body: TempoDitherWaveCard(
              controller: ctrl,
              borderRadius: 24,
              child: const SizedBox(width: 240, height: 120),
            ),
          ),
        ),
      ),
    );

    // Disabled in Appearance Settings -> trigger does not animate
    await TempoAppearanceService.instance.setDitherWaves(false);
    ctrl.trigger();
    expect(ctrl.isAnimating, isFalse);

    // Re-enabled with Reduce Animation -> completes quickly with subtle pulse
    await TempoAppearanceService.instance.setDitherWaves(true);
    await TempoAppearanceService.instance.setReduceAnimation(true);
    ctrl.trigger();
    expect(ctrl.isAnimating, isTrue);
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(ctrl.isAnimating, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'AppearanceSettingsScreen toggles and persists Dither waves preference',
      (tester) async {
    final themeProvider = ThemeProvider();
    await TempoAppearanceService.instance.initialize(forceReload: true);
    expect(TempoAppearanceService.instance.ditherWaves, isTrue);

    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: themeProvider,
        child: const MaterialApp(
          home: AppearanceSettingsScreen(),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(CustomScrollView), const Offset(0, -420));
    await tester.pumpAndSettle();
    expect(find.text('Dither waves'), findsOneWidget);

    await tester.tap(find.text('Dither waves'));
    await tester.pumpAndSettle();
    expect(TempoAppearanceService.instance.ditherWaves, isFalse);

    // Verify persistence across reload
    TempoAppearanceService.instance.resetForTest();
    await TempoAppearanceService.instance.initialize(forceReload: true);
    expect(TempoAppearanceService.instance.ditherWaves, isFalse);
  });

  testWidgets(
      'WorkoutDetailScreen triggers Dither Wave cleanly right after countdown Skip/GO',
      (tester) async {
    final db = TempoRustDb.instance;
    await db.init();
    final profile = await db.createProfile(
      displayName: 'DitherRunner',
      pin: '1234',
    );
    final activeProfileProvider = ActiveProfileProvider();
    await activeProfileProvider.initialize();
    await activeProfileProvider.switchProfileWithPin(profile.id, '1234');
    final themeProvider = ThemeProvider();

    final workout = Workout(
      id: 'dither_test_w1',
      title: 'HIIT Ignition',
      duration: '12 min',
      exercises: '2 exercises',
      level: 'Medium',
      bodyFocus: 'Full Body',
      videoAsset: '',
      thumbnailAsset: '',
      exerciseList: [
        Exercise(
          name: 'Jumping Jacks',
          duration: 120,
          description: 'Warmup cardio',
          baseCaloriesPerMinute: 8,
        ),
        Exercise(
          name: 'Push-Ups',
          duration: 120,
          description: 'Upper body strength',
          baseCaloriesPerMinute: 7,
        ),
      ],
    );

    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: themeProvider),
          ChangeNotifierProvider.value(value: activeProfileProvider),
        ],
        child: MaterialApp(
          home: WorkoutDetailScreen(workout: workout),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Tap Start -> opens 3-2-1 countdown -> tap Skip -> transitions straight into live wave!
    await tester.tap(find.text('Start'));
    await tester.pump(const Duration(milliseconds: 280));
    expect(find.text('Get ready'), findsOneWidget);

    await tester.tap(find.text('Skip'));
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();

    expect(find.text('Pause'), findsOneWidget);
    expect(find.text('Live Burn'), findsOneWidget);
    expect(find.byType(TempoDitherWaveCard), findsAtLeastNWidgets(3));
    expect(tester.takeException(), isNull);

    await db.deleteProfile(profile.id);
  });
}
