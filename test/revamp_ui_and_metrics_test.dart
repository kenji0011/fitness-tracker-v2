import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/data/offline_food_catalog.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/quick_log_meal_sheet.dart';
import 'package:tempo_fitness/widgets/tempo_food_thumbnail.dart';
import 'package:tempo_fitness/widgets/tempo_metric_date_selector.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Log Meal Revamp & Metric Date Selector', () {
    test('OfflineFoodCatalog maps all 48 items to bundled WebP assets', () {
      expect(OfflineFoodCatalog.items.length, 48);
      for (final item in OfflineFoodCatalog.items) {
        expect(item.imageAsset, 'assets/foods/${item.id}.webp');
      }
      expect(
        OfflineFoodCatalog.matchByName('Chicken Adobo')?.id,
        'ph_chicken_adobo',
      );
    });

    testWidgets(
      'TempoMetricDateSelector renders simple Date -> Today row with no calendar icon or sliders',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final themeProvider = ThemeProvider();
        DateTime selected = DateTime.now();

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              home: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) => Padding(
                    padding: const EdgeInsets.all(16),
                    child: TempoMetricDateSelector(
                      selectedDate: selected,
                      accentColor: const Color(0xFFF36432),
                      onDateChanged: (d) => setState(() => selected = d),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Date'), findsOneWidget);
        expect(find.text('Today'), findsOneWidget);
        expect(find.text('Yesterday'), findsNothing);
        expect(find.byIcon(Icons.calendar_today_rounded), findsNothing);
        expect(find.byType(Slider), findsNothing);
      },
    );

    testWidgets(
      'QuickLogMealSheet renders food thumbnails and borderless search/custom inputs',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final themeProvider = ThemeProvider();

        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: ElevatedButton(
                      onPressed: () {
                        showQuickLogMealSheet(
                          context: context,
                          profileId: 'test_profile',
                          dateKey: '2026-12-18',
                        );
                      },
                      child: const Text('Open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();

        expect(find.text('Log Meal'), findsOneWidget);
        expect(find.byType(TempoFoodThumbnail), findsWidgets);

        final searchField = tester.widget<TextField>(
          find.byKey(const ValueKey('log_meal_search_input')),
        );
        expect(searchField.decoration?.border, InputBorder.none);
        expect(searchField.decoration?.enabledBorder, InputBorder.none);

        // Switch to Custom tab and verify borderless inputs
        await tester.tap(find.text('Custom'));
        await tester.pumpAndSettle();

        final nameField = tester.widget<TextField>(
          find.byKey(const ValueKey('log_meal_custom_name')),
        );
        expect(nameField.decoration?.border, InputBorder.none);
        expect(nameField.decoration?.enabledBorder, InputBorder.none);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
