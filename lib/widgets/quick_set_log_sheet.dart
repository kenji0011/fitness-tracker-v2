import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../models/workout_model.dart';
import '../services/active_profile_provider.dart';
import '../services/muscle_recovery_service.dart';
import '../services/tempo_rust_db.dart';
import '../services/weight_unit_helper.dart';
import '../services/workout_goal_service.dart';
import '../theme/app_colors.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'tempo_sliver_header.dart';
import 'tempo_toast.dart';

class QuickSetLogResult {
  final double weightKg;
  final String weightUnit;
  final int sets;
  final int reps;
  final bool isTimed;
  final PersonalRecordResult? personalRecord;

  const QuickSetLogResult({
    required this.weightKg,
    required this.weightUnit,
    required this.sets,
    required this.reps,
    this.isTimed = false,
    this.personalRecord,
  });

  bool get isPersonalRecord => personalRecord != null;

  String formatChip() {
    final unitSuffix = isTimed ? 's' : '';
    final base = weightKg > 0
        ? () {
            final w = WeightUnitHelper.toDisplay(weightKg, weightUnit);
            final wStr = w == w.roundToDouble()
                ? w.toStringAsFixed(0)
                : w.toStringAsFixed(1);
            return '$wStr $weightUnit  $sets×$reps$unitSuffix';
          }()
        : '$sets×$reps$unitSuffix';
    return personalRecord != null ? 'PR  $base' : base;
  }
}

/// Opens a fast, 3-second Liquid Glass quick-log sheet pre-filled with the
/// user's most recent weight, sets, and reps — zero video reload or context
/// switch during Pocket Trainer.
Future<QuickSetLogResult?> showQuickSetLogSheet({
  required BuildContext context,
  required Exercise exercise,
  required Workout workout,
}) async {
  final c = AppColors.of(context, listen: false);
  return showTempoSheet<QuickSetLogResult>(
    context: context,
    backgroundColor: c.card,
    borderRadius: 28,
    showDragHandle: true,
    builder: (ctx) => _QuickSetLogSheetBody(
      exercise: exercise,
      workout: workout,
    ),
  );
}

class _QuickSetLogSheetBody extends StatefulWidget {
  final Exercise exercise;
  final Workout workout;

  const _QuickSetLogSheetBody({
    required this.exercise,
    required this.workout,
  });

  @override
  State<_QuickSetLogSheetBody> createState() => _QuickSetLogSheetBodyState();
}

class _QuickSetLogSheetBodyState extends State<_QuickSetLogSheetBody> {
  String _weightUnit = 'kg';
  double _weightValue = 20.0;
  int _setsValue = 3;
  int _repsValue = 10;
  List<LocalExerciseRecord> _priorRecords = const [];
  String? _lastLoggedLabel;
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    if (widget.exercise.isTimedExercise) {
      _repsValue = widget.exercise.duration.clamp(15, 600);
    }
    _loadPreviousRecord();
  }

  Future<void> _loadPreviousRecord() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final results = await Future.wait([
      TempoRustDb.instance.getExerciseRecords(
        pid,
        exerciseName: widget.exercise.name,
      ),
      WeightUnitHelper.loadUnit(pid),
    ]);
    if (!mounted) return;
    final list = results[0] as List<LocalExerciseRecord>;
    final unit = results[1] as String;
    setState(() {
      _weightUnit = unit;
      _priorRecords = list;
      if (list.isNotEmpty) {
        final latest = list.first;
        _weightValue = latest.weightUsed > 0
            ? WeightUnitHelper.toDisplay(latest.weightUsed, unit)
            : (unit == 'lb' ? 45.0 : 20.0);
        _setsValue = latest.setsPerformed.clamp(1, 30);
        _repsValue = latest.repsPerformed.clamp(
          1,
          widget.exercise.isTimedExercise ? 3600 : 200,
        );
        final wStr = _weightValue == _weightValue.roundToDouble()
            ? _weightValue.toStringAsFixed(0)
            : _weightValue.toStringAsFixed(1);
        final unitSuffix = widget.exercise.isTimedExercise ? 's' : '';
        _lastLoggedLabel = widget.exercise.requiresWeightInput
            ? 'Last: $wStr $unit  $_setsValue×$_repsValue$unitSuffix'
            : 'Last: $_setsValue×$_repsValue$unitSuffix';
      } else {
        _weightValue = unit == 'lb' ? 45.0 : 20.0;
      }
      _loading = false;
    });
  }

  void _stepWeight(double delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _weightValue = (_weightValue + delta).clamp(0.0, 999.0);
    });
  }

  void _stepSets(int delta) {
    HapticFeedback.selectionClick();
    setState(() {
      _setsValue = (_setsValue + delta).clamp(1, 30);
    });
  }

  void _stepReps(int delta) {
    HapticFeedback.selectionClick();
    final isTimed = widget.exercise.isTimedExercise;
    setState(() {
      _repsValue = (_repsValue + delta).clamp(isTimed ? 5 : 1, isTimed ? 3600 : 200);
    });
  }

  Future<void> _saveLog() async {
    if (_saving) return;
    final profileProvider = context.read<ActiveProfileProvider>();
    final pid = profileProvider.activeProfileId;
    if (pid == null) return;

    HapticFeedback.mediumImpact();
    setState(() => _saving = true);

    final weightKg = widget.exercise.requiresWeightInput
        ? WeightUnitHelper.fromDisplay(_weightValue, _weightUnit)
        : 0.0;

    try {
      await TempoRustDb.instance.logExerciseRecord(
        profileId: pid,
        exerciseName: widget.exercise.name,
        workoutId: widget.workout.id,
        weightUsed: weightKg,
        repsPerformed: _repsValue,
        setsPerformed: _setsValue,
        bodyFocus: widget.workout.bodyFocus,
        level: widget.workout.level,
        journeyId: widget.workout.journeyId ?? '',
        journeyName: widget.workout.journeyName ?? '',
        primaryGoal: inferPrimaryGoalForWorkout(widget.workout),
        goalTags: inferGoalTagsForWorkout(widget.workout),
      );
      profileProvider.notifyDataChanged();
      if (!mounted) return;
      final pr = MuscleRecoveryService.evaluatePersonalRecord(
        priorRecords: _priorRecords,
        newWeightKg: weightKg,
        newSets: _setsValue,
        newReps: _repsValue,
      );
      if (pr != null) {
        HapticFeedback.heavyImpact();
      }
      final res = QuickSetLogResult(
        weightKg: weightKg,
        weightUnit: _weightUnit,
        sets: _setsValue,
        reps: _repsValue,
        isTimed: widget.exercise.isTimedExercise,
        personalRecord: pr,
      );
      showTempoToast(
        context,
        pr != null ? '${pr.label} — ${res.formatChip()}' : 'Logged ${res.formatChip()}',
      );
      Navigator.of(context).pop(res);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showTempoToast(context, 'Could not save set log', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final weightStep = _weightUnit == 'lb' ? 5.0 : 2.5;
    final weightStr = _weightValue == _weightValue.roundToDouble()
        ? _weightValue.toStringAsFixed(0)
        : _weightValue.toStringAsFixed(1);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      widget.exercise.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 18.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.35,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      (_lastLoggedLabel ?? 'Quick set log').toUpperCase(),
                      style: TextStyle(
                        color: _lastLoggedLabel != null
                            ? (c.isDark ? c.accent : c.textPrimary)
                            : c.textSecondary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.75,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TempoGlassCircleButton(
                size: 36,
                enableBlur: false,
                enableRefraction: false,
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: Icon(
                  CupertinoIcons.xmark,
                  size: 15,
                  color: c.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (_loading)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 28),
              child: Center(child: CupertinoActivityIndicator(color: c.accent)),
            )
          else ...[
            Container(
              decoration: BoxDecoration(
                color: c.cardAlt,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: c.cardBorder, width: 1),
              ),
              child: Column(
                children: [
                  if (widget.exercise.requiresWeightInput) ...[
                    _QuickStepperRow(
                      label: widget.exercise.isAssistedWeight
                          ? 'Assist'
                          : 'Weight',
                      valueText: '$weightStr $_weightUnit',
                      onMinus: () => _stepWeight(-weightStep),
                      onPlus: () => _stepWeight(weightStep),
                    ),
                    Divider(
                      height: 0.6,
                      thickness: 0.6,
                      indent: 16,
                      endIndent: 16,
                      color: c.divider,
                    ),
                  ],
                  _QuickStepperRow(
                    label: 'Sets',
                    valueText: '$_setsValue',
                    onMinus: () => _stepSets(-1),
                    onPlus: () => _stepSets(1),
                  ),
                  Divider(
                    height: 0.6,
                    thickness: 0.6,
                    indent: 16,
                    endIndent: 16,
                    color: c.divider,
                  ),
                  _QuickStepperRow(
                    label: widget.exercise.isTimedExercise ? 'Duration' : 'Reps',
                    valueText: widget.exercise.isTimedExercise
                        ? '${_repsValue}s'
                        : '$_repsValue',
                    onMinus: () => _stepReps(
                      widget.exercise.isTimedExercise ? -15 : -1,
                    ),
                    onPlus: () => _stepReps(
                      widget.exercise.isTimedExercise ? 15 : 1,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            TempoBouncyButton(
              height: 52,
              onPressed: _saving ? null : _saveLog,
              child: Text(_saving ? 'Saving...' : 'Save Log'),
            ),
          ],
        ],
      ),
    );
  }
}

class _QuickStepperRow extends StatelessWidget {
  final String label;
  final String valueText;
  final VoidCallback onMinus;
  final VoidCallback onPlus;

  const _QuickStepperRow({
    required this.label,
    required this.valueText,
    required this.onMinus,
    required this.onPlus,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          _StepperPillButton(icon: CupertinoIcons.minus, onTap: onMinus),
          SizedBox(
            width: 86,
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 16.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          _StepperPillButton(icon: CupertinoIcons.add, onTap: onPlus),
        ],
      ),
    );
  }
}

class _StepperPillButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _StepperPillButton({
    required this.icon,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: c.card,
          shape: BoxShape.circle,
          border: Border.all(
            color: c.cardBorder,
            width: 1,
          ),
        ),
        child: Icon(icon, size: 17, color: c.textPrimary),
      ),
    );
  }
}
