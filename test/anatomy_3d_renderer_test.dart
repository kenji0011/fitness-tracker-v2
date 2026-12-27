import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/services/muscle_recovery_service.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/anatomy_3d_viewer.dart';
import 'package:tempo_fitness/widgets/muscle_recovery_body_map.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Real-Time 3D Human Anatomy Mesh & Minimal Recovery UI', () {
    test(
      'decodes bundled T3DM 3D anatomy mesh with all 11 muscle groups covered and exact 3D hit-testing',
      () async {
        final mesh = await TempoAnatomyMeshData.load();
        expect(mesh.vertexCount, greaterThan(5000));
        expect(mesh.triangleCount, greaterThan(10000));
        expect(mesh.positions.length, equals(mesh.vertexCount * 3));
        expect(mesh.normals.length, equals(mesh.vertexCount * 3));
        expect(mesh.indices.length, equals(mesh.triangleCount * 3));

        for (final group in MuscleGroup.values) {
          int verts = 0;
          for (int i = 0; i < mesh.vertexCount; i++) {
            if ((mesh.primaryGroup[i] == group.index &&
                    mesh.primaryWeight[i] >= 0.25) ||
                (mesh.secondaryGroup[i] == group.index &&
                    mesh.secondaryWeight[i] >= 0.25)) {
              verts++;
            }
          }
          expect(
            verts,
            greaterThan(150),
            reason: 'Expected >=150 3D vertices mapped to ${group.name}',
          );
        }

        final engine = TempoAnatomy3DEngine(mesh);
        const stage = Size(320, 364);

        final frontRec = ui.PictureRecorder();
        engine.paint(
          canvas: Canvas(frontRec),
          size: stage,
          yawDeg: 0.0,
          pitchDeg: 0.0,
          zoom: 1.0,
          pan: Offset.zero,
          isDark: true,
          muscleStyles: const {},
          showPedestal: true,
        );
        frontRec.endRecording().dispose();

        expect(engine.hitTestMuscle(const Offset(160, 118)), MuscleGroup.chest);
        expect(engine.hitTestMuscle(const Offset(160, 152)), MuscleGroup.abs);

        final backRec = ui.PictureRecorder();
        engine.paint(
          canvas: Canvas(backRec),
          size: stage,
          yawDeg: 180.0,
          pitchDeg: 0.0,
          zoom: 1.0,
          pan: Offset.zero,
          isDark: false,
          muscleStyles: const {},
          showPedestal: true,
        );
        backRec.endRecording().dispose();

        expect(engine.hitTestMuscle(const Offset(160, 128)), MuscleGroup.back);
      },
    );

    testWidgets(
      'renders zero-redundancy minimal Recovery UI with 3D focus zoom, Full Body reset, and 360° orbit in Light & Dark Mode',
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

          // Pure minimal hero — zero boilerplate redundancy
          expect(find.text('Readiness'), findsOneWidget);
          expect(find.text('Muscle Recovery'), findsNothing);
          expect(find.text('All groups fresh'), findsNothing);
          expect(find.text('Ready to train'), findsNothing);
          expect(find.text('READY'), findsNothing);
          expect(find.text('Full Body'), findsNothing);

          // Single canonical muscle list: each muscle appears exactly once at rest
          expect(find.text('Chest'), findsOneWidget);
          expect(find.text('Back'), findsOneWidget);

          // Tap Chest row -> focuses 3D sculpture on Chest (2.1×) and reveals readout
          await tester.ensureVisible(
            find.byKey(const ValueKey('muscle_btn_chest')),
          );
          await tester.tap(find.byKey(const ValueKey('muscle_btn_chest')));
          await tester.pumpAndSettle();
          expect(find.text('2.1×'), findsOneWidget);
          expect(find.byIcon(Icons.restart_alt_rounded), findsOneWidget);

          // Tap Back row -> orbits 3D sculpture to posterior view (2.0×)
          await tester.ensureVisible(
            find.byKey(const ValueKey('muscle_btn_back')),
          );
          await tester.tap(find.byKey(const ValueKey('muscle_btn_back')));
          await tester.pumpAndSettle();
          expect(find.text('2.0×'), findsOneWidget);

          // Tap zoom reset pill -> returns smoothly to full body (1.0×)
          await tester.ensureVisible(
            find.byKey(const ValueKey('muscle_btn_full_body')),
          );
          await tester.tap(find.byKey(const ValueKey('muscle_btn_full_body')));
          await tester.pumpAndSettle();
          expect(find.text('2.0×'), findsNothing);
          expect(find.byIcon(Icons.autorenew_rounded), findsOneWidget);

          // 3D orbit drag runs cleanly without errors
          final stage =
              find.byKey(const ValueKey('interactive_3d_anatomy_stage'));
          await tester.ensureVisible(stage);
          await tester.drag(stage, const Offset(220, 48));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }
      },
    );

    testWidgets(
      '3D orbit drag wins arena over ancestor horizontal tab-swipe gesture',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final report = MuscleRecoveryService.computeRecovery(
          records: const [],
          workouts: const [],
        );
        final themeProvider = ThemeProvider(autoLoad: false);
        int parentTabSwipes = 0;

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              home: Scaffold(
                body: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onHorizontalDragUpdate: (_) => parentTabSwipes++,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(16),
                    child: MuscleRecoveryCard(report: report),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final stage = find.byKey(const ValueKey('interactive_3d_anatomy_stage'));
        await tester.drag(stage, const Offset(240, 24));
        await tester.pumpAndSettle();

        expect(parentTabSwipes, equals(0));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
