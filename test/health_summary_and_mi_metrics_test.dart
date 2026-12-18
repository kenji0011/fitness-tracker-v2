import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:tempo_fitness/models/local_profile.dart';
import 'package:tempo_fitness/screens/about_app_screen.dart';
import 'package:tempo_fitness/screens/health_summary_screen.dart';
import 'package:tempo_fitness/screens/metric_detail_screen.dart';
import 'package:tempo_fitness/screens/permissions_screen.dart';
import 'package:tempo_fitness/screens/sleep_detail_screen.dart';
import 'package:tempo_fitness/screens/water_detail_screen.dart';
import 'package:tempo_fitness/screens/weight_detail_screen.dart';
import 'package:tempo_fitness/services/active_profile_provider.dart';
import 'package:tempo_fitness/services/app_update_service.dart';
import 'package:tempo_fitness/services/health_trend_engine.dart';
import 'package:tempo_fitness/services/step_counter_sync.dart';
import 'package:tempo_fitness/services/tempo_rust_db.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/quick_log_meal_sheet.dart';
import 'package:tempo_fitness/widgets/tempo_update_sheet.dart';

Widget _wrapTestApp(
  Widget child, {
  required ActiveProfileProvider profileProvider,
  bool isDark = false,
}) {
  final themeProvider = ThemeProvider(autoLoad: false);
  themeProvider.setThemeMode(isDark ? ThemeMode.dark : ThemeMode.light);
  return MultiProvider(
    providers: [
      ChangeNotifierProvider<ActiveProfileProvider>.value(
        value: profileProvider,
      ),
      ChangeNotifierProvider<ThemeProvider>.value(value: themeProvider),
    ],
    child: MaterialApp(
      theme: ThemeData.light(useMaterial3: true),
      darkTheme: ThemeData.dark(useMaterial3: true),
      themeMode: isDark ? ThemeMode.dark : ThemeMode.light,
      home: child,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('HealthTrendEngine', () {
    test('excludes today and reports calm baseline under 4 logged days', () {
      final now = DateTime(2026, 12, 18, 10, 30);
      final report = HealthTrendEngine.computeReport(
        now: now,
        activities: [
          LocalDailyActivity(dateKey: '2026-12-18', steps: 99999, calories: 9999),
          LocalDailyActivity(dateKey: '2026-12-17', steps: 6200, calories: 320),
          LocalDailyActivity(dateKey: '2026-12-16', steps: 5800, calories: 290),
        ],
        sleepPoints: const [],
        waterPoints: const [],
        weightPoints: const [],
        workouts: const [],
      );

      expect(report.isBuildingBaseline, isTrue);
      expect(report.trackedDaysCount, 2); // today excluded
      expect(report.changes, isEmpty);
      expect(report.highlights, isNotEmpty);
      final stepsHighlight = report.highlights.firstWhere(
        (h) => h.metric == HealthTrendMetric.steps,
      );
      expect(stepsHighlight.averageValue, closeTo(6000, 1));
    });

    test('detects early rolling shift on 4-13 days with honest window labels', () {
      final now = DateTime(2026, 12, 18, 10, 30);
      final activities = <LocalDailyActivity>[
        for (int i = 8; i >= 4; i--)
          LocalDailyActivity(
            dateKey: '2026-12-${(18 - i).toString().padLeft(2, '0')}',
            steps: 8000,
            calories: 400,
            minutes: 45,
          ),
        for (int i = 3; i >= 1; i--)
          LocalDailyActivity(
            dateKey: '2026-12-${(18 - i).toString().padLeft(2, '0')}',
            steps: 4200,
            calories: 210,
            minutes: 20,
          ),
      ];

      final report = HealthTrendEngine.computeReport(
        now: now,
        activities: activities,
        sleepPoints: const [],
        waterPoints: const [],
        weightPoints: const [],
        workouts: const [],
      );

      expect(report.isBuildingBaseline, isFalse);
      expect(report.attentionCount, greaterThanOrEqualTo(1));
      final stepChange = report.changes.firstWhere(
        (c) => c.metric == HealthTrendMetric.steps,
      );
      expect(stepChange.status, TrendStatus.attention);
      expect(stepChange.isEarlyWindow, isTrue);
      expect(stepChange.recentLabel, contains('day average'));
    });

    test('detects both attention and positive shifts on >= 14 days history', () {
      final now = DateTime(2026, 12, 18, 10, 30);
      final activities = <LocalDailyActivity>[];
      final waterPoints = <BodyMetricPoint>[];

      for (int offset = 24; offset >= 1; offset--) {
        final d = DateTime(2026, 12, 18).subtract(Duration(days: offset));
        final key =
            '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
        final isRecent = offset <= 7;
        activities.add(
          LocalDailyActivity(
            dateKey: key,
            steps: isRecent ? 4200 : 8400,
            calories: isRecent ? 260 : 480,
            minutes: isRecent ? 25 : 50,
          ),
        );
        waterPoints.add(
          BodyMetricPoint(
            id: offset,
            metricType: 'water',
            value: isRecent ? 2600 : 1700,
            recordedAt: DateTime(d.year, d.month, d.day, 14, 0),
          ),
        );
      }

      final report = HealthTrendEngine.computeReport(
        now: now,
        activities: activities,
        sleepPoints: const [],
        waterPoints: waterPoints,
        weightPoints: const [],
        workouts: const [],
      );

      expect(report.isBuildingBaseline, isFalse);
      expect(report.attentionCount, greaterThanOrEqualTo(1));
      expect(report.positiveCount, greaterThanOrEqualTo(1));
      expect(
        report.changes.any(
          (c) =>
              c.metric == HealthTrendMetric.steps &&
              c.status == TrendStatus.attention,
        ),
        isTrue,
      );
      expect(
        report.changes.any(
          (c) =>
              c.metric == HealthTrendMetric.water &&
              c.status == TrendStatus.positive,
        ),
        isTrue,
      );
      expect(report.detailByMetric[HealthTrendMetric.steps], isNotNull);
    });
  });

  group('StepCounterSync hourly buckets', () {
    test('records and loads intraday hourly step deltas', () async {
      SharedPreferences.setMockInitialValues({});
      await TempoRustDb.instance.init();
      const pid = 'test-hourly-profile';
      const dateKey = '2026-12-18';

      await StepCounterSync.recordHourlyDelta(
        db: TempoRustDb.instance,
        profileId: pid,
        dateKey: dateKey,
        hour: 8,
        delta: 350,
      );
      await StepCounterSync.recordHourlyDelta(
        db: TempoRustDb.instance,
        profileId: pid,
        dateKey: dateKey,
        hour: 8,
        delta: 150,
      );
      await StepCounterSync.recordHourlyDelta(
        db: TempoRustDb.instance,
        profileId: pid,
        dateKey: dateKey,
        hour: 17,
        delta: 1200,
      );

      final buckets = await StepCounterSync.loadHourlySteps(
        db: TempoRustDb.instance,
        profileId: pid,
        dateKey: dateKey,
      );
      expect(buckets.length, 24);
      expect(buckets[8], 500);
      expect(buckets[17], 1200);
      expect(buckets[0], 0);
    });
  });

  group('Mi Fitness Redesign & New Screens Layout (360x800 Light & Dark)', () {
    late ActiveProfileProvider profileProvider;

    setUp(() async {
      SharedPreferences.setMockInitialValues({});
      await TempoRustDb.instance.init();
      profileProvider = ActiveProfileProvider();
      await profileProvider.initialize();
      if (profileProvider.activeProfileId == null) {
        await profileProvider.createProfile(
          displayName: 'Ken ji',
          pin: '1234',
          heightCm: 172,
          weightKg: 68,
          sleepHours: 7.5,
          activateImmediately: true,
        );
      }
    });

    Future<void> pumpAt360x800(
      WidgetTester tester,
      Widget screen, {
      required bool isDark,
    }) async {
      tester.view.physicalSize = const Size(360, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        _wrapTestApp(screen, profileProvider: profileProvider, isDark: isDark),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    }

    testWidgets('HealthSummaryScreen and MetricTrendDetailScreen render cleanly',
        (tester) async {
      final now = DateTime(2026, 12, 18, 10, 30);
      final activities = <LocalDailyActivity>[
        for (int offset = 20; offset >= 1; offset--)
          LocalDailyActivity(
            dateKey:
                '2026-12-${(18 - offset).clamp(1, 31).toString().padLeft(2, '0')}',
            steps: offset <= 7 ? 3800 : 7900,
            calories: offset <= 7 ? 220 : 480,
            minutes: offset <= 7 ? 20 : 48,
          ),
      ];
      final report = HealthTrendEngine.computeReport(
        now: now,
        activities: activities,
        sleepPoints: const [],
        waterPoints: const [],
        weightPoints: const [],
        workouts: const [],
      );

      await pumpAt360x800(
        tester,
        HealthSummaryScreen(initialReport: report),
        isDark: false,
      );
      expect(find.text('Health summary'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Highlights summary'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('Highlights summary'), findsOneWidget);

      final detail = report.detailByMetric[HealthTrendMetric.steps]!;
      await pumpAt360x800(
        tester,
        MetricTrendDetailScreen(detail: detail),
        isDark: true,
      );
      expect(find.text('Monthly Trend'), findsOneWidget);
      expect(find.text('Six-Month Trend'), findsOneWidget);
    });

    testWidgets('TempoUpdateSheet renders clean blur modal without rocket icon',
        (tester) async {
      await pumpAt360x800(
        tester,
        Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showTempoUpdateSheet(
                  ctx,
                  const TempoReleaseInfo(
                    version: '2.2.0',
                    tagName: 'v2.2.0',
                    title: 'Tempo 2.2.0',
                    releaseNotes:
                        "## What's New\n- Faster offline trend charts\n- Refined update modal",
                    apkUrl: 'https://example.com/tempo.apk',
                    apkName: 'tempo-release.apk',
                    apkSizeBytes: 198 * 1024 * 1024,
                    htmlUrl: 'https://example.com/releases/v2.2.0',
                  ),
                ),
                child: const Text('Open update'),
              ),
            ),
          ),
        ),
        isDark: true,
      );

      await tester.tap(find.text('Open update'));
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);
      expect(find.byIcon(Icons.rocket_launch_rounded), findsNothing);
    });

    testWidgets(
        'Log Meal tab switching morphs height smoothly with rapid 80ms tap interruption',
        (tester) async {
      await pumpAt360x800(
        tester,
        Builder(
          builder: (ctx) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showQuickLogMealSheet(
                  context: ctx,
                  profileId: profileProvider.activeProfileId ?? 'test',
                  dateKey: '2026-12-18',
                ),
                child: const Text('Open log meal'),
              ),
            ),
          ),
        ),
        isDark: true,
      );

      await tester.tap(find.text('Open log meal'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Log Meal'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Switch Foods -> Saved
      await tester.tap(find.text('Saved'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);

      // Mid-transition rapid tap interruption: Saved -> Custom -> Foods
      await tester.tap(find.text('Custom'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(tester.takeException(), isNull);

      await tester.tap(find.text('Foods'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    });

    testWidgets('AboutAppScreen and PermissionsScreen match redesigned layout',
        (tester) async {
      await pumpAt360x800(tester, const AboutAppScreen(), isDark: true);
      expect(find.text('About this app'), findsOneWidget);
      expect(find.text('Tempo'), findsOneWidget);
      expect(find.text('App permissions'), findsOneWidget);
      expect(find.text('Automatic App Updates'), findsOneWidget);

      await pumpAt360x800(tester, const PermissionsScreen(), isDark: false);
      expect(find.text('App permissions'), findsOneWidget);
      expect(find.text('Physical activity'), findsOneWidget);
      expect(find.text('Access camera'), findsOneWidget);
    });

    testWidgets('Unified Mi metric screens expose Latest | Week | M (no Y tab)',
        (tester) async {
      for (final screen in const <Widget>[
        MetricDetailScreen(kind: TempoMetricKind.steps),
        MetricDetailScreen(kind: TempoMetricKind.calories),
        MetricDetailScreen(kind: TempoMetricKind.minutes),
        SleepDetailScreen(),
        WaterDetailScreen(),
        WeightDetailScreen(),
      ]) {
        await pumpAt360x800(tester, screen, isDark: false);
        expect(find.text('Latest'), findsWidgets);
        expect(find.text('Week'), findsOneWidget);
        expect(find.text('M'), findsOneWidget);
        expect(find.text('Y'), findsNothing);
      }
    });
  });
}
