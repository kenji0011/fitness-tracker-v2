import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/services/muscle_recovery_service.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/muscle_recovery_body_map.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Nano Banana 3D Anatomy Assets & Turntable Zoom UI', () {
    test('bundles all 5 Nano Banana turntable angles and 14 per-muscle masks',
        () async {
      const assets = [
        'assets/anatomy/angle_000.png',
        'assets/anatomy/angle_045.png',
        'assets/anatomy/angle_090.png',
        'assets/anatomy/angle_135.png',
        'assets/anatomy/angle_180.png',
        'assets/anatomy/front_chest.png',
        'assets/anatomy/front_shoulders.png',
        'assets/anatomy/front_biceps.png',
        'assets/anatomy/front_forearms.png',
        'assets/anatomy/front_abs.png',
        'assets/anatomy/front_quads.png',
        'assets/anatomy/front_calves.png',
        'assets/anatomy/back_back.png',
        'assets/anatomy/back_shoulders.png',
        'assets/anatomy/back_triceps.png',
        'assets/anatomy/back_forearms.png',
        'assets/anatomy/back_glutes.png',
        'assets/anatomy/back_hamstrings.png',
        'assets/anatomy/back_calves.png',
      ];
      for (final path in assets) {
        final data = await rootBundle.load(path);
        expect(data.lengthInBytes, greaterThan(5000), reason: 'Missing $path');
      }
    });

    testWidgets(
      'muscle buttons zoom directly into Chest/Biceps/Back, Full Body resets, and 360 turntable works in Light & Dark Mode',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final report = MuscleRecoveryService.computeRecovery(
          records: const [],
          workouts: const [],
        );

        for (final brightness in [Brightness.light, Brightness.dark]) {
          final themeProvider = ThemeProvider(autoLoad: false);
          await themeProvider.setThemeMode(
            brightness == Brightness.dark ? ThemeMode.dark : ThemeMode.light,
          );

          await tester.pumpWidget(
            ChangeNotifierProvider.value(
              value: themeProvider,
              child: MaterialApp(
                theme: ThemeData(brightness: brightness),
                home: Scaffold(
                  body: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: MuscleRecoveryCard(
                      key: ValueKey(brightness),
                      report: report,
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();

          // Clean minimal header + anti-AI-slop bottom editorial readout
          expect(find.text('Muscle Recovery'), findsOneWidget);
          expect(find.text('Front'), findsNothing);
          expect(find.text('0 sets (7d)'), findsNothing);
          expect(find.text('0 sets this week'), findsOneWidget);
          expect(find.text('Recovered — Ready to train'), findsOneWidget);

          // Tap Chest button -> zooms smoothly into Chest (2.3×)
          await tester.ensureVisible(
            find.byKey(const ValueKey('muscle_btn_chest')),
          );
          await tester.tap(find.byKey(const ValueKey('muscle_btn_chest')));
          await tester.pumpAndSettle();
          expect(find.text('2.3×'), findsOneWidget);
          expect(find.byIcon(CupertinoIcons.arrow_counterclockwise), findsOneWidget);

          // Tap Biceps button -> shifts focus to Biceps (2.2×)
          await tester.tap(find.byKey(const ValueKey('muscle_btn_biceps')));
          await tester.pumpAndSettle();
          expect(find.text('2.2×'), findsOneWidget);

          // Tap Back button -> spins 180° to posterior Nano Banana view & zooms (2.1×)
          await tester.ensureVisible(
            find.byKey(const ValueKey('muscle_btn_back')),
          );
          await tester.tap(find.byKey(const ValueKey('muscle_btn_back')));
          await tester.pumpAndSettle();
          expect(find.text('2.1×'), findsOneWidget);

          // Tap Full Body button -> resets zoom back to 1.0×
          await tester.ensureVisible(
            find.byKey(const ValueKey('muscle_btn_full_body')),
          );
          await tester.tap(find.byKey(const ValueKey('muscle_btn_full_body')));
          await tester.pumpAndSettle();
          expect(find.text('2.1×'), findsNothing);
          expect(find.byIcon(CupertinoIcons.arrow_2_circlepath), findsOneWidget);

          // Continuous 360° sideways turntable drag runs smoothly without errors
          final stage = find.byKey(const ValueKey('interactive_3d_anatomy_stage'));
          await tester.drag(stage, const Offset(220, 0));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );
  });
}
