import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:tempo_fitness/services/coach_chat_history_service.dart';
import 'package:tempo_fitness/services/muscle_recovery_service.dart';
import 'package:tempo_fitness/services/nutrition_store_service.dart';
import 'package:tempo_fitness/services/tempo_coach_engine.dart';
import 'package:tempo_fitness/services/tempo_rust_db.dart';
import 'package:tempo_fitness/theme/theme_provider.dart';
import 'package:tempo_fitness/widgets/ask_tempo_sheet.dart';
import 'package:tempo_fitness/widgets/liquid_glass_nav_bar.dart';
import 'package:tempo_fitness/widgets/tempo_jigg_icon.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('TempoCoachEngine (100% offline advisor)', () {
    test(
      'loads real local SQLite state, answers all 5 presets and custom queries with zero emojis/bullets',
      () async {
        SharedPreferences.setMockInitialValues({});
        final db = TempoRustDb.instance;
        await db.init();
        final profile = await db.createProfile(
          displayName: 'Kenji',
          pin: '1234',
          heightCm: 173,
          weightKg: 64,
          sleepHours: 7.4,
        );

        final now = DateTime.now();
        await db.logExerciseRecord(
          profileId: profile.id,
          exerciseName: 'Bench Press',
          workoutId: 'chest_power',
          weightUsed: 70,
          repsPerformed: 8,
          setsPerformed: 6,
          bodyFocus: 'Chest',
        );

        final nutrition = NutritionStoreService.instance;
        await nutrition.addEntry(
          profile.id,
          NutritionEntry(
            id: 'coach_test_meal_1',
            dateKey: NutritionStoreService.dateKeyFor(now),
            slot: MealSlot.lunch,
            name: 'Chicken Adobo',
            servingLabel: '1 bowl',
            calories: 480,
            proteinG: 36,
            carbsG: 14,
            fatG: 26,
            servings: 1,
            loggedAt: now,
          ),
        );
        await nutrition.startFast(profile.id, targetHours: 16);

        final snapshot = await TempoCoachEngine.loadSnapshot(
          profile.id,
          nowOverride: now,
        );

        expect(snapshot.profileName, 'Kenji');
        expect(snapshot.todayNutrition.calories, 480);
        expect(snapshot.fasting.isActive, isTrue);
        expect(snapshot.bestLift?.exerciseName, 'Bench Press');

        // Chest was just trained -> should be fatigued while fresh legs/back are ready
        final chestStatus = snapshot.recovery.statusOf(MuscleGroup.chest);
        expect(chestStatus.recoveryPercent, lessThan(80));

        // Welcome brief
        final brief = TempoCoachEngine.buildWelcomeBrief(snapshot);
        expect(brief.headline, contains('Kenji'));
        expect(brief.metrics.length, greaterThanOrEqualTo(3));

        // All 5 presets produce rich, data-grounded, bullet-free replies
        for (final preset in CoachPromptPreset.values) {
          final reply = TempoCoachEngine.answerPreset(preset, snapshot);
          expect(reply.headline.trim(), isNotEmpty);
          expect(reply.body.trim(), isNotEmpty);
          expect(reply.body, isNot(contains('•')));
          expect(reply.body, isNot(contains('·')));
          for (final tip in reply.tips) {
            expect(tip, isNot(contains('•')));
            expect(tip, isNot(contains('·')));
          }
        }

        // Train today recommends a non-fatigued workout with a launchable CTA
        final trainToday = TempoCoachEngine.answerPreset(
          CoachPromptPreset.trainToday,
          snapshot,
        );
        expect(trainToday.primaryAction, isNotNull);
        expect(trainToday.primaryAction!.kind, CoachActionKind.openWorkout);
        expect(trainToday.primaryAction!.workout, isNotNull);

        // Specific muscle query ("chest") reports its exact recovery
        final chestReply = TempoCoachEngine.answerQuery(
          'Is my chest recovered yet?',
          snapshot,
        );
        expect(chestReply.headline.toLowerCase(), contains('chest'));
        expect(chestReply.metrics.first.value, contains('%'));

        // High-protein food query recommends offline foods from catalog
        final proteinReply = TempoCoachEngine.answerQuery(
          'What high protein food should I eat?',
          snapshot,
        );
        expect(proteinReply.tips, isNotEmpty);
        expect(proteinReply.primaryAction?.kind, CoachActionKind.logMeal);

        // Fasting query reflects live active fast
        final fastingReply = TempoCoachEngine.answerQuery(
          'How is my fasting timer doing?',
          snapshot,
        );
        expect(fastingReply.headline.toLowerCase(), contains('fast'));

        // Sleep, hydration, weight/BMI, Taglish, daily summary, and multi-turn context follow-ups
        expect(
          TempoCoachEngine.answerQuery('how is my sleep?', snapshot).headline,
          isNotEmpty,
        );
        expect(
          TempoCoachEngine.answerQuery('check my tubig', snapshot).topicLabel,
          'Hydration',
        );
        expect(
          TempoCoachEngine.answerQuery('check my bmi and weight', snapshot)
              .headline,
          isNotEmpty,
        );
        expect(
          TempoCoachEngine.answerQuery('how am i doing today?', snapshot)
              .intentId,
          'daily_summary',
        );

        final ctx = CoachConversationContext();
        final firstTrain = TempoCoachEngine.answerQuery(
          'What should I train today?',
          snapshot,
          context: ctx,
        );
        final whyReply = TempoCoachEngine.answerQuery(
          'why?',
          snapshot,
          context: ctx,
        );
        expect(whyReply.headline, contains('Why'));
        expect(firstTrain.followUps, isNotEmpty);

        // Chat history persistence round-trip
        final session = CoachChatSession(
          id: 'sess_test_1',
          title: 'What should I train today?',
          createdAt: now,
          updatedAt: now,
          messages: [
            CoachChatMessage.user(
              id: 'u1',
              text: 'What should I train today?',
              timestamp: now,
            ),
            CoachChatMessage.coach(
              id: 'c1',
              reply: firstTrain,
              timestamp: now,
            ),
          ],
        );
        await CoachChatHistoryService.instance.saveSession(profile.id, session);
        final loaded =
            await CoachChatHistoryService.instance.loadSessions(profile.id);
        expect(loaded.length, 1);
        expect(loaded.first.title, 'What should I train today?');
        expect(loaded.first.messages.length, 2);
        await CoachChatHistoryService.instance
            .deleteSession(profile.id, session.id);
        expect(
          await CoachChatHistoryService.instance.loadSessions(profile.id),
          isEmpty,
        );

        await db.deleteProfile(profile.id);
      },
    );
  });

  group('AskTempoSheetBody & Icons-Only 5-Tab Navbar UI', () {
    testWidgets(
      'AskTempoSheetBody renders cleanly on 360x800 in Light & Dark Mode, handles presets, custom input, and CTA dispatch',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = TempoRustDb.instance;
        await db.init();
        final profile = await db.createProfile(
          displayName: 'Kenji',
          pin: '1234',
          heightCm: 173,
          weightKg: 64,
        );
        final snapshot = await TempoCoachEngine.loadSnapshot(
          profile.id,
          nowOverride: DateTime(2026, 12, 13, 15, 0),
        );

        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final themeProvider = ThemeProvider();
        CoachActionCta? dispatched;

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              home: Scaffold(
                body: Align(
                  alignment: Alignment.bottomCenter,
                  child: AskTempoSheetBody(
                    profileId: profile.id,
                    initialSnapshot: snapshot,
                    onActionSelected: (cta) => dispatched = cta,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Ask Tempo'), findsOneWidget);
        expect(find.byType(TempoJiggIcon), findsWidgets);
        expect(
          find.byKey(const ValueKey('ask_tempo_history_btn')),
          findsOneWidget,
        );
        expect(find.text('Offline data-aware coach'), findsNothing);
        expect(find.text('Good afternoon, Kenji'), findsOneWidget);

        // Tap first visible preset chip (Train Today) -> appends user bubble + workout CTA
        await tester.tap(
          find.byKey(const ValueKey('ask_tempo_preset_trainToday')),
        );
        await tester.pumpAndSettle();
        expect(find.text('What should I train today?'), findsWidgets);

        // Scroll horizontal preset strip to bring Nutrition Check into view & tap it
        final quickPromptScrollable = find.descendant(
          of: find.byKey(const ValueKey('ask_tempo_quick_prompts')),
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('ask_tempo_preset_nutritionCheck')),
          180,
          scrollable: quickPromptScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('ask_tempo_preset_nutritionCheck')),
        );
        await tester.pumpAndSettle();
        expect(find.text('Check my nutrition'), findsWidgets);

        // Type a custom query & tap send (also assert borderless composer input)
        final askInput = tester.widget<TextField>(
          find.byKey(const ValueKey('ask_tempo_input')),
        );
        expect(askInput.decoration?.enabledBorder, equals(InputBorder.none));
        await tester.enterText(
          find.byKey(const ValueKey('ask_tempo_input')),
          'How is my water intake?',
        );
        await tester.tap(find.byKey(const ValueKey('ask_tempo_send_btn')));
        await tester.pumpAndSettle();
        expect(find.text('How is my water intake?'), findsOneWidget);

        // Switch to Dark Mode and verify zero layout exceptions
        await themeProvider.toggleTheme(true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        // Scroll back to first preset chip and tap primary workout CTA
        await tester.scrollUntilVisible(
          find.byKey(const ValueKey('ask_tempo_preset_trainToday')),
          -180,
          scrollable: quickPromptScrollable,
        );
        await tester.pumpAndSettle();
        await tester.tap(
          find.byKey(const ValueKey('ask_tempo_preset_trainToday')),
        );
        await tester.pumpAndSettle();
        final startWorkoutBtn = find.textContaining('Start ');
        expect(startWorkoutBtn, findsWidgets);
        await tester.ensureVisible(startWorkoutBtn.last);
        await tester.tap(startWorkoutBtn.last);
        await tester.pumpAndSettle();
        expect(dispatched, isNotNull);
        expect(dispatched!.kind, CoachActionKind.openWorkout);
        expect(tester.takeException(), isNull);

        await db.deleteProfile(profile.id);
      },
    );

    testWidgets(
      'LiquidGlassNavBar fits 5 icons-only tabs + detached Ask Tempo orb cleanly on narrow 360x800 screens',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        tester.view.physicalSize = const Size(360, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final themeProvider = ThemeProvider();
        int current = 0;
        int coachTaps = 0;

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: StatefulBuilder(
              builder: (context, setState) => MaterialApp(
                home: Scaffold(
                  bottomNavigationBar: LiquidGlassNavBar(
                    currentIndex: current,
                    onTap: (i) => setState(() => current = i),
                    onAskTempoTap: () => coachTaps++,
                    profileName: 'Kenji',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        // Zero visible tab labels, 5 icons + Ask Tempo orb
        expect(find.text('Summary'), findsNothing);
        expect(find.text('Nutrition'), findsNothing);
        expect(find.byKey(const ValueKey('nav_tab_nutrition')), findsOneWidget);
        expect(find.byKey(const ValueKey('ask_tempo_fab')), findsOneWidget);

        await tester.tap(find.byKey(const ValueKey('nav_tab_nutrition')));
        await tester.pumpAndSettle();
        expect(current, 2);

        await tester.tap(find.byKey(const ValueKey('ask_tempo_fab')));
        await tester.pumpAndSettle();
        expect(coachTaps, 1);

        // Dark mode + no overflow
        await themeProvider.toggleTheme(true);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'Ask Tempo orb morphs into full-screen AskTempoScreen and morphs cleanly back on close',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final themeProvider = ThemeProvider();
        final orbKey = GlobalKey();

        await tester.pumpWidget(
          ChangeNotifierProvider.value(
            value: themeProvider,
            child: MaterialApp(
              home: Builder(
                builder: (ctx) => Scaffold(
                  bottomNavigationBar: LiquidGlassNavBar(
                    currentIndex: 0,
                    onTap: (_) {},
                    askTempoButtonKey: orbKey,
                    onAskTempoTap: () => showAskTempoSheet(
                      ctx,
                      sourceKey: orbKey,
                    ),
                    profileName: 'Kenji',
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('ask_tempo_fab')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 520));

        expect(find.byType(AskTempoScreen), findsOneWidget);
        expect(find.text('Ask Tempo'), findsOneWidget);

        await tester.tap(find.byTooltip('Close'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 520));
        expect(find.byType(AskTempoScreen), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  });
}
