import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workout_model.dart';
import '../theme/app_colors.dart';
import 'liquid_glass_surface.dart';
import 'tempo_liquid_video_player.dart';
import 'tempo_sliver_header.dart';

/// Tactile slide-to-confirm pill with a clean solid track (zero washed-out
/// translucent tinted backgrounds) and a solid accent thumb + fill trail.
class TempoSlideActionBar extends StatefulWidget {
  final String label;
  final IconData icon;
  final Color accentColor;
  final VoidCallback onConfirmed;
  final double height;
  final bool recessedTrack;

  const TempoSlideActionBar({
    super.key,
    required this.label,
    required this.icon,
    required this.accentColor,
    required this.onConfirmed,
    this.height = 54,
    this.recessedTrack = false,
  });

  @override
  State<TempoSlideActionBar> createState() => _TempoSlideActionBarState();
}

class _TempoSlideActionBarState extends State<TempoSlideActionBar>
    with SingleTickerProviderStateMixin {
  double _progress = 0.0;
  bool _armed = false;
  bool _dragging = false;
  double _grabOffsetX = 0.0;
  late final AnimationController _resetController;
  double _resetStart = 0.0;

  @override
  void initState() {
    super.initState();
    _resetController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    )..addListener(() {
        setState(() {
          _progress = _resetStart *
              (1.0 - Curves.easeOutCubic.transform(_resetController.value));
        });
      });
  }

  @override
  void dispose() {
    _resetController.dispose();
    super.dispose();
  }

  void _animateBack() {
    _armed = false;
    _dragging = false;
    _resetStart = _progress;
    _resetController.forward(from: 0);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final knobSize = widget.height - 8;
    final trackColor = widget.recessedTrack ? c.searchBg : c.card;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxTravel =
            (constraints.maxWidth - knobSize - 8).clamp(1.0, 1000.0);
        final knobLeft = 4.0 + (maxTravel * _progress);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (details) {
            _resetController.stop();
            // Only begin dragging when starting near the circular thumb
            final touchX = details.localPosition.dx;
            final thumbCenterX = knobLeft + knobSize / 2;
            if ((touchX - thumbCenterX).abs() <= knobSize * 0.9) {
              _dragging = true;
              _grabOffsetX = touchX - knobLeft;
              HapticFeedback.selectionClick();
            } else {
              _dragging = false;
            }
          },
          onHorizontalDragUpdate: (details) {
            if (!_dragging) return;
            final desiredLeft = details.localPosition.dx - _grabOffsetX;
            final next = ((desiredLeft - 4.0) / maxTravel).clamp(0.0, 1.0);
            final nowArmed = next >= 0.96;
            if (nowArmed && !_armed) {
              HapticFeedback.mediumImpact();
            } else if (!nowArmed && _armed) {
              HapticFeedback.selectionClick();
            }
            setState(() {
              _progress = nowArmed ? 1.0 : next;
              _armed = nowArmed;
            });
          },
          onHorizontalDragEnd: (_) {
            if (!_dragging) return;
            if (_armed) {
              HapticFeedback.heavyImpact();
              widget.onConfirmed();
            }
            _animateBack();
          },
          onHorizontalDragCancel: () {
            if (_dragging) {
              _animateBack();
            }
          },
          child: Container(
            height: widget.height,
            decoration: BoxDecoration(
              color: trackColor,
              borderRadius: BorderRadius.circular(999),
              boxShadow: widget.recessedTrack
                  ? null
                  : [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: c.isDark ? 0.28 : 0.06,
                        ),
                        blurRadius: 16,
                        offset: const Offset(0, 5),
                      ),
                    ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  // Solid accent trail that cleanly grows behind the thumb while dragging
                  if (_progress > 0.005)
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: (knobLeft + knobSize + 4)
                          .clamp(knobSize + 8, constraints.maxWidth),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: widget.accentColor,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  // Crisp centered label on solid track (switches to "Release to confirm" when armed)
                  if (_armed)
                    Padding(
                      padding: EdgeInsets.only(right: knobSize + 12, left: 18),
                      child: const Text(
                        'Release to confirm',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.15,
                        ),
                      ),
                    )
                  else
                    Opacity(
                      opacity: (1.0 - _progress * 1.45).clamp(0.0, 1.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 54),
                        child: Text(
                          widget.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.15,
                          ),
                        ),
                      ),
                    ),
                  // Solid circular draggable thumb glued 1:1 to finger
                  Positioned(
                    left: knobLeft,
                    child: Container(
                      width: knobSize,
                      height: knobSize,
                      decoration: BoxDecoration(
                        color: _armed ? Colors.white : widget.accentColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.16),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Icon(
                        _armed ? CupertinoIcons.checkmark_alt : widget.icon,
                        color: _armed ? widget.accentColor : Colors.white,
                        size: 19,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Focused Pocket Personal Trainer view rendered while a workout session is live.
///
/// Navigation hierarchy:
/// - Top-left: Back (opens calm Exit / Pause / Overview sheet with slide-to-cancel).
/// - Top-center: Session state ("In progress" / "Paused" / "Rest break") + live clock.
/// - Top-right: Sound cues toggle + Exercise Queue sheet button (never kicks you out).
/// - Progress strip: Tappable segments to inspect or jump between exercises.
/// - Active exercise header: Previous (<) and Next (>) arrows flanking the exercise name.
/// - Bottom thumb-zone: Pause/Resume on left + primary Done / Complete Workout on right.
class WorkoutGuidedStage extends StatelessWidget {
  final Workout workout;
  final List<Exercise> exercises;
  final int focusedIndex;
  final Set<int> verifiedIndices;
  final Map<int, String> loggedSetChips;
  final bool isRunning;
  final int sessionElapsedSeconds;
  final int exerciseRemainingSeconds;
  final int exerciseTotalSeconds;
  final int restRemainingSeconds;
  final int restTotalSeconds;
  final Exercise? lastCompletedExercise;
  final int? lastCompletedIndex;
  final Exercise? nextUpExercise;
  final bool isSaving;
  final String? Function(Exercise exercise) resolveVideoAsset;
  final VoidCallback onBackPressed;
  final VoidCallback onTogglePause;
  final VoidCallback onOpenQueueSheet;
  final ValueChanged<int> onSelectExercise;
  final VoidCallback onCompleteFocusedExercise;
  final VoidCallback onCompleteWorkout;
  final VoidCallback onAddRest15s;
  final VoidCallback onSkipRest;
  final void Function(int index, Exercise exercise) onQuickLogExercise;

  const WorkoutGuidedStage({
    super.key,
    required this.workout,
    required this.exercises,
    required this.focusedIndex,
    required this.verifiedIndices,
    required this.loggedSetChips,
    required this.isRunning,
    required this.sessionElapsedSeconds,
    required this.exerciseRemainingSeconds,
    required this.exerciseTotalSeconds,
    required this.restRemainingSeconds,
    required this.restTotalSeconds,
    required this.lastCompletedExercise,
    required this.lastCompletedIndex,
    required this.nextUpExercise,
    required this.isSaving,
    required this.resolveVideoAsset,
    required this.onBackPressed,
    required this.onTogglePause,
    required this.onOpenQueueSheet,
    required this.onSelectExercise,
    required this.onCompleteFocusedExercise,
    required this.onCompleteWorkout,
    required this.onAddRest15s,
    required this.onSkipRest,
    required this.onQuickLogExercise,
  });

  String _fmt(int sec) {
    final safe = sec.clamp(0, 86400);
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final topPad = MediaQuery.paddingOf(context).top;
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final inRest = restRemainingSeconds > 0;
    final safeIndex =
        focusedIndex.clamp(0, (exercises.length - 1).clamp(0, 999));
    final currentExercise = exercises.isNotEmpty ? exercises[safeIndex] : null;
    final allExercisesDone =
        verifiedIndices.length >= exercises.length && exercises.isNotEmpty;

    final statusLabel = inRest
        ? 'Rest break'
        : (isRunning ? 'In progress' : 'Paused');
    final statusColor = inRest
        ? const Color(0xFF34C759)
        : (isRunning ? const Color(0xFF34C759) : c.accent);

    return Padding(
      padding: EdgeInsets.fromLTRB(18, topPad + 10, 18, bottomPad + 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Symmetric Top Bar: Back (left) | Floating Dynamic Capsule Pill (center) | Queue (right)
          SizedBox(
            height: 44,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Align(
                  alignment: Alignment.centerLeft,
                  child: TempoGlassCircleButton(
                    size: 42,
                    tooltip: 'Session menu',
                    onPressed: onBackPressed,
                    icon: Icon(
                      CupertinoIcons.chevron_left,
                      size: 20,
                      color: c.textPrimary,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 52),
                  child: Container(
                    height: 40,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: c.card,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(
                        color: c.isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.05),
                        width: 0.8,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(
                            alpha: c.isDark ? 0.24 : 0.05,
                          ),
                          blurRadius: 12,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: statusColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Text(
                            statusLabel,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.15,
                            ),
                          ),
                          Container(
                            width: 1,
                            height: 13,
                            margin: const EdgeInsets.symmetric(horizontal: 9),
                            color: c.divider,
                          ),
                          Text(
                            _fmt(sessionElapsedSeconds),
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: c.searchBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              '${verifiedIndices.length}/${exercises.length}',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TempoGlassCircleButton(
                    size: 42,
                    tooltip: 'Exercise queue',
                    onPressed: onOpenQueueSheet,
                    icon: Icon(
                      CupertinoIcons.list_number,
                      size: 18,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),

          // 2. Interactive Segmented Progress Bar (tap any segment to jump)
          if (exercises.isNotEmpty)
            Row(
              children: List.generate(exercises.length, (i) {
                final isDone = verifiedIndices.contains(i);
                final isCurrent = i == safeIndex && !inRest;
                return Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () {
                      HapticFeedback.selectionClick();
                      onSelectExercise(i);
                    },
                    child: Padding(
                      padding: EdgeInsets.only(
                        top: 4,
                        bottom: 4,
                        right: i == exercises.length - 1 ? 0 : 5,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        height: isCurrent ? 6 : 4.5,
                        decoration: BoxDecoration(
                          color: isDone
                              ? const Color(0xFF34C759)
                              : (isCurrent
                                  ? c.accent
                                  : c.textTertiary.withValues(alpha: 0.22)),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ),
                  ),
                );
              }),
            ),
          const SizedBox(height: 12),

          // 3. Main Coaching Stage (Rest Break vs. Active Exercise)
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              switchInCurve: Curves.easeOutCubic,
              switchOutCurve: Curves.easeInCubic,
              child: inRest
                  ? _buildRestStage(
                      context: context,
                      c: c,
                      nextExercise: nextUpExercise ?? currentExercise,
                    )
                  : _buildExerciseStage(
                      context: context,
                      c: c,
                      exercise: currentExercise,
                      safeIndex: safeIndex,
                      allExercisesDone: allExercisesDone,
                    ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildExerciseStage({
    required BuildContext context,
    required AppColors c,
    required Exercise? exercise,
    required int safeIndex,
    required bool allExercisesDone,
  }) {
    final videoPath = exercise != null ? resolveVideoAsset(exercise) : null;
    final isFocusedDone = verifiedIndices.contains(safeIndex);
    final hasPrev = safeIndex > 0;
    final hasNext = safeIndex < exercises.length - 1;
    final progress = exerciseTotalSeconds > 0
        ? (1.0 - (exerciseRemainingSeconds / exerciseTotalSeconds))
            .clamp(0.0, 1.0)
        : 0.0;
    final loggedChip = loggedSetChips[safeIndex];

    return Column(
      key: ValueKey('active_${safeIndex}_${exercise?.name ?? "done"}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Looping Exercise Demo Video
                if (videoPath != null && exercise != null && !allExercisesDone)
                  TempoLiquidVideoPlayer(
                    assetPath: videoPath,
                    exerciseName: exercise.name,
                    autoPlay: true,
                    initialLooping: true,
                    borderRadius: 24,
                  )
                else
                  AppleCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 28,
                    ),
                    child: Column(
                      children: [
                        Container(
                          width: 60,
                          height: 60,
                          decoration: BoxDecoration(
                            color: (allExercisesDone
                                    ? const Color(0xFF34C759)
                                    : c.accent)
                                .withValues(alpha: 0.16),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            allExercisesDone
                                ? CupertinoIcons.checkmark_seal_fill
                                : CupertinoIcons.flame_fill,
                            color: allExercisesDone
                                ? const Color(0xFF34C759)
                                : c.accent,
                            size: 30,
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          allExercisesDone
                              ? 'Every exercise completed'
                              : workout.title,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 16),

                // Exercise Switcher Row: Previous (<) | Exercise Name & Step | Next (>)
                if (exercise != null && !allExercisesDone) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      _ExerciseNavButton(
                        icon: CupertinoIcons.chevron_left,
                        enabled: hasPrev,
                        tooltip: 'Previous exercise',
                        onTap: hasPrev
                            ? () {
                                HapticFeedback.selectionClick();
                                onSelectExercise(safeIndex - 1);
                              }
                            : null,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          children: [
                            if (isFocusedDone) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF34C759).withValues(
                                    alpha: c.isDark ? 0.20 : 0.12,
                                  ),
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'COMPLETED',
                                  style: TextStyle(
                                    color: Color(0xFF34C759),
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.6,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                            ],
                            Text(
                              exercise.name,
                              textAlign: TextAlign.center,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 21,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.4,
                                height: 1.15,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      _ExerciseNavButton(
                        icon: CupertinoIcons.chevron_right,
                        enabled: hasNext,
                        tooltip: 'Next exercise',
                        onTap: hasNext
                            ? () {
                                HapticFeedback.selectionClick();
                                onSelectExercise(safeIndex + 1);
                              }
                            : null,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Clean Centered Countdown Card + Tactile Full-Width Log Sets Bar
                  AppleCard(
                    borderRadius: 24,
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 16),
                    child: Column(
                      children: [
                        Text(
                          isRunning ? 'TIME REMAINING' : 'PAUSED',
                          style: TextStyle(
                            color: isRunning ? c.textTertiary : c.accent,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          _fmt(exerciseRemainingSeconds),
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 50,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -1.4,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: progress,
                            minHeight: 7,
                            backgroundColor: c.accent
                                .withValues(alpha: c.isDark ? 0.18 : 0.12),
                            valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                          ),
                        ),
                        const SizedBox(height: 16),
                        GestureDetector(
                          onTap: () => onQuickLogExercise(safeIndex, exercise),
                          child: Container(
                            height: 46,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: c.searchBg,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 28,
                                  height: 28,
                                  decoration: BoxDecoration(
                                    color: loggedChip != null
                                        ? const Color(0xFF34C759)
                                        : c.accent,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    loggedChip != null
                                        ? CupertinoIcons.checkmark_alt
                                        : Icons.fitness_center_rounded,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Text(
                                    loggedChip != null
                                        ? 'Logged  $loggedChip'
                                        : 'Log sets & weight',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                Icon(
                                  CupertinoIcons.chevron_right,
                                  size: 15,
                                  color: c.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Clean 1-Handed Bottom Controls: Pause / Resume + Done / Complete Workout
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TempoLiquidButton(
                primary: false,
                height: 54,
                borderRadius: 999,
                onPressed: onTogglePause,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      isRunning
                          ? CupertinoIcons.pause_fill
                          : CupertinoIcons.play_fill,
                      size: 17,
                      color: c.textPrimary,
                    ),
                    const SizedBox(width: 7),
                    Text(
                      isRunning ? 'Pause' : 'Resume',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 3,
              child: allExercisesDone
                  ? TempoBouncyButton(
                      height: 54,
                      onPressed: isSaving ? null : onCompleteWorkout,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(
                            CupertinoIcons.checkmark_circle_fill,
                            size: 19,
                            color: Colors.white,
                          ),
                          const SizedBox(width: 7),
                          Flexible(
                            child: Text(
                              isSaving ? 'Saving...' : 'Complete Workout',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : (isFocusedDone
                      ? TempoLiquidButton(
                          primary: false,
                          height: 54,
                          borderRadius: 999,
                          onPressed: hasNext
                              ? () => onSelectExercise(safeIndex + 1)
                              : onOpenQueueSheet,
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              const Icon(
                                CupertinoIcons.checkmark_circle_fill,
                                size: 18,
                                color: Color(0xFF34C759),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                hasNext ? 'Next Exercise' : 'View Queue',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        )
                      : _LiquidFillMarkDoneButton(
                          exerciseKey: '${safeIndex}_${exercise?.name ?? ""}',
                          remainingSeconds: exerciseRemainingSeconds,
                          totalSeconds: exerciseTotalSeconds,
                          isReady: progress >= 0.995,
                          isRunning: isRunning,
                          readyLabel:
                              verifiedIndices.length >= exercises.length - 1
                                  ? 'Finish Last'
                                  : 'Mark Done',
                          fillingLabel:
                              verifiedIndices.length >= exercises.length - 1
                                  ? 'Finish Last'
                                  : 'Mark Done',
                          accentColor: c.accent,
                          onPressed: onCompleteFocusedExercise,
                        )),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildRestStage({
    required BuildContext context,
    required AppColors c,
    required Exercise? nextExercise,
  }) {
    final restProgress = restTotalSeconds > 0
        ? (restRemainingSeconds / restTotalSeconds).clamp(0.0, 1.0)
        : 0.0;
    const restGreen = Color(0xFF34C759);

    return Column(
      key: const ValueKey('rest_stage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Calm Rest Countdown Card
                AppleCard(
                  borderRadius: 26,
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  child: Column(
                    children: [
                      Text(
                        'Catch your breath',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 16),
                      SizedBox(
                        width: 152,
                        height: 152,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            SizedBox.expand(
                              child: CircularProgressIndicator(
                                value: restProgress,
                                strokeWidth: 10,
                                strokeCap: StrokeCap.round,
                                backgroundColor: restGreen.withValues(
                                  alpha: c.isDark ? 0.18 : 0.13,
                                ),
                                valueColor: const AlwaysStoppedAnimation<Color>(
                                  restGreen,
                                ),
                              ),
                            ),
                            Text(
                              _fmt(restRemainingSeconds),
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 40,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -1.0,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          TempoLiquidButton(
                            primary: false,
                            height: 44,
                            borderRadius: 999,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            onPressed: onAddRest15s,
                            child: Text(
                              '+15s',
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (lastCompletedExercise != null &&
                              lastCompletedIndex != null) ...[
                            const SizedBox(width: 10),
                            TempoLiquidButton(
                              primary: false,
                              height: 44,
                              borderRadius: 999,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              onPressed: () => onQuickLogExercise(
                                lastCompletedIndex!,
                                lastCompletedExercise!,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    loggedSetChips[lastCompletedIndex!] != null
                                        ? CupertinoIcons.checkmark_circle_fill
                                        : CupertinoIcons.square_pencil,
                                    size: 16,
                                    color:
                                        loggedSetChips[lastCompletedIndex!] !=
                                                null
                                            ? const Color(0xFF34C759)
                                            : c.accent,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    loggedSetChips[lastCompletedIndex!] ??
                                        'Log weight & reps',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // Up Next Preview Card (tappable to open queue)
                if (nextExercise != null)
                  GestureDetector(
                    onTap: onOpenQueueSheet,
                    child: AppleCard(
                      borderRadius: 22,
                      padding: const EdgeInsets.all(18),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'UP NEXT',
                                  style: TextStyle(
                                    color: c.accent,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.7,
                                  ),
                                ),
                                const SizedBox(height: 5),
                                Text(
                                  nextExercise.name,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 17.5,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                if (nextExercise.description.isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    nextExercise.description,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Icon(
                            CupertinoIcons.chevron_right,
                            size: 16,
                            color: c.textTertiary,
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),

        // Tactile Slide to Skip Rest
        TempoSlideActionBar(
          label: 'Slide to skip rest',
          icon: CupertinoIcons.forward_fill,
          accentColor: c.accent,
          height: 54,
          onConfirmed: onSkipRest,
        ),
      ],
    );
  }
}

class _ExerciseNavButton extends StatelessWidget {
  final IconData icon;
  final bool enabled;
  final String tooltip;
  final VoidCallback? onTap;

  const _ExerciseNavButton({
    required this.icon,
    required this.enabled,
    required this.tooltip,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: enabled ? 1.0 : 0.30,
          child: Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: c.searchBg,
              shape: BoxShape.circle,
              border: Border.all(
                color: c.isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.05),
                width: 0.8,
              ),
            ),
            child: Icon(
              icon,
              size: 18,
              color: c.textPrimary,
            ),
          ),
        ),
      ),
    );
  }
}

/// Impeller-safe liquid-filling CTA pill that fills continuously at 120Hz from
/// left to right over the exercise's remaining duration (zero 1-second stutter),
/// freezing cleanly on Pause and playing a spring pop + glossy sheen sweep at 100%.
class _LiquidFillMarkDoneButton extends StatefulWidget {
  final String exerciseKey;
  final int remainingSeconds;
  final int totalSeconds;
  final bool isReady;
  final bool isRunning;
  final String readyLabel;
  final String fillingLabel;
  final Color accentColor;
  final VoidCallback onPressed;

  const _LiquidFillMarkDoneButton({
    required this.exerciseKey,
    required this.remainingSeconds,
    required this.totalSeconds,
    required this.isReady,
    required this.isRunning,
    required this.readyLabel,
    required this.fillingLabel,
    required this.accentColor,
    required this.onPressed,
  });

  @override
  State<_LiquidFillMarkDoneButton> createState() =>
      _LiquidFillMarkDoneButtonState();
}

class _LiquidFillMarkDoneButtonState extends State<_LiquidFillMarkDoneButton>
    with TickerProviderStateMixin {
  late final AnimationController _fillController;
  late final AnimationController _unlockController;
  bool _pressed = false;

  double get _discreteProgress {
    if (widget.totalSeconds <= 0) return 0.0;
    return (1.0 - (widget.remainingSeconds / widget.totalSeconds))
        .clamp(0.0, 1.0);
  }

  @override
  void initState() {
    super.initState();
    _fillController = AnimationController(
      vsync: this,
      value: _discreteProgress,
    );
    _unlockController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 780),
    );
    _syncContinuousFill(resetToDiscrete: true);
  }

  void _syncContinuousFill({required bool resetToDiscrete}) {
    if (resetToDiscrete) {
      _fillController.stop();
      _fillController.value = _discreteProgress;
    }

    if (widget.isReady || widget.remainingSeconds <= 0) {
      _fillController.stop();
      _fillController.value = 1.0;
      return;
    }

    if (!widget.isRunning) {
      _fillController.stop();
      return;
    }

    // Re-sync gently only if drift exceeds 1.2 seconds (e.g. app backgrounded)
    final expectedProgress = _discreteProgress;
    final driftSeconds =
        ((_fillController.value - expectedProgress).abs()) * widget.totalSeconds;
    if (driftSeconds > 1.25) {
      _fillController.value = expectedProgress;
    }

    if (!_fillController.isAnimating) {
      final remMs = math.max(
        100,
        ((1.0 - _fillController.value) * widget.totalSeconds * 1000).round(),
      );
      _fillController.animateTo(
        1.0,
        duration: Duration(milliseconds: remMs),
        curve: Curves.linear,
      );
    }
  }

  @override
  void didUpdateWidget(covariant _LiquidFillMarkDoneButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    final switchedExercise = oldWidget.exerciseKey != widget.exerciseKey ||
        oldWidget.totalSeconds != widget.totalSeconds;
    final runningChanged = oldWidget.isRunning != widget.isRunning;

    if (switchedExercise) {
      _syncContinuousFill(resetToDiscrete: true);
    } else if (runningChanged ||
        widget.isReady != oldWidget.isReady ||
        !_fillController.isAnimating) {
      _syncContinuousFill(resetToDiscrete: false);
    }

    if (widget.isReady && !oldWidget.isReady) {
      HapticFeedback.mediumImpact();
      _unlockController.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _fillController.dispose();
    _unlockController.dispose();
    super.dispose();
  }

  Widget _buildLabel({required Color color}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.isReady) ...[
          Icon(
            CupertinoIcons.checkmark_alt,
            size: 18,
            color: color,
          ),
          const SizedBox(width: 7),
        ],
        Flexible(
          child: Text(
            widget.isReady ? widget.readyLabel : widget.fillingLabel,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: color,
              fontSize: 15.5,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.15,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final accent = widget.accentColor;
    // Solid neutral base (matches solid buttons across Tempo, zero cheap pale tint)
    final solidBase =
        c.isDark ? const Color(0xFF26262C) : const Color(0xFF1F2024);

    return GestureDetector(
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: AnimatedBuilder(
        animation: Listenable.merge([
          _fillController,
          _unlockController,
        ]),
        builder: (context, _) {
          final fill = _fillController.value.clamp(0.0, 1.0);
          // Smooth, continuous gentle wave motion tied directly to elapsed seconds
          final elapsedSeconds = fill * math.max(1, widget.totalSeconds);
          final wavePhase = elapsedSeconds * math.pi * 1.15;
          final u = _unlockController.value;
          final unlockPop = u > 0 && u < 1
              ? 1.0 + math.sin(u * math.pi) * 0.055 * (1.0 - u * 0.35)
              : 1.0;
          final tapScale = _pressed ? 0.96 : 1.0;
          final scale = unlockPop * tapScale;

          return Transform.scale(
            scale: scale,
            child: Container(
              height: 54,
              decoration: BoxDecoration(
                color: solidBase,
                borderRadius: BorderRadius.circular(999),
                boxShadow: [
                  BoxShadow(
                    color: (widget.isReady ? accent : Colors.black).withValues(
                      alpha: widget.isReady
                          ? (0.28 +
                              (u > 0 && u < 1
                                  ? math.sin(u * math.pi) * 0.22
                                  : 0.0))
                          : (c.isDark ? 0.28 : 0.12),
                    ),
                    blurRadius: 14,
                    offset: const Offset(0, 5),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. Solid left-to-right liquid Tempo Orange fill wave
                    if (fill > 0.002)
                      ClipPath(
                        clipper: _LiquidFillWaveClipper(
                          progress: fill,
                          wavePhase: wavePhase,
                          isFull: widget.isReady && fill >= 0.995,
                        ),
                        child: ColoredBox(color: accent),
                      ),

                    // 2. Crisp pure-white label (always sharp over both solid charcoal & solid orange)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        child: _buildLabel(color: Colors.white),
                      ),
                    ),

                    // 3. Unlock celebration glossy sheen sweep when reaching 100%
                    if (u > 0 && u < 1)
                      IgnorePointer(
                        child: LayoutBuilder(
                          builder: (ctx, box) {
                            final sweepX = (u * 2.2 - 0.6) * box.maxWidth;
                            return Transform.translate(
                              offset: Offset(sweepX, 0),
                              child: Container(
                                width: box.maxWidth * 0.42,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.white.withValues(alpha: 0.0),
                                      Colors.white.withValues(alpha: 0.42),
                                      Colors.white.withValues(alpha: 0.0),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _LiquidFillWaveClipper extends CustomClipper<Path> {
  final double progress;
  final double wavePhase;
  final bool isFull;

  const _LiquidFillWaveClipper({
    required this.progress,
    required this.wavePhase,
    required this.isFull,
  });

  @override
  Path getClip(Size size) {
    if (isFull || progress >= 0.999) {
      return Path()..addRect(Offset.zero & size);
    }

    final baseX = (size.width * progress).clamp(0.0, size.width);
    // Smooth wave amplitude that tapers softly to zero near 0% and 100%
    final edgeDamp = math.sin(progress.clamp(0.0, 1.0) * math.pi);
    final amp = (5.5 * edgeDamp).clamp(0.0, 6.0);

    final path = Path()..moveTo(0, 0);
    path.lineTo(baseX, 0);

    const steps = 14;
    for (int i = 1; i <= steps; i++) {
      final t = i / steps;
      final y = size.height * t;
      final waveX = baseX + math.sin(t * math.pi * 2.2 + wavePhase) * amp;
      path.lineTo(waveX.clamp(0.0, size.width), y);
    }

    path
      ..lineTo(0, size.height)
      ..close();
    return path;
  }

  @override
  bool shouldReclip(covariant _LiquidFillWaveClipper oldClipper) =>
      oldClipper.progress != progress ||
      oldClipper.wavePhase != wavePhase ||
      oldClipper.isFull != isFull;
}
