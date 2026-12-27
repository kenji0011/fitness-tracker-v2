import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/fitness_journey_workouts.dart';
import '../models/workout_model.dart';
import '../services/active_profile_provider.dart';
import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/journey_progress_service.dart';
import '../services/tempo_rust_db.dart';
import '../theme/app_colors.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_dither_wave_overlay.dart';
import '../widgets/tempo_minimal_primitives.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import 'workout_detail_screen.dart';

class FitnessJourneyDetailScreen extends StatefulWidget {
  final String journeyId;
  final String journeyName;
  final String journeySubtitle;
  final String thumbnailAsset;
  final Color? accentColor;

  const FitnessJourneyDetailScreen({
    super.key,
    required this.journeyId,
    required this.journeyName,
    this.journeySubtitle = '',
    this.thumbnailAsset =
        'assets/thumbnails/Journeys/journey_weight_loss_thumb.png',
    this.accentColor,
  });

  @override
  State<FitnessJourneyDetailScreen> createState() =>
      _FitnessJourneyDetailScreenState();
}

class _FitnessJourneyDetailScreenState
    extends State<FitnessJourneyDetailScreen> {
  final GlobalKey _ctaButtonKey = GlobalKey();
  final TempoDitherWaveController _heroWaveController =
      TempoDitherWaveController();
  int? _lastCompletedCount;

  JourneyProgressSnapshot? _snapshot;
  Set<String> _completedIds = {};
  bool _loading = true;

  List<Workout> get _workouts => getJourneyWorkouts(widget.journeyId);

  int get _totalEstimatedMinutes {
    int total = 0;
    for (final w in _workouts) {
      final match = RegExp(r'\d+').firstMatch(w.duration);
      if (match != null) {
        total += int.tryParse(match.group(0) ?? '0') ?? 0;
      }
    }
    return total;
  }

  int get _totalExerciseCount =>
      _workouts.fold<int>(0, (sum, w) => sum + w.exerciseList.length);

  Color _resolveAccent(AppColors c) {
    if (widget.accentColor != null) return widget.accentColor!;
    return switch (widget.journeyId) {
      weightLossJourneyId => c.accent,
      cardioJourneyId => c.moveRed,
      strengthPowerJourneyId => const Color(0xFF7A6FF0),
      muscularEnduranceJourneyId => c.exerciseGreen,
      healthWellnessJourneyId => c.bodyCyan,
      _ => c.accent,
    };
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _heroWaveController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }

    final snapshot = await JourneyProgressService.syncJourneyProgressForProfile(
      profileId: pid,
      journeyId: widget.journeyId,
      journeyName: widget.journeyName,
      isSelected: false,
    );
    final completed =
        await TempoRustDb.instance.getCompletedWorkouts(pid, limit: 300);

    if (!mounted) return;
    final prevCompleted = _lastCompletedCount;
    final nextCompleted = snapshot.completedWorkoutsCount;
    _lastCompletedCount = nextCompleted;
    setState(() {
      _snapshot = snapshot;
      _completedIds = completed
          .where((c) => !c.isCheated)
          .map((c) => c.workoutId)
          .toSet();
      _loading = false;
    });
    if (prevCompleted != null && nextCompleted > prevCompleted) {
      final accent = _resolveAccent(AppColors.of(context, listen: false));
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _heroWaveController.trigger(
          origin: const Offset(0.84, 0.28),
          palette: TempoDitherWavePalette.fromAccent(accent),
          duration: const Duration(milliseconds: 860),
        );
      });
    }
  }

  Future<void> _startOrSelectJourney() async {
    HapticFeedback.mediumImpact();
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;

    final snapshot = await JourneyProgressService.syncJourneyProgressForProfile(
      profileId: pid,
      journeyId: widget.journeyId,
      journeyName: widget.journeyName,
      isSelected: true,
      markStarted: true,
    );
    if (!mounted) return;
    context.read<ActiveProfileProvider>().notifyDataChanged();
    setState(() => _snapshot = snapshot);

    if (_workouts.isEmpty) return;
    final nextWorkout = _workouts.firstWhere(
      (w) => w.id == snapshot.nextWorkoutId,
      orElse: () => _workouts.first,
    );
    await pushTempoMorphRoute<void>(
      context: context,
      sourceKey: _ctaButtonKey,
      sourceBorderRadius: 999,
      builder: (_) => WorkoutDetailScreen(workout: nextWorkout),
    );
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = _resolveAccent(c);
    final workouts = _workouts;
    final pct = (_snapshot?.progressPercent ?? 0).clamp(0.0, 100.0);
    final completedCount = _snapshot?.completedWorkoutsCount ?? 0;
    final totalMins = _totalEstimatedMinutes;
    final totalExercises = _totalExerciseCount;
    final nextId = _snapshot?.nextWorkoutId;
    final hasStarted = _snapshot?.hasStarted ?? false;
    final isComplete =
        workouts.isNotEmpty && completedCount >= workouts.length;

    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    final progressDur = reduced
        ? Duration.zero
        : TempoAnimationSpeedService.instance.scale(
            const Duration(milliseconds: 520),
          );

    final statusLabel = isComplete
        ? 'Journey completed'
        : (hasStarted ? 'Active journey' : 'Ready to start');

    final ctaLabel = isComplete
        ? 'Repeat Next Session'
        : (hasStarted ? 'Continue Journey' : 'Start Journey');

    return Scaffold(
      backgroundColor: c.scaffold,
      body: RefreshIndicator(
        color: accent,
        edgeOffset: MediaQuery.paddingOf(context).top + 56,
        onRefresh: _load,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            TempoSliverHeader(
              title: widget.journeyName,
              showBackButton: true,
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                18,
                6,
                18,
                MediaQuery.paddingOf(context).bottom + 28,
              ),
              sliver: SliverList.list(
                children: [
                  // 1. Solid Nutrition-Style Journey Hero Deck with subtle dotted accent
                  TempoDitherWaveCard(
                    controller: _heroWaveController,
                    borderRadius: 24,
                    child: AppleCard(
                      borderRadius: 24,
                      padding: EdgeInsets.zero,
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(24),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          statusLabel,
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                            letterSpacing: -0.25,
                                          ),
                                        ),
                                        if (widget.journeySubtitle
                                            .isNotEmpty) ...[
                                          const SizedBox(height: 4),
                                          Text(
                                            widget.journeySubtitle,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: c.textSecondary,
                                              fontSize: 13.5,
                                              height: 1.38,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 14),
                                  // Animated Circular Progress Ring (single progress indicator)
                                  TweenAnimationBuilder<double>(
                                    tween: Tween<double>(
                                      begin: 0,
                                      end: (pct / 100.0).clamp(0.0, 1.0),
                                    ),
                                    duration: progressDur,
                                    curve: Curves.easeOutCubic,
                                    builder: (_, v, __) => SizedBox(
                                      width: 60,
                                      height: 60,
                                      child: Stack(
                                        alignment: Alignment.center,
                                        children: [
                                          CustomPaint(
                                            size: const Size.square(60),
                                            painter:
                                                _JourneyProgressRingPainter(
                                              progress: v,
                                              trackColor: c.divider,
                                              activeColor: c.accent,
                                            ),
                                          ),
                                          Text(
                                            '${(v * 100).round()}%',
                                            style: TextStyle(
                                              color: c.textPrimary,
                                              fontSize: 14.5,
                                              fontWeight: FontWeight.w800,
                                              letterSpacing: -0.4,
                                              fontFeatures: const [
                                                FontFeature.tabularFigures(),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Clean Hairline-Divided Metrics Trio
                              TempoHairlineStatGrid(
                                cells: [
                                  TempoStatCell(
                                    label: 'Completed',
                                    value:
                                        '$completedCount/${workouts.length}',
                                  ),
                                  TempoStatCell(
                                    label: 'Duration',
                                    value: '$totalMins',
                                    unit: 'min',
                                  ),
                                  TempoStatCell(
                                    label: 'Exercises',
                                    value: '$totalExercises',
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // Morph-Anchored Bouncy Primary CTA (unified Tempo Orange)
                              KeyedSubtree(
                                key: _ctaButtonKey,
                                child: TempoBouncyButton(
                                  height: 52,
                                  onPressed:
                                      _loading ? null : _startOrSelectJourney,
                                  child: Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.center,
                                    children: [
                                      const Icon(
                                        Icons.play_arrow_rounded,
                                        color: Colors.white,
                                        size: 20,
                                      ),
                                      const SizedBox(width: 6),
                                      Text(ctaLabel),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // 2. Workouts Section Header
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                    child: Row(
                      children: [
                        Text(
                          'Workouts',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 18.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${workouts.length} ${workouts.length == 1 ? 'session' : 'sessions'}',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),

                  // 3. Individual Liquid Glass Workout Session Cards (1:1 morph)
                  ...List.generate(workouts.length, (idx) {
                    final w = workouts[idx];
                    final done = _completedIds.contains(w.id);
                    final isNext =
                        (hasStarted && nextId == w.id && !done) ||
                        (!hasStarted && idx == 0 && !done);

                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Builder(
                        builder: (cardCtx) => _JourneyWorkoutCard(
                          index: idx + 1,
                          workout: w,
                          accent: accent,
                          isCompleted: done,
                          isNext: isNext,
                          onTap: () async {
                            HapticFeedback.selectionClick();
                            await pushTempoMorphRoute<void>(
                              context: context,
                              sourceContext: cardCtx,
                              sourceBorderRadius: 24,
                              builder: (_) => WorkoutDetailScreen(workout: w),
                            );
                            if (mounted) _load();
                          },
                        ),
                      ),
                    );
                  }),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _JourneyWorkoutCard extends StatelessWidget {
  final int index;
  final Workout workout;
  final Color accent;
  final bool isCompleted;
  final bool isNext;
  final VoidCallback onTap;

  const _JourneyWorkoutCard({
    required this.index,
    required this.workout,
    required this.accent,
    required this.isCompleted,
    required this.isNext,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final numStr = index.toString().padLeft(2, '0');

    return AppleCard(
      borderRadius: 22,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
      onTap: onTap,
      child: Row(
        children: [
          // Circular Step / Checkmark Medallion (borderless)
          AnimatedContainer(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isCompleted
                  ? c.textPrimary
                  : (isNext ? c.accentSoft : c.searchBg),
            ),
            child: Center(
              child: isCompleted
                  ? Icon(
                      Icons.check_rounded,
                      color: c.card,
                      size: 18,
                    )
                  : Text(
                      numStr,
                      style: TextStyle(
                        color: isNext
                            ? (c.isDark ? c.accent : const Color(0xFFB94000))
                            : c.textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
            ),
          ),
          const SizedBox(width: 13),

          // Title & Single Typographic Metadata Line (no tag-pill soup)
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  workout.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.25,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  '${workout.duration} · ${workout.exerciseList.length} exercises · ${workout.level}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Icon(
            isNext ? Icons.play_arrow_rounded : Icons.chevron_right_rounded,
            size: 20,
            color: isNext ? c.accent : c.textTertiary,
          ),
        ],
      ),
    );
  }
}

class _JourneyProgressRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color activeColor;

  const _JourneyProgressRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    const stroke = 5.5;
    final radius = (size.width - stroke) * 0.5;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke,
    );

    final sweep = 2 * math.pi * progress.clamp(0.0, 1.0);
    if (sweep > 0.001) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi / 2,
        sweep,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _JourneyProgressRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}
