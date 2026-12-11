import 'package:flutter/cupertino.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'tempo_dither_wave_overlay.dart';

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

  const _WorkoutCompleteSheetBody({
    required this.workoutTitle,
    required this.formattedDuration,
    required this.completedExercises,
    required this.totalExercises,
    required this.caloriesBurned,
    required this.setsLoggedCount,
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

    return TempoDitherWaveCard(
      controller: _waveController,
      borderRadius: 28,
      child: Padding(
        padding: EdgeInsets.fromLTRB(22, 12, 22, bottomPad + 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: const Color(0xFF34C759).withValues(
                    alpha: c.isDark ? 0.22 : 0.14,
                  ),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  CupertinoIcons.checkmark_seal_fill,
                  color: Color(0xFF34C759),
                  size: 32,
                ),
              ),
            ),
            const SizedBox(height: 14),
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

            // Recessed Metrics Trio
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 15),
              decoration: BoxDecoration(
                color: c.searchBg,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: _CompleteMetric(
                      value: widget.formattedDuration,
                      label: 'Active Time',
                    ),
                  ),
                  Container(width: 1, height: 32, color: c.divider),
                  Expanded(
                    child: _CompleteMetric(
                      value:
                          '${widget.completedExercises}/${widget.totalExercises}',
                      label: 'Exercises',
                    ),
                  ),
                  Container(width: 1, height: 32, color: c.divider),
                  Expanded(
                    child: _CompleteMetric(
                      value: '${widget.caloriesBurned} kcal',
                      label: 'Burn',
                    ),
                  ),
                ],
              ),
            ),
            if (widget.setsLoggedCount > 0) ...[
              const SizedBox(height: 10),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: c.accent.withValues(alpha: c.isDark ? 0.18 : 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    widget.setsLoggedCount == 1
                        ? '1 exercise set log saved'
                        : '${widget.setsLoggedCount} exercise set logs saved',
                    style: TextStyle(
                      color: c.accent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 22),

            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: GestureDetector(
                    onTap: () {
                      HapticFeedback.selectionClick();
                      Navigator.of(context).pop(true);
                    },
                    child: Container(
                      height: 52,
                      decoration: BoxDecoration(
                        color: c.searchBg,
                        borderRadius: BorderRadius.circular(999),
                      ),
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

class _CompleteMetric extends StatelessWidget {
  final String value;
  final String label;

  const _CompleteMetric({
    required this.value,
    required this.label,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: TextStyle(
            color: c.textTertiary,
            fontSize: 11.5,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}
