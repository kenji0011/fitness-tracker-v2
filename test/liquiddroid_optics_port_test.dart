import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/services/appearance_service.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/bitchord_pill_motion.dart';
import 'package:tempo_fitness/widgets/liquid_glass_surface.dart';
import 'package:tempo_fitness/widgets/tempo_liquid_action_group.dart';
import 'package:tempo_fitness/widgets/tempo_liquid_switch.dart';
import 'package:tempo_fitness/widgets/tempo_sliver_header.dart';

void main() {
  group('LiquidDroid optical contact spring (TempoGlassContactSpring)', () {
    test('10 Hz onset, 2 Hz expanding release wave, and clean quick re-touch reset', () {
      final spring = TempoGlassContactSpring();
      const finger = Offset(41.0, 100.0);

      expect(spring.sample(null, 0.0), isFalse);
      expect(spring.intensity, equals(0.0));
      expect(spring.expansion, equals(0.0));

      // Initial press at t=0.10, then 50ms later matches LiquidDroid optics.rs (~0.82103)
      expect(spring.sample(finger, 0.10), isTrue);
      expect(spring.intensity, equals(0.0));
      expect(spring.sample(finger, 0.15), isTrue);
      expect(spring.intensity, closeTo(0.82103, 0.001));
      expect(spring.expansion, equals(0.0));

      // Reaches full intensity cleanly by +200ms
      expect(spring.sample(finger, 0.30), isFalse);
      expect(spring.intensity, equals(1.0));

      // Release starts 2 Hz expanding wave (expansion rises as intensity fades)
      expect(spring.sample(null, 0.31), isTrue);
      expect(spring.intensity, greaterThan(0.99));
      expect(spring.sample(null, 0.56), isTrue);
      expect(spring.intensity, closeTo(0.17897, 0.002));
      expect(spring.expansion, closeTo(0.82103, 0.002));

      // Expires cleanly to rest
      expect(spring.sample(null, 1.20), isFalse);
      expect(spring.isActive, isFalse);
      expect(spring.intensity, equals(0.0));
      expect(spring.expansion, equals(0.0));

      // Quick re-touch during an active release starts a fresh onset with expansion == 0
      spring.sample(const Offset(30.0, 47.0), 2.0);
      spring.sample(null, 2.025);
      expect(spring.sample(null, 2.12), isTrue);
      expect(spring.expansion, greaterThan(0.0));

      spring.sample(const Offset(120.0, 230.0), 2.14);
      expect(spring.center, equals(const Offset(120.0, 230.0)));
      expect(spring.intensity, equals(0.0));
      expect(spring.expansion, equals(0.0));
    });

    testWidgets('TempoGlobalTouchLightHost drives expanding wave on release and settles cleanly', (tester) async {
      TempoAppearanceService.instance.resetForTest();
      TempoGlobalTouchLight.instance.resetForTest();

      await tester.pumpWidget(
        const MaterialApp(
          home: TempoGlobalTouchLightHost(
            child: Scaffold(body: SizedBox.expand()),
          ),
        ),
      );

      final light = TempoGlobalTouchLight.instance;
      light.emitDown(sourceId: 42, globalPosition: const Offset(100, 200));
      expect(light.intensity, greaterThan(0.15));
      expect(light.contactExpansion, equals(0.0));

      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(light.intensity, greaterThan(0.85));

      light.emitUp(42);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(light.contactExpansion, greaterThan(0.1));

      await tester.pumpAndSettle();
      expect(light.intensity, equals(0.0));
      expect(light.contactExpansion, equals(0.0));
      expect(light.activeSourceId, isNull);
    });
  });

  group('LiquidDroid tap-feel & momentum port in BitChordPillMotion', () {
    test('resting tap gets immediate 8.33ms lift lead on Frame 0 without advancing travel', () {
      final motion = BitChordPillMotion(
        vsync: const TestVSync(),
        initialIndex: 0,
      )..stepDp = 96.0;

      motion.animateTo(1);
      // Visible displacement before any frame ticks (Frame 0 lead)
      expect(motion.liftX, greaterThan(0.0));
      expect(motion.liftY, greaterThan(0.0));
      expect(motion.material, greaterThan(0.0));
      expect(motion.glassPresence, greaterThan(0.0));
      // Travel position itself has not teleported
      expect(motion.position, equals(0.0));

      // Minimum lift bloom hold keeps quick adjacent hops visibly lifted past 100ms
      double t = 0.0;
      const dt = 1.0 / 120.0;
      for (int i = 0; i < 12; i++) {
        t += dt;
        motion.stepFrame(dt, t);
      }
      expect(motion.liftX, greaterThan(0.65));

      // Settles cleanly to flat rest
      bool settled = false;
      for (int i = 0; i < 300; i++) {
        t += dt;
        if (!motion.stepFrame(dt, t)) {
          settled = true;
          break;
        }
      }
      expect(settled, isTrue);
      expect(motion.isFlat, isTrue);
      expect(motion.position, closeTo(1.0, 0.005));

      motion.dispose();
    });

    test('fast drag release carries flick momentum into settling spring and rubberBand stays bounded', () {
      expect(BitChordPillMotion.rubberBand(0.0, 0.22), equals(0.0));
      expect(BitChordPillMotion.rubberBand(-10.0, 10.0), closeTo(-5.0, 0.0001));
      expect(BitChordPillMotion.rubberBand(100.0, 0.22), lessThan(0.22));

      final motion = BitChordPillMotion(
        vsync: const TestVSync(),
        initialIndex: 0,
      )..stepDp = 90.0;

      motion.startDrag(initialPosition: 0.0);
      expect(motion.liftX, greaterThan(0.0));
      motion.dragTo(2.6, itemCount: 4);

      double t = 0.0;
      const dt = 1.0 / 120.0;
      for (int i = 0; i < 6; i++) {
        t += dt;
        motion.stepFrame(dt, t);
      }
      final posAtRelease = motion.position;
      expect(posAtRelease, greaterThan(0.5));
      expect(posAtRelease, lessThan(2.0));

      // Releasing toward index 1 while moving strongly right carries positive
      // flick momentum on the first settling step before pulling back to 1.
      motion.release(1);
      t += dt;
      motion.stepFrame(dt, t);
      expect(motion.position, greaterThan(posAtRelease));

      for (int i = 0; i < 300; i++) {
        t += dt;
        if (!motion.stepFrame(dt, t)) break;
      }
      expect(motion.isFlat, isTrue);
      expect(motion.position, closeTo(1.0, 0.005));

      motion.dispose();
    });
  });

  group('LiquidDroid fused metaball TempoLiquidActionGroup & TempoSliverHeader', () {
    test('metaball coupling separates cleanly at rest (fuse == 0) and fuses when pressed', () {
      // At rest (fuse == 0.0), buttons stay completely independent circles even at 8dp spacing
      expect(liquidActionGroupIsFused(diameter: 42, spacing: 8.0, fuse: 0.0), isFalse);
      expect(liquidActionGroupIsFused(diameter: 42, spacing: 2.8, fuse: 0.0), isFalse);
      // On press (fuse == 1.0, pressedSpacing == 2.8), liquid bridge fuses cleanly
      expect(liquidActionGroupIsFused(diameter: 42, spacing: 2.8, fuse: 1.0), isTrue);
      expect(liquidActionGroupIsFused(diameter: 42, spacing: 3.5, fuse: 1.0), isTrue);
      expect(liquidActionGroupIsFused(diameter: 42, spacing: 14.0, fuse: 1.0), isFalse);

      for (final count in [2, 3, 4, 5]) {
        final fusedPath = buildLiquidActionGroupPath(
          count: count,
          diameter: 42,
          spacing: 2.8,
          fuse: 1.0,
        );
        final restPath = buildLiquidActionGroupPath(
          count: count,
          diameter: 42,
          spacing: 8.0,
          fuse: 0.0,
        );
        expect(fusedPath.getBounds().width, closeTo(42 + (count - 1) * 44.8, 0.5));
        expect(fusedPath.getBounds().height, closeTo(42.0, 0.5));
        expect(restPath.getBounds().width, closeTo(42 + (count - 1) * 50.0, 0.5));
        expect(restPath.getBounds().height, closeTo(42.0, 0.5));
      }
    });

    testWidgets('renders 2..5 fused actions with independent taps across Light/Dark & Appearance modes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appearance = TempoAppearanceService.instance;
      appearance.resetForTest();
      final themeProvider = ThemeProvider();
      final tapped = <int>[];

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: MaterialApp(
            home: TempoGlobalTouchLightHost(
              child: Scaffold(
                body: Center(
                  child: TempoLiquidActionGroup(
                    actions: [
                      TempoLiquidAction(
                        tooltip: 'Search',
                        icon: const Icon(CupertinoIcons.search, size: 19),
                        onPressed: () => tapped.add(0),
                      ),
                      TempoLiquidAction(
                        tooltip: 'Filter',
                        icon: const Icon(CupertinoIcons.slider_horizontal_3, size: 19),
                        onPressed: () => tapped.add(1),
                      ),
                      TempoLiquidAction(
                        tooltip: 'History',
                        icon: const Icon(CupertinoIcons.clock, size: 19),
                        onPressed: () => tapped.add(2),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Search'));
      await tester.tap(find.byTooltip('Filter'));
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(tapped, equals([0, 1, 2]));

      // Verify Dark Mode + Better Performance + Reduce Dynamic Blur + Reduce Animation
      await themeProvider.toggleTheme(true);
      await appearance.setBetterGlassPerformance(true);
      await tester.pumpAndSettle();
      await appearance.setReduceDynamicBlur(true);
      await tester.pumpAndSettle();
      await appearance.setReduceAnimation(true);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      appearance.resetForTest();
      TempoGlobalTouchLight.instance.resetForTest();
    });

    testWidgets('TempoSliverHeader fuses non-keyed trailing actions and preserves keyed morph anchors', (tester) async {
      SharedPreferences.setMockInitialValues({});
      TempoAppearanceService.instance.resetForTest();
      final themeProvider = ThemeProvider();
      final anchorKey = GlobalKey();
      bool useAnchorKey = false;
      int firstTaps = 0;
      int secondTaps = 0;

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: StatefulBuilder(
            builder: (context, setState) => MaterialApp(
              home: Scaffold(
                body: CustomScrollView(
                  slivers: [
                    TempoSliverHeader(
                      title: 'Workout',
                      actions: [
                        TempoHeaderAction(
                          tooltip: 'Search',
                          icon: const Icon(CupertinoIcons.search, size: 19),
                          onPressed: () => firstTaps++,
                        ),
                        TempoHeaderAction(
                          buttonKey: useAnchorKey ? anchorKey : null,
                          tooltip: 'History',
                          icon: const Icon(CupertinoIcons.clock, size: 19),
                          onPressed: () => secondTaps++,
                        ),
                      ],
                    ),
                    SliverToBoxAdapter(
                      child: TextButton(
                        onPressed: () =>
                            setState(() => useAnchorKey = !useAnchorKey),
                        child: const Text('Switch Mode'),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Without buttonKey -> fused single-pass TempoLiquidActionGroup!
      expect(find.byType(TempoLiquidActionGroup), findsOneWidget);
      await tester.tap(find.byTooltip('Search'));
      await tester.tap(find.byTooltip('History'));
      await tester.pumpAndSettle();
      expect(firstTaps, equals(1));
      expect(secondTaps, equals(1));

      // With a morph/popover buttonKey -> keeps individual TempoGlassCircleButtons!
      await tester.tap(find.text('Switch Mode'));
      await tester.pumpAndSettle();
      expect(find.byType(TempoLiquidActionGroup), findsNothing);
      expect(find.byType(TempoGlassCircleButton), findsNWidgets(2));
    });
  });

  group('iOS 26/27 Liquid Glass TempoLiquidSwitch', () {
    testWidgets('toggles on tap and horizontal slide, respects disabled state and Appearance modes', (tester) async {
      SharedPreferences.setMockInitialValues({});
      final appearance = TempoAppearanceService.instance;
      appearance.resetForTest();
      final themeProvider = ThemeProvider();
      bool enabled = true;
      bool value = false;

      await tester.pumpWidget(
        ChangeNotifierProvider.value(
          value: themeProvider,
          child: StatefulBuilder(
            builder: (context, setState) => MaterialApp(
              home: TempoGlobalTouchLightHost(
                child: Scaffold(
                  body: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TempoLiquidSwitch(
                          value: value,
                          semanticsLabel: 'Liquid Glass',
                          onChanged: enabled
                              ? (next) => setState(() => value = next)
                              : null,
                        ),
                        TextButton(
                          onPressed: () => setState(() => enabled = !enabled),
                          child: const Text('Toggle Enabled'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Tap toggles OFF -> ON
      final sw = find.byType(TempoLiquidSwitch);
      await tester.tap(sw);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.pumpAndSettle();
      expect(value, isTrue);

      // 2. Horizontal slide right -> left toggles ON -> OFF smoothly
      final rect = tester.getRect(sw);
      final drag = await tester.startGesture(
        Offset(rect.right - 10, rect.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 24));
      await drag.moveTo(Offset(rect.left + 8, rect.center.dy));
      await tester.pump(const Duration(milliseconds: 24));
      await drag.up();
      await tester.pumpAndSettle();
      expect(value, isFalse);

      // 3. Horizontal slide left -> right toggles OFF -> ON
      final drag2 = await tester.startGesture(
        Offset(rect.left + 8, rect.center.dy),
      );
      await tester.pump(const Duration(milliseconds: 24));
      await drag2.moveTo(Offset(rect.right - 8, rect.center.dy));
      await tester.pump(const Duration(milliseconds: 24));
      await drag2.up();
      await tester.pumpAndSettle();
      expect(value, isTrue);

      // 4. Disabled state ignores taps cleanly
      await tester.tap(find.text('Toggle Enabled'));
      await tester.pumpAndSettle();
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(value, isTrue);

      // 5. Dark Mode + Better Performance + Reduce Dynamic Blur + Reduce Animation
      await tester.tap(find.text('Toggle Enabled'));
      await tester.pumpAndSettle();
      await themeProvider.toggleTheme(true);
      await appearance.setBetterGlassPerformance(true);
      await tester.pumpAndSettle();
      await appearance.setReduceDynamicBlur(true);
      await tester.pumpAndSettle();
      await appearance.setReduceAnimation(true);
      await tester.pumpAndSettle();
      await tester.tap(sw);
      await tester.pumpAndSettle();
      expect(value, isFalse);
      expect(tester.takeException(), isNull);

      appearance.resetForTest();
      TempoGlobalTouchLight.instance.resetForTest();
    });
  });
}
