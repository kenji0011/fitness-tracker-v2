import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'tempo_dither_wave_overlay.dart';
import 'tempo_minimal_primitives.dart';

/// Celebratory post-workout Liquid Glass summary sheet aligned with Tempo's
/// iOS 27 / HyperOS 3 design system (zero emojis, zero bullets).
Future<bool> showWorkoutCompleteSheet({
  required BuildContext context,
  required String workoutTitle,
  required String formattedDuration,
  required int completedExercises,
  required int totalExercises,
  required int caloriesBurned,
  required int setsLoggedCount,
  int prCount = 0,
}) async {
  final c = AppColors.of(context, listen: false);
  final shouldShare = await showTempoSheet<bool>(
    context: context,
    backgroundColor: c.card,
    borderRadius: 28,
    showDragHandle: true,
    builder: (ctx) => _WorkoutCompleteSheetBody(
      workoutTitle: workoutTitle,
      formattedDuration: formattedDuration,
      completedExercises: completedExercises,
      totalExercises: totalExercises,
      caloriesBurned: caloriesBurned,
      setsLoggedCount: setsLoggedCount,
      prCount: prCount,
    ),
  );
  return shouldShare == true;
}

class _WorkoutCompleteSheetBody extends StatefulWidget {
  final String workoutTitle;
  final String formattedDuration;
  final int completedExercises;
  final int totalExercises;
  final int caloriesBurned;
  final int setsLoggedCount;
  final int prCount;

  const _WorkoutCompleteSheetBody({
    required this.workoutTitle,
    required this.formattedDuration,
    required this.completedExercises,
    required this.totalExercises,
    required this.caloriesBurned,
    required this.setsLoggedCount,
    this.prCount = 0,
  });

  @override
  State<_WorkoutCompleteSheetBody> createState() =>
      _WorkoutCompleteSheetBodyState();
}

class _WorkoutCompleteSheetBodyState extends State<_WorkoutCompleteSheetBody> {
  final TempoDitherWaveController _waveController = TempoDitherWaveController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _waveController.trigger(
        origin: const Offset(0.5, 0.25),
        palette: TempoDitherWavePalette.verifiedEmerald,
        duration: const Duration(milliseconds: 900),
      );
    });
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final metaParts = <String>[
      if (widget.prCount > 0)
        widget.prCount == 1 ? '1 PR' : '${widget.prCount} PRs',
      if (widget.setsLoggedCount > 0)
        widget.setsLoggedCount == 1
            ? '1 set logged'
            : '${widget.setsLoggedCount} sets logged',
    ];

    return TempoDitherWaveCard(
      controller: _waveController,
      borderRadius: 28,
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, 14, 22, bottomPad + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: c.exerciseGreen.withValues(
                    alpha: c.isDark ? 0.20 : 0.14,
                  ),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  Icons.check_rounded,
                  color: c.exerciseGreen,
                  size: 26,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Workout Complete',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 22,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.45,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              widget.workoutTitle,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 14.5,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(height: 18),

            // Hairline-Divided Metrics Trio (zero nested boxes)
            TempoHairlineStatGrid(
              cells: [
                TempoStatCell(
                  value: widget.formattedDuration,
                  label: 'Active Time',
                ),
                TempoStatCell(
                  value: '${widget.completedExercises}/${widget.totalExercises}',
                  label: 'Exercises',
                ),
                TempoStatCell(
                  value: '${widget.caloriesBurned}',
                  unit: 'kcal',
                  label: 'Burn',
                ),
              ],
            ),
            if (metaParts.isNotEmpty) ...[
              const SizedBox(height: 12),
              Text(
                metaParts.join(' · '),
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
            const SizedBox(height: 22),

            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: TempoBouncyButton(
                    height: 52,
                    backgroundColor: c.searchBg,
                    foregroundColor: c.textPrimary,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).pop(true);
                    },
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          CupertinoIcons.share,
                          size: 17,
                          color: c.textPrimary,
                        ),
                        const SizedBox(width: 6),
                        Text(
                          'Share',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 3,
                  child: TempoBouncyButton(
                    height: 52,
                    onPressed: () {
                      HapticFeedback.lightImpact();
                      Navigator.of(context).pop(false);
                    },
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
