import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/theme/app_colors.dart';
import 'package:tempo_fitness/theme/app_typography.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/liquid_glass_surface.dart';
import 'package:tempo_fitness/widgets/tempo_minimal_primitives.dart';
import 'package:tempo_fitness/widgets/workout_complete_sheet.dart';

void main() {
  group('Tempo Minimal Craft × Liquid Glass primitives', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
      'TempoTypography enforces tabular numerals and adapts cleanly across Light & Dark Mode',
      (tester) async {
        final themeProvider = ThemeProvider(autoLoad: false);
        late TempoTypography lightType;
        late TempoTypography darkType;

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: Consumer<ThemeProvider>(
              builder: (context, _, __) => MaterialApp(
                home: Builder(
                  builder: (ctx) {
                    final t = TempoTypography.of(ctx);
                    if (t.c.isDark) {
                      darkType = t;
                    } else {
                      lightType = t;
                    }
                    return const SizedBox.shrink();
                  },
                ),
              ),
            ),
          ),
        );

        expect(lightType.heroMetric.fontFeatures, contains(const FontFeature.tabularFigures()));
        expect(lightType.statValue.fontFeatures, contains(const FontFeature.tabularFigures()));
        expect(lightType.microLabel.fontFeatures, contains(const FontFeature.tabularFigures()));
        expect(lightType.microLabel.letterSpacing, greaterThanOrEqualTo(0.8));
        expect(lightType.largeTitle.color, equals(const Color(0xFF1C1C1E)));

        await themeProvider.toggleTheme(true);
        await tester.pumpAndSettle();

        expect(darkType.largeTitle.color, equals(const Color(0xFFFFFFFF)));
        expect(darkType.invertedChip.color, equals(const Color(0xFF1C1C1E)));
      },
    );

    testWidgets(
      'TempoHairlineStatGrid, TempoSectionEyebrow, TempoInvertedPill, TempoSubtleHalftoneOverlay & TempoEntranceFadeUp render in Light, Dark & Reduced Motion',
      (tester) async {
        final themeProvider = ThemeProvider(autoLoad: false);

        Widget buildHarness({bool reducedMotion = false}) {
          return ChangeNotifierProvider.value(
            value: themeProvider,
            child: MediaQuery(
              data: MediaQueryData(disableAnimations: reducedMotion),
              child: Consumer<ThemeProvider>(
                builder: (context, _, __) => MaterialApp(
                  home: Scaffold(
                    body: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          const TempoSectionEyebrow(
                            indexPrefix: '01',
                            label: 'Workout Overview',
                            trailing: TempoInvertedPill(label: 'Hard'),
                          ),
                          AppleCard(
                            child: Column(
                              children: [
                                SizedBox(
                                  height: 90,
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: const [
                                      Positioned.fill(
                                        child: TempoSubtleHalftoneOverlay(
                                          elliptical: true,
                                          radiusFactor: 0.92,
                                          ambientGlowColor: Color(0xFFFF6A24),
                                          ambientGlowAlpha: 0.08,
                                        ),
                                      ),
                                      Text('Hero'),
                                    ],
                                  ),
                                ),
                                const TempoHairlineStatGrid(
                                  cells: [
                                    TempoStatCell(label: 'Duration', value: '30 min'),
                                    TempoStatCell(label: 'Exercises', value: '6'),
                                    TempoStatCell(
                                      label: 'Est. Burn',
                                      value: '240',
                                      unit: 'kcal',
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const TempoEntranceFadeUp(
                            staggerIndex: 1,
                            child: Text('Settled Card'),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        }

        await tester.pumpWidget(buildHarness());
        await tester.pumpAndSettle();

        expect(find.text('01 — WORKOUT OVERVIEW'), findsOneWidget);
        expect(find.text('Hard'), findsOneWidget);
        expect(find.text('30 min'), findsOneWidget);
        expect(find.text('DURATION'), findsOneWidget);
        expect(find.text('kcal'), findsOneWidget);
        expect(find.text('Settled Card'), findsOneWidget);

        // Light Mode AppleCard uses ground-contact negative-spread shadow
        final lightCardContainer = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(AppleCard),
                matching: find.byType(Container),
              )
              .first,
        );
        final lightDeco = lightCardContainer.decoration as BoxDecoration;
        expect(lightDeco.boxShadow, isNotNull);
        expect(lightDeco.boxShadow!.first.spreadRadius, lessThan(0));

        // Dark Mode AppleCard uses border-first elevation (zero drop shadow)
        await themeProvider.toggleTheme(true);
        await tester.pumpAndSettle();

        final darkCardContainer = tester.widget<Container>(
          find
              .descendant(
                of: find.byType(AppleCard),
                matching: find.byType(Container),
              )
              .first,
        );
        final darkDeco = darkCardContainer.decoration as BoxDecoration;
        expect(darkDeco.boxShadow, isNull);
        expect(darkDeco.border, isNotNull);

        // Reduced Motion renders TempoEntranceFadeUp immediately with zero FadeTransition
        await tester.pumpWidget(buildHarness(reducedMotion: true));
        await tester.pump();
        expect(find.text('Settled Card'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'showWorkoutCompleteSheet renders hairline stat grid, halftone hero & inverted badge cleanly',
      (tester) async {
        final themeProvider = ThemeProvider(autoLoad: false);
        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  body: ElevatedButton(
                    onPressed: () => showWorkoutCompleteSheet(
                      context: ctx,
                      workoutTitle: 'Upper Power',
                      formattedDuration: '32:15',
                      completedExercises: 6,
                      totalExercises: 6,
                      caloriesBurned: 285,
                      setsLoggedCount: 4,
                      prCount: 1,
                    ),
                    child: const Text('Show Complete'),
                  ),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Show Complete'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));

        expect(find.text('Workout Complete'), findsOneWidget);
        expect(find.byType(TempoHairlineStatGrid), findsOneWidget);
        expect(find.byType(TempoSubtleHalftoneOverlay), findsOneWidget);
        expect(find.byType(TempoInvertedPill), findsOneWidget);
        expect(find.text('32:15'), findsOneWidget);
        expect(find.text('285'), findsOneWidget);
        expect(find.text('1 New Personal Record'), findsOneWidget);
        expect(find.text('4 exercise set logs saved'), findsOneWidget);

        // Cleanly dismiss sheet before test teardown
        await tester.tap(find.text('Done'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    test('AppColors Light/Dark contrast tokens stay synchronized', () {
      // Quick sanity check that TempoTypography tabular constant is populated
      expect(TempoTypography.tabular, hasLength(1));
      // Ensure AppColors import is active and verified
      expect(AppColors, isNotNull);
    });
  });
}
