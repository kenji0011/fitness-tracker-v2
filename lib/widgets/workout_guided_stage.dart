import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';

import '../models/workout_model.dart';
import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';
import 'liquid_glass_surface.dart';
import 'tempo_liquid_video_player.dart';
import 'tempo_sliver_header.dart';
import 'workout_guide_pose_player.dart';

/// Tactile 120Hz spring-physics slide-to-confirm pill with:
/// - Smooth magnetic arming threshold (`>= 0.88`) with animated thumb/icon morph
/// - Velocity-reactive thumb stretch while sliding & gentle idle label shimmer
/// - Real `SpringSimulation` post-release return inheriting fling velocity on cancel
/// - Dedicated post-release lock-and-bloom confirmation animation on confirm
///   (never awkwardly snaps the thumb back to the left while dismissing)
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
    with TickerProviderStateMixin {
  static const double _armThreshold = 0.88;

  late final AnimationController _slideController;
  late final AnimationController _armController;
  late final AnimationController _confirmController;
  late final AnimationController _shimmerController;

  bool _armed = false;
  bool _dragging = false;
  bool _downOnThumb = false;
  bool _confirming = false;
  double _grabOffsetX = 0.0;
  double _dragVelocityStretch = 0.0;
  Timer? _confirmCallbackTimer;
  Timer? _postConfirmResetTimer;

  double get _progress => _slideController.value.clamp(0.0, 1.0);

  @override
  void initState() {
    super.initState();
    _slideController = AnimationController.unbounded(vsync: this, value: 0.0);
    _armController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 150),
      value: 0.0,
    );
    _confirmController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
      value: 0.0,
    );
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 2400),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncShimmerLoop();
  }

  void _syncShimmerLoop() {
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    if (reduced || _dragging || _confirming) {
      if (_shimmerController.isAnimating) {
        _shimmerController.stop();
        _shimmerController.value = 0.0;
      }
    } else if (!_shimmerController.isAnimating) {
      _shimmerController.repeat();
    }
  }

  @override
  void dispose() {
    _confirmCallbackTimer?.cancel();
    _postConfirmResetTimer?.cancel();
    _slideController.dispose();
    _armController.dispose();
    _confirmController.dispose();
    _shimmerController.dispose();
    super.dispose();
  }

  void _springBack({double normalizedVelocity = 0.0}) {
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    _armed = false;
    _dragging = false;
    _dragVelocityStretch = 0.0;
    _armController.animateTo(
      0.0,
      duration: reduced
          ? Duration.zero
          : TempoAnimationSpeedService.instance
              .scale(const Duration(milliseconds: 140)),
      curve: Curves.easeOutCubic,
    );

    if (reduced || _slideController.value <= 0.002) {
      _slideController.stop();
      _slideController.value = 0.0;
      _syncShimmerLoop();
      if (mounted) setState(() {});
      return;
    }

    // Real SpringSimulation carrying release velocity smoothly back to 0.0
    final speedFactor = (TempoAnimationSpeedService.instance
                .scale(const Duration(milliseconds: 1000))
                .inMilliseconds /
            1000.0)
        .clamp(0.5, 1.5);
    final stiffness = (320.0 / (speedFactor * speedFactor)).clamp(180.0, 560.0);
    final damping = (2.0 * math.sqrt(stiffness) * 0.86);
    final clampedVel = normalizedVelocity.clamp(-3.2, 1.4);
    final sim = SpringSimulation(
      SpringDescription(mass: 1.0, stiffness: stiffness, damping: damping),
      _slideController.value.clamp(0.0, 1.0),
      0.0,
      clampedVel,
      tolerance: const Tolerance(distance: 0.001, velocity: 0.01),
    );
    _slideController.animateWith(sim).whenCompleteOrCancel(() {
      if (mounted && !_dragging && !_confirming) {
        _slideController.value = 0.0;
        _syncShimmerLoop();
      }
    });
    if (mounted) setState(() {});
  }

  void _triggerConfirmed() {
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    _confirmCallbackTimer?.cancel();
    _postConfirmResetTimer?.cancel();

    setState(() {
      _dragging = false;
      _armed = true;
      _confirming = true;
      _dragVelocityStretch = 0.0;
    });
    _syncShimmerLoop();
    HapticFeedback.heavyImpact();

    if (reduced) {
      _slideController.value = 1.0;
      _armController.value = 1.0;
      _confirmController.value = 1.0;
      widget.onConfirmed();
      _scheduleIdleResetIfStillMounted();
      return;
    }

    final confirmDur = TempoAnimationSpeedService.instance
        .scale(const Duration(milliseconds: 230));
    final lockDur = TempoAnimationSpeedService.instance
        .scale(const Duration(milliseconds: 90));

    _slideController.animateTo(
      1.0,
      duration: lockDur,
      curve: Curves.easeOutCubic,
    );
    _armController.animateTo(
      1.0,
      duration: lockDur,
      curve: Curves.easeOutCubic,
    );
    _confirmController
      ..duration = confirmDur
      ..forward(from: 0.0);

    // Fire callback right as the confirmation bloom lands so sheets/rest stages
    // transition cleanly while the confirmed accent capsule is locked at 100%.
    final fireDelay = Duration(
      milliseconds: (confirmDur.inMilliseconds * 0.88).round().clamp(90, 260),
    );
    _confirmCallbackTimer = Timer(fireDelay, () {
      if (!mounted) return;
      widget.onConfirmed();
      _scheduleIdleResetIfStillMounted();
    });
  }

  void _scheduleIdleResetIfStillMounted() {
    _postConfirmResetTimer?.cancel();
    _postConfirmResetTimer = Timer(const Duration(milliseconds: 520), () {
      if (!mounted) return;
      setState(() {
        _confirming = false;
        _armed = false;
        _dragging = false;
      });
      _confirmController.value = 0.0;
      _armController.value = 0.0;
      _slideController.value = 0.0;
      _syncShimmerLoop();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    final knobSize = widget.height - 8;
    final trackColor = widget.recessedTrack ? c.searchBg : c.card;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxTravel =
            (constraints.maxWidth - knobSize - 8).clamp(1.0, 1000.0);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragDown: (details) {
            if (_confirming) {
              _downOnThumb = false;
              return;
            }
            final knobLeft = 4.0 + (maxTravel * _progress);
            final touchX = details.localPosition.dx;
            final thumbCenterX = knobLeft + knobSize / 2;
            if ((touchX - thumbCenterX).abs() <= knobSize * 1.15) {
              _downOnThumb = true;
              _grabOffsetX = (touchX - knobLeft).clamp(0.0, knobSize);
            } else {
              _downOnThumb = false;
            }
          },
          onHorizontalDragStart: (details) {
            if (_confirming) return;
            _slideController.stop();
            final knobLeft = 4.0 + (maxTravel * _progress);
            final touchX = details.localPosition.dx;
            final thumbCenterX = knobLeft + knobSize / 2;
            if (_downOnThumb ||
                (touchX - thumbCenterX).abs() <= knobSize * 1.15) {
              _dragging = true;
              if (!_downOnThumb) {
                _grabOffsetX = (touchX - knobLeft).clamp(0.0, knobSize);
              }
              _syncShimmerLoop();
              HapticFeedback.selectionClick();
              setState(() {});
            } else {
              _dragging = false;
            }
          },
          onHorizontalDragUpdate: (details) {
            if (!_dragging || _confirming) return;
            final desiredLeft = details.localPosition.dx - _grabOffsetX;
            final raw = ((desiredLeft - 4.0) / maxTravel).clamp(0.0, 1.0);
            // Smooth magnetic pull into full lock once past arm threshold
            final visualProgress = raw >= _armThreshold
                ? (raw +
                        (1.0 - raw) *
                            ((raw - _armThreshold) / (1.0 - _armThreshold))
                                .clamp(0.0, 1.0) *
                            0.65)
                    .clamp(0.0, 1.0)
                : raw;
            final nowArmed = raw >= _armThreshold;
            if (nowArmed && !_armed) {
              HapticFeedback.mediumImpact();
              _armController.animateTo(
                1.0,
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 140),
                curve: Curves.easeOutCubic,
              );
            } else if (!nowArmed && _armed) {
              HapticFeedback.selectionClick();
              _armController.animateTo(
                0.0,
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 130),
                curve: Curves.easeOutCubic,
              );
            }

            final dx = details.delta.dx;
            final nextStretch = reduced
                ? 0.0
                : (dx.abs() / 22.0).clamp(0.0, 0.075);

            _slideController.value = visualProgress;
            setState(() {
              _armed = nowArmed;
              _dragVelocityStretch =
                  ui.lerpDouble(_dragVelocityStretch, nextStretch, 0.35)!;
            });
          },
          onHorizontalDragEnd: (details) {
            if (!_dragging || _confirming) return;
            final velNorm = (details.primaryVelocity ?? 0.0) / maxTravel;
            // Allow brisk forward fling near the end to complete naturally
            final flingConfirmed =
                _armed || (_progress >= 0.78 && velNorm >= 2.2);
            if (flingConfirmed) {
              _triggerConfirmed();
            } else {
              _springBack(normalizedVelocity: velNorm);
            }
          },
          onHorizontalDragCancel: () {
            if (_dragging && !_confirming) {
              _springBack();
            }
          },
          child: AnimatedBuilder(
            animation: Listenable.merge([
              _slideController,
              _armController,
              _confirmController,
              _shimmerController,
            ]),
            builder: (context, _) {
              final progress = _progress;
              final armT = Curves.easeOutCubic.transform(
                _armController.value.clamp(0.0, 1.0),
              );
              final confirmT = _confirmController.value.clamp(0.0, 1.0);
              final confirmEase = Curves.easeOutCubic.transform(confirmT);

              // Subtle celebratory pill bloom when confirmed (peaks gently at mid-confirm)
              final confirmPop = _confirming && !reduced
                  ? 1.0 + math.sin(confirmT * math.pi) * 0.026
                  : 1.0;

              final knobLeft = 4.0 + (maxTravel * progress);
              final trailWidth = _confirming
                  ? constraints.maxWidth
                  : (knobLeft + knobSize + 4)
                      .clamp(knobSize + 8, constraints.maxWidth);

              // Smooth resting label fade & slight right drift
              final restLabelOpacity =
                  ((1.0 - progress * 1.65) * (1.0 - confirmEase))
                      .clamp(0.0, 1.0);
              final restLabelDx = progress * 18.0;

              // Smooth armed label crossfade (hides once confirmed bloom takes over)
              final armedLabelOpacity =
                  (((progress - 0.72) / 0.22).clamp(0.0, 1.0) *
                          (1.0 - confirmEase * 1.6))
                      .clamp(0.0, 1.0);

              // Thumb droplet scale + velocity stretch while dragging, fades into centered check on confirm
              final thumbScale =
                  (1.0 + 0.055 * armT) * (1.0 - confirmEase * 0.35);
              final thumbSx = thumbScale * (1.0 + _dragVelocityStretch);
              final thumbSy = thumbScale * (1.0 - _dragVelocityStretch * 0.55);
              final thumbOpacity = (1.0 - confirmEase * 1.8).clamp(0.0, 1.0);

              final thumbBg = Color.lerp(
                widget.accentColor,
                Colors.white,
                armT,
              )!;
              final thumbIconColor = Color.lerp(
                Colors.white,
                widget.accentColor,
                armT,
              )!;

              return Transform.scale(
                scale: confirmPop,
                child: Container(
                  width: double.infinity,
                  height: widget.height,
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: Color.lerp(
                        c.cardBorder,
                        widget.accentColor.withValues(alpha: 0.45),
                        math.max(armT * 0.7, confirmEase),
                      )!,
                      width: 0.9,
                    ),
                    boxShadow: widget.recessedTrack && !_confirming
                        ? null
                        : [
                            BoxShadow(
                              color: (_confirming || _armed
                                      ? widget.accentColor
                                      : Colors.black)
                                  .withValues(
                                alpha: _confirming
                                    ? 0.30
                                    : (_armed
                                        ? 0.22
                                        : (c.isDark ? 0.28 : 0.06)),
                              ),
                              blurRadius: _confirming ? 20 : 16,
                              offset: const Offset(0, 5),
                            ),
                          ],
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        // 1. Growing accent fill trail behind thumb
                        if (progress > 0.004 || _confirming)
                          Positioned(
                            left: 0,
                            top: 0,
                            bottom: 0,
                            width: trailWidth,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.centerLeft,
                                  end: Alignment.centerRight,
                                  colors: [
                                    widget.accentColor.withValues(alpha: 0.92),
                                    Color.lerp(
                                      widget.accentColor,
                                      Colors.white,
                                      0.08 * armT,
                                    )!,
                                  ],
                                ),
                                borderRadius: BorderRadius.circular(999),
                              ),
                            ),
                          ),

                        // 2. Resting label with gentle directional shimmer when idle
                        if (restLabelOpacity > 0.01)
                          Opacity(
                            opacity: restLabelOpacity,
                            child: Transform.translate(
                              offset: Offset(restLabelDx, 0),
                              child: Padding(
                                padding:
                                    const EdgeInsets.symmetric(horizontal: 54),
                                child: _ShimmerSlideLabel(
                                  text: widget.label,
                                  color: c.textPrimary,
                                  shimmerColor: c.isDark
                                      ? Colors.white
                                      : widget.accentColor,
                                  shimmerProgress:
                                      (!reduced && !_dragging && !_confirming)
                                          ? _shimmerController.value
                                          : -1.0,
                                ),
                              ),
                            ),
                          ),

                        // 3. Armed "Release to confirm" label
                        if (armedLabelOpacity > 0.01)
                          Opacity(
                            opacity: armedLabelOpacity,
                            child: Transform.translate(
                              offset: Offset(0, (1.0 - armedLabelOpacity) * 4),
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: knobSize + 12,
                                  left: 18,
                                ),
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
                              ),
                            ),
                          ),

                        // 4. Post-release centered confirmation checkmark bloom
                        if (_confirming && confirmEase > 0.05)
                          Opacity(
                            opacity: confirmEase.clamp(0.0, 1.0),
                            child: Transform.scale(
                              scale: reduced
                                  ? 1.0
                                  : Curves.easeOutBack.transform(
                                      ((confirmT - 0.12) / 0.88)
                                          .clamp(0.0, 1.0),
                                    ),
                              child: Container(
                                width: 32,
                                height: 32,
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.22),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  CupertinoIcons.checkmark_alt,
                                  color: Colors.white,
                                  size: 20,
                                ),
                              ),
                            ),
                          ),

                        // 5. Post-release confirmation sheen sweep across locked pill
                        if (_confirming && !reduced && confirmT < 0.98)
                          IgnorePointer(
                            child: Transform.translate(
                              offset: Offset(
                                (confirmT * 2.1 - 0.55) * constraints.maxWidth,
                                0,
                              ),
                              child: Container(
                                width: constraints.maxWidth * 0.36,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.white.withValues(alpha: 0.0),
                                      Colors.white.withValues(alpha: 0.36),
                                      Colors.white.withValues(alpha: 0.0),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),

                        // 6. Circular draggable thumb (morphs smoothly when armed;
                        //    dissolves cleanly into the centered check on confirm)
                        if (thumbOpacity > 0.01)
                          Positioned(
                            left: knobLeft,
                            child: Opacity(
                              opacity: thumbOpacity,
                              child: Transform(
                                alignment: Alignment.center,
                                transform: Matrix4.diagonal3Values(
                                  thumbSx,
                                  thumbSy,
                                  1.0,
                                ),
                                child: Container(
                                  width: knobSize,
                                  height: knobSize,
                                  decoration: BoxDecoration(
                                    color: thumbBg,
                                    shape: BoxShape.circle,
                                    boxShadow: [
                                      BoxShadow(
                                        color: (_armed
                                                ? widget.accentColor
                                                : Colors.black)
                                            .withValues(
                                          alpha: _armed ? 0.30 : 0.18,
                                        ),
                                        blurRadius: _armed ? 14 : 10,
                                        offset: const Offset(0, 3),
                                      ),
                                    ],
                                  ),
                                  child: Stack(
                                    alignment: Alignment.center,
                                    children: [
                                      Opacity(
                                        opacity: (1.0 - armT).clamp(0.0, 1.0),
                                        child: Transform.scale(
                                          scale: 1.0 - 0.25 * armT,
                                          child: Icon(
                                            widget.icon,
                                            color: thumbIconColor,
                                            size: 19,
                                          ),
                                        ),
                                      ),
                                      Opacity(
                                        opacity: armT,
                                        child: Transform.scale(
                                          scale: 0.72 + 0.28 * armT,
                                          child: Icon(
                                            CupertinoIcons.checkmark_alt,
                                            color: thumbIconColor,
                                            size: 20,
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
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
      },
    );
  }
}

class _ShimmerSlideLabel extends StatelessWidget {
  final String text;
  final Color color;
  final Color shimmerColor;
  final double shimmerProgress;

  const _ShimmerSlideLabel({
    required this.text,
    required this.color,
    required this.shimmerColor,
    required this.shimmerProgress,
  });

  @override
  Widget build(BuildContext context) {
    final textWidget = Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        color: color,
        fontSize: 14.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
      ),
    );

    if (shimmerProgress < 0) return textWidget;

    final sweep = shimmerProgress * 2.4 - 0.7;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [
          color.withValues(alpha: 0.72),
          Color.lerp(color, shimmerColor, 0.35)!,
          color.withValues(alpha: 0.72),
        ],
        stops: [
          (sweep - 0.24).clamp(0.0, 1.0),
          sweep.clamp(0.0, 1.0),
          (sweep + 0.24).clamp(0.0, 1.0),
        ],
      ).createShader(bounds),
      child: textWidget,
    );
  }
}

/// Focused, distraction-free active workout stage designed so the exercise demo,
/// title, live countdown, 1-tap set logger, and Liquid Glass bottom controls
/// remain straightforward and glanceable above the fold.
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
  final bool preferPoseGuide;
  final VoidCallback? onToggleDemoMode;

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
    this.preferPoseGuide = false,
    this.onToggleDemoMode,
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

    return Padding(
      padding: EdgeInsets.fromLTRB(18, topPad + 10, 18, bottomPad + 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Bare Typographic Top Bar: Back | Session Clock · Progress | Queue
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
                    icon: TempoBackChevron(color: c.textPrimary, size: 20),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 58),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!isRunning && !inRest) ...[
                          Text(
                            'Paused',
                            style: TextStyle(
                              color: c.isDark
                                  ? c.accent
                                  : const Color(0xFFB94000),
                              fontSize: 13.5,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 7),
                            child: Text(
                              '·',
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                        Text(
                          _fmt(sessionElapsedSeconds),
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 7),
                          child: Text(
                            '·',
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          '${verifiedIndices.length} / ${exercises.length}',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [
                              FontFeature.tabularFigures(),
                            ],
                          ),
                        ),
                      ],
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
                      Icons.format_list_numbered_rounded,
                      size: 19,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // 2. Slim Architectural Segmented Progress Track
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
                        top: 6,
                        bottom: 6,
                        right: i == exercises.length - 1 ? 0 : 6,
                      ),
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 220),
                        height: isCurrent ? 3.5 : 3.0,
                        decoration: BoxDecoration(
                          color: isDone
                              ? c.textPrimary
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
          const SizedBox(height: 8),

          // 3. Main Coaching Stage (Rest Break vs. Active Exercise)
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 240),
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
    final guideEntry = exercise?.guideEntry;
    final showPoseGuide =
        guideEntry != null && (videoPath == null || preferPoseGuide);
    final isFocusedDone = verifiedIndices.contains(safeIndex);
    final hasPrev = safeIndex > 0;
    final hasNext = safeIndex < exercises.length - 1;
    final progress = exerciseTotalSeconds > 0
        ? (1.0 - (exerciseRemainingSeconds / exerciseTotalSeconds))
            .clamp(0.0, 1.0)
        : 0.0;
    final loggedChip = loggedSetChips[safeIndex];
    final exerciseSubtitle = guideEntry != null
        ? '${guideEntry.primaryMuscle} · ${guideEntry.equipment}'
        : (exercise != null ? 'Target ${_fmt(exercise.duration)}' : '');

    return Column(
      key: ValueKey('active_${safeIndex}_${exercise?.name ?? "done"}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final mediaHeight = (constraints.maxHeight * 0.44).clamp(
                168.0,
                252.0,
              );
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // A. Exercise Demo Stage (responsive height, borderless mode toggle below)
                      if ((showPoseGuide || videoPath != null) &&
                          exercise != null &&
                          !allExercisesDone)
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (showPoseGuide)
                              WorkoutGuidePosePlayer(
                                entry: guideEntry,
                                height: mediaHeight,
                                borderRadius: 24,
                                showMetaPills: false,
                              )
                            else if (videoPath != null)
                              TempoLiquidVideoPlayer(
                                assetPath: videoPath,
                                exerciseName: exercise.name,
                                autoPlay: true,
                                initialLooping: true,
                                borderRadius: 24,
                                showRim: false,
                              ),
                            if (videoPath != null &&
                                guideEntry != null &&
                                onToggleDemoMode != null) ...[
                              const SizedBox(height: 10),
                              Align(
                                alignment: Alignment.center,
                                child: Container(
                                  padding: const EdgeInsets.all(3),
                                  decoration: BoxDecoration(
                                    color: c.searchBg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      _GuidedDemoModeChip(
                                        label: 'Video',
                                        selected: !showPoseGuide,
                                        onTap: () {
                                          if (!showPoseGuide) return;
                                          HapticFeedback.selectionClick();
                                          onToggleDemoMode!();
                                        },
                                      ),
                                      _GuidedDemoModeChip(
                                        label: 'Pose',
                                        selected: showPoseGuide,
                                        onTap: () {
                                          if (showPoseGuide) return;
                                          HapticFeedback.selectionClick();
                                          onToggleDemoMode!();
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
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
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  color: (allExercisesDone
                                          ? const Color(0xFF34C759)
                                          : c.accent)
                                      .withValues(alpha: 0.15),
                                  shape: BoxShape.circle,
                                ),
                                child: Icon(
                                  allExercisesDone
                                      ? CupertinoIcons.checkmark_seal_fill
                                      : CupertinoIcons.flame_fill,
                                  color: allExercisesDone
                                      ? const Color(0xFF34C759)
                                      : c.accent,
                                  size: 28,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Text(
                                allExercisesDone
                                    ? 'All exercises complete'
                                    : workout.title,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 18,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.3,
                                ),
                              ),
                            ],
                          ),
                        ),

                      // B. Straightforward Exercise Title + Open Hero Countdown + 1-Tap Set Logger
                      if (exercise != null && !allExercisesDone) ...[
                        const SizedBox(height: 14),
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
                            const SizedBox(width: 6),
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    exercise.name,
                                    textAlign: TextAlign.center,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 21,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.45,
                                      height: 1.15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  if (isFocusedDone)
                                    Text(
                                      'Completed',
                                      style: TextStyle(
                                        color: c.isDark
                                            ? const Color(0xFF30D158)
                                            : const Color(0xFF17803D),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  else if (exerciseSubtitle.isNotEmpty)
                                    Text(
                                      exerciseSubtitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 13,
                                        fontWeight: FontWeight.w500,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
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

                        // Open, clutter-free tabular countdown
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Column(
                            children: [
                              Text(
                                _fmt(exerciseRemainingSeconds),
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 56,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -1.8,
                                  height: 1.02,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                isRunning ? 'TIME REMAINING' : 'PAUSED',
                                style: TextStyle(
                                  color: isRunning
                                      ? c.textTertiary
                                      : (c.isDark
                                          ? c.accent
                                          : const Color(0xFFB94000)),
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: 0.9,
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Streamlined 1-tap Set Logger bar (48dp touch target)
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => onQuickLogExercise(safeIndex, exercise),
                          child: Container(
                            height: 48,
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            decoration: BoxDecoration(
                              color: c.card,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  loggedChip != null
                                      ? Icons.check_rounded
                                      : Icons.fitness_center_rounded,
                                  size: 18,
                                  color: loggedChip != null
                                      ? (c.isDark
                                          ? const Color(0xFF30D158)
                                          : const Color(0xFF17803D))
                                      : c.textSecondary,
                                ),
                                const SizedBox(width: 11),
                                Expanded(
                                  child: Text(
                                    loggedChip ?? 'Log sets & weight',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 14.5,
                                      fontWeight: FontWeight.w600,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  size: 20,
                                  color: c.textTertiary,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),

        // 4. Unified Liquid Glass Bottom Controls (Pause/Resume + Glass Mark Done)
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TempoLiquidButton(
                primary: false,
                height: 54,
                borderRadius: 999,
                padding: const EdgeInsets.symmetric(horizontal: 12),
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
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        isRunning ? 'Pause' : 'Resume',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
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
                  ? TempoLiquidButton(
                      primary: true,
                      height: 54,
                      borderRadius: 999,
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
                              Icon(
                                CupertinoIcons.checkmark_circle_fill,
                                size: 18,
                                color: c.isDark
                                    ? const Color(0xFF30D158)
                                    : const Color(0xFF17803D),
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
    final hasLoggableLast =
        lastCompletedExercise != null && lastCompletedIndex != null;
    final loggedLabel =
        hasLoggableLast ? loggedSetChips[lastCompletedIndex!] : null;

    return Column(
      key: const ValueKey('rest_stage'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Open, borderless Rest Countdown centered naturally on the canvas
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final ringSize = (constraints.maxHeight * 0.48).clamp(164.0, 212.0);
              return SingleChildScrollView(
                physics: const BouncingScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        'REST',
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 1.2,
                        ),
                      ),
                      const SizedBox(height: 20),
                      SizedBox(
                        width: ringSize,
                        height: ringSize,
                        child: Stack(
                          alignment: Alignment.center,
                          children: [
                            CustomPaint(
                              size: Size(ringSize, ringSize),
                              painter: _RestRingPainter(
                                progress: restProgress,
                                trackColor: c.divider,
                                activeColor: c.accent,
                              ),
                            ),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 20,
                              ),
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: Text(
                                  _fmt(restRemainingSeconds),
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 54,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -2.0,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 26),

                      // Compact side-by-side borderless action pills (never full-width slabs)
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _RestActionPill(
                            label: '+15s',
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onAddRest15s();
                            },
                          ),
                          if (hasLoggableLast) ...[
                            const SizedBox(width: 10),
                            _RestActionPill(
                              icon: loggedLabel != null
                                  ? Icons.check_rounded
                                  : Icons.edit_outlined,
                              iconColor: loggedLabel != null
                                  ? (c.isDark
                                      ? const Color(0xFF30D158)
                                      : const Color(0xFF17803D))
                                  : c.textPrimary,
                              label: loggedLabel ?? 'Log set',
                              onTap: () {
                                HapticFeedback.selectionClick();
                                onQuickLogExercise(
                                  lastCompletedIndex!,
                                  lastCompletedExercise!,
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        // Anchored Up Next preview directly above the skip action (zero dead void)
        if (nextExercise != null) ...[
          const SizedBox(height: 12),
          AppleCard(
            borderRadius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            onTap: onOpenQueueSheet,
            child: Row(
              children: [
                if (nextExercise.guideEntry != null) ...[
                  WorkoutGuideThumbnail(
                    entry: nextExercise.guideEntry!,
                    size: 44,
                    borderRadius: 12,
                  ),
                  const SizedBox(width: 12),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Up next',
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        nextExercise.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.25,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        nextExercise.guideEntry != null
                            ? '${nextExercise.guideEntry!.primaryMuscle} · ${_fmt(nextExercise.duration)}'
                            : _fmt(nextExercise.duration),
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12.5,
                          fontFeatures: const [
                            FontFeature.tabularFigures(),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: c.textTertiary,
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 12),

        // Tactile Spring-Physics Slide to Skip Rest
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

class _RestRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color activeColor;

  const _RestRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width * 0.5, size.height * 0.5);
    const strokeWidth = 5.5;
    final radius = (math.min(size.width, size.height) - strokeWidth) * 0.5;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
    );

    final sweep = 2.0 * math.pi * progress.clamp(0.0, 1.0);
    if (sweep > 0.002) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        -math.pi * 0.5,
        sweep,
        false,
        Paint()
          ..color = activeColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _RestRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}

class _RestActionPill extends StatefulWidget {
  final String label;
  final IconData? icon;
  final Color? iconColor;
  final VoidCallback onTap;

  const _RestActionPill({
    required this.label,
    this.icon,
    this.iconColor,
    required this.onTap,
  });

  @override
  State<_RestActionPill> createState() => _RestActionPillState();
}

class _RestActionPillState extends State<_RestActionPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _pressed ? 0.95 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(
            color: c.isDark ? c.searchBg : c.card,
            borderRadius: BorderRadius.circular(999),
            boxShadow: c.isDark
                ? null
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.045),
                      blurRadius: 10,
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[
                Icon(
                  widget.icon,
                  size: 16,
                  color: widget.iconColor ?? c.textPrimary,
                ),
                const SizedBox(width: 7),
              ],
              Text(
                widget.label,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.1,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ),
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
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: AnimatedOpacity(
              duration: const Duration(milliseconds: 180),
              opacity: enabled ? 1.0 : 0.28,
              child: Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: c.searchBg,
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: c.textPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Impeller-safe optical Liquid Glass CTA pill that fills continuously at 120Hz
/// from left to right over the exercise's remaining duration, using dual-layer
/// wave-clipped contrast labels (dark ink on unfilled Light glass, crisp white
/// over the Tempo Orange liquid wave) + specular `LiquidGlassRimPainter` +
/// volume-preserving droplet press physics.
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
    final appearance = TempoAppearanceService.instance.value;
    final reduced =
        appearance.reduceAnimation || MediaQuery.disableAnimationsOf(context);
    final speed = TempoAnimationSpeedService.instance;
    final pressDur = reduced
        ? Duration.zero
        : speed.scale(const Duration(milliseconds: 95));
    final releaseDur = reduced
        ? Duration.zero
        : speed.scale(const Duration(milliseconds: 340));
    final solidFill = Color.lerp(accent, Colors.black, _pressed ? 0.08 : 0.0)!;
    final trackColor =
        Color.lerp(c.searchBg, c.textPrimary, _pressed ? 0.04 : 0.0)!;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 0.0, end: _pressed ? 1.0 : 0.0),
        duration: _pressed ? pressDur : releaseDur,
        curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
        builder: (context, pressT, _) {
          return AnimatedBuilder(
            animation: Listenable.merge([
              _fillController,
              _unlockController,
            ]),
            builder: (context, _) {
              final fill = _fillController.value.clamp(0.0, 1.0);
              final elapsedSeconds = fill * math.max(1, widget.totalSeconds);
              final wavePhase = reduced ? 0.0 : elapsedSeconds * math.pi * 1.15;
              final u = reduced ? 0.0 : _unlockController.value;
              final unlockPop = u > 0 && u < 1
                  ? 1.0 + math.sin(u * math.pi) * 0.045 * (1.0 - u * 0.35)
                  : 1.0;

              final scale = (1.0 - 0.045 * pressT) * unlockPop;

              final waveClipper = _LiquidFillWaveClipper(
                progress: fill,
                wavePhase: wavePhase,
                isFull: widget.isReady && fill >= 0.995,
                flatEdge: reduced,
              );

              return Transform.scale(
                scale: scale,
                child: Container(
                  height: 54,
                  decoration: BoxDecoration(
                    color: trackColor,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: (!c.isDark && (widget.isReady || fill > 0.45))
                        ? [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: _pressed ? 0.05 : 0.09,
                              ),
                              blurRadius: _pressed ? 8 : 14,
                              spreadRadius: -3,
                              offset: Offset(0, _pressed ? 2 : 5),
                            ),
                          ]
                        : null,
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        // 1. Base label on solid unfilled track
                        Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            child: _buildLabel(color: c.textPrimary),
                          ),
                        ),

                        // 2. Solid Tempo Orange animated fill wave + pure-white label
                        if (fill > 0.002)
                          ClipPath(
                            clipper: waveClipper,
                            child: ColoredBox(
                              color: solidFill,
                              child: Center(
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                  ),
                                  child: _buildLabel(color: Colors.white),
                                ),
                              ),
                            ),
                          ),

                        // 3. Unlock celebration subtle highlight sweep when reaching 100%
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
                                          Colors.white.withValues(alpha: 0.34),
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
  final bool flatEdge;

  const _LiquidFillWaveClipper({
    required this.progress,
    required this.wavePhase,
    required this.isFull,
    this.flatEdge = false,
  });

  @override
  Path getClip(Size size) {
    if (isFull || progress >= 0.999) {
      return Path()..addRect(Offset.zero & size);
    }

    final baseX = (size.width * progress).clamp(0.0, size.width);
    if (flatEdge) {
      return Path()..addRect(Rect.fromLTWH(0, 0, baseX, size.height));
    }

    final edgeDamp = math.sin(progress.clamp(0.0, 1.0) * math.pi);
    final amp = (5.0 * edgeDamp).clamp(0.0, 5.5);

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
      oldClipper.isFull != isFull ||
      oldClipper.flatEdge != flatEdge;
}

class _GuidedDemoModeChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _GuidedDemoModeChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? c.card : Colors.transparent,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? c.textPrimary : c.textSecondary,
            fontSize: 12.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            letterSpacing: -0.1,
          ),
        ),
      ),
    );
  }
}
