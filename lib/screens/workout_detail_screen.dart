import 'dart:async';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/workout_model.dart';
import '../services/active_profile_provider.dart';
import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/goal_completion_service.dart';
import '../services/journey_progress_service.dart';
import '../services/live_workout_service.dart';
import '../services/muscle_recovery_service.dart';
import '../services/tempo_rust_db.dart';
import '../services/video_mapping_service.dart';
import '../services/workout_anticheat_service.dart';
import '../services/workout_sound_service.dart';
import '../theme/app_colors.dart';
import '../widgets/bitchord_segmented_slider.dart';
import '../widgets/ios_popover_menu.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/muscle_recovery_body_map.dart';
import '../widgets/quick_set_log_sheet.dart';
import '../widgets/tempo_dither_wave_overlay.dart';
import '../widgets/tempo_liquid_video_player.dart';
import '../widgets/tempo_minimal_primitives.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_spotlight_tour.dart';
import '../widgets/tempo_toast.dart';
import '../widgets/workout_complete_sheet.dart';
import '../widgets/workout_guide_pose_player.dart';
import '../widgets/workout_guided_stage.dart';
import 'progress_share_screen.dart';

class WorkoutDetailScreen extends StatefulWidget {
  final Workout workout;

  /// Optional injectable engine for deterministic widget tests.
  final WorkoutAntiCheatEngine? engineOverride;

  const WorkoutDetailScreen({
    super.key,
    required this.workout,
    this.engineOverride,
  });

  @override
  State<WorkoutDetailScreen> createState() => _WorkoutDetailScreenState();
}

class _WorkoutDetailScreenState extends State<WorkoutDetailScreen> {
  static const String _restPrefKey = 'tempo_workout_rest_sec_v1';
  static const List<int> _restOptions = [30, 45, 60, 90];
  static const List<String> _restLabels = ['30s', '45s', '60s', '90s'];

  late final WorkoutAntiCheatEngine _engine;
  final GlobalKey _menuButtonKey = GlobalKey();
  final GlobalKey _previewDeckKey = GlobalKey();
  final GlobalKey _exerciseListKey = GlobalKey();
  final GlobalKey _startCtaKey = GlobalKey();

  Timer? _tickTimer;
  bool _isCountingDown = false;
  bool _isSaving = false;

  // User-selected rest duration (persisted via SharedPreferences)
  int _restDurationSeconds = 45;
  int _restRemainingSeconds = 0;
  int _restTotalSeconds = 45;

  // Pocket Personal Trainer guided coaching state
  bool _guidedMode = false;
  bool _preferPoseGuide = false;
  int _focusedExerciseIndex = 0;
  int _exerciseRemainingSeconds = 0;
  int _exerciseTotalSeconds = 0;
  int? _lastCompletedIndex;
  Exercise? _lastCompletedExercise;
  final Map<int, String> _loggedSetChips = {};
  final Set<int> _prExerciseIndices = {};

  @override
  void initState() {
    super.initState();
    _engine = widget.engineOverride ??
        WorkoutAntiCheatEngine(workout: widget.workout);
    _loadRestPref();
    LiveWorkoutService.instance.onRemoteTogglePause = () {
      if (mounted && !_isCountingDown) {
        _toggleTimer();
      }
    };
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _maybeShowWorkoutTour();
    });
  }

  Future<void> _loadRestPref() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saved = prefs.getInt(_restPrefKey);
      if (saved != null && _restOptions.contains(saved) && mounted) {
        setState(() {
          _restDurationSeconds = saved;
          _restTotalSeconds = saved;
        });
      }
    } catch (_) {
      // Keep default 45s
    }
  }

  Future<void> _setRestDuration(int seconds) async {
    HapticFeedback.selectionClick();
    setState(() {
      _restDurationSeconds = seconds;
      if (_restRemainingSeconds == 0) {
        _restTotalSeconds = seconds;
      }
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_restPrefKey, seconds);
    } catch (_) {
      // Ignore persistence errors
    }
  }

  Future<void> _maybeShowWorkoutTour({bool forceShow = false}) async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null || pid.isEmpty) return;
    await TempoSpotlightTour.showIfNeeded(
      context: context,
      profileId: pid,
      screenId: 'workout_detail',
      forceShow: forceShow,
      delay: forceShow
          ? const Duration(milliseconds: 180)
          : const Duration(milliseconds: 520),
      steps: [
        TempoSpotlightStep(
          targetKey: _previewDeckKey,
          title: 'Set your rest pace',
          description:
              'Review duration, burn estimate, and choose your preferred automatic rest break between exercises.',
          borderRadius: 26,
        ),
        if (widget.workout.exerciseList.isNotEmpty)
          TempoSpotlightStep(
            targetKey: _exerciseListKey,
            title: 'Preview any movement',
            description:
                'Tap any exercise in the list to preview its looping form demo before starting.',
            borderRadius: 24,
          ),
        TempoSpotlightStep(
          targetKey: _startCtaKey,
          title: 'Launch Pocket Trainer',
          description:
              'Tap Start Workout for a guided session with looping demos, countdown timers, 3-second set logging, and automatic rest breaks.',
          borderRadius: 999,
        ),
      ],
    );
  }

  @override
  void dispose() {
    _tickTimer?.cancel();
    LiveWorkoutService.instance.onRemoteTogglePause = null;
    LiveWorkoutService.instance.stop();
    super.dispose();
  }

  String get _categoryLabel => (widget.workout.journeyName != null &&
          widget.workout.journeyName!.isNotEmpty)
      ? widget.workout.journeyName!
      : widget.workout.bodyFocus;

  String get _activeExerciseName {
    final list = widget.workout.exerciseList;
    if (list.isEmpty) return '';
    final idx = _focusedExerciseIndex.clamp(0, list.length - 1);
    return list[idx].name;
  }

  double get _avgKcalPerMin {
    final list = widget.workout.exerciseList;
    if (list.isEmpty) return 7.5;
    final total = list.fold<int>(0, (s, e) => s + e.baseCaloriesPerMinute);
    return (total / list.length).clamp(4.0, 16.0);
  }

  void _playCue({bool heavy = false}) {
    if (heavy) {
      HapticFeedback.mediumImpact();
    } else {
      HapticFeedback.selectionClick();
    }
    SystemSound.play(SystemSoundType.click);
  }

  String? _resolveVideoAsset(Exercise exercise) {
    return exercise.customVideoAsset ??
        VideoMappingService.getVideoPath(
          exercise.name,
          journeyName: widget.workout.journeyName,
          workoutTitle: widget.workout.title,
        );
  }

  void _syncActiveExerciseCountdown({bool forceReset = false, int? forIndex}) {
    final list = widget.workout.exerciseList;
    if (list.isEmpty) {
      _exerciseTotalSeconds = 0;
      _exerciseRemainingSeconds = 0;
      return;
    }
    final targetIdx =
        (forIndex ?? _engine.activeExerciseIndex ?? _focusedExerciseIndex)
            .clamp(0, list.length - 1);
    _focusedExerciseIndex = targetIdx;
    final dur = list[targetIdx].duration.clamp(15, 3600);
    if (forceReset || _exerciseTotalSeconds != dur) {
      _exerciseTotalSeconds = dur;
      _exerciseRemainingSeconds = dur;
    }
  }

  void _selectFocusedExercise(int index) {
    final list = widget.workout.exerciseList;
    if (list.isEmpty) return;
    final safeIdx = index.clamp(0, list.length - 1);
    setState(() {
      _focusedExerciseIndex = safeIdx;
      if (_restRemainingSeconds > 0) {
        _restRemainingSeconds = 0;
      }
      _syncActiveExerciseCountdown(forceReset: true, forIndex: safeIdx);
    });
  }

  void _syncLiveUpdate({required bool isPaused}) {
    LiveWorkoutService.instance.startOrUpdate(
      workoutTitle: widget.workout.title,
      category: _categoryLabel,
      currentExercise: _activeExerciseName,
      kcalPerMin: _avgKcalPerMin,
      elapsedSeconds: _engine.elapsedSeconds,
      completedExercises: _engine.verifiedCount,
      totalExercises: _engine.totalExercises,
      isPaused: isPaused,
    );
  }

  void _ensureTickTimer() {
    _tickTimer?.cancel();
    _tickTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      if (_engine.isRunning) {
        if (_restRemainingSeconds > 0) {
          _restRemainingSeconds = math.max(0, _restRemainingSeconds - 1);
          if (_restRemainingSeconds > 0 && _restRemainingSeconds <= 3) {
            _playCue();
          } else if (_restRemainingSeconds == 0) {
            _playCue(heavy: true);
            _syncActiveExerciseCountdown(forceReset: true);
          }
        } else if (_exerciseRemainingSeconds > 0) {
          _exerciseRemainingSeconds =
              math.max(0, _exerciseRemainingSeconds - 1);
          if (_exerciseRemainingSeconds > 0 &&
              _exerciseRemainingSeconds <= 3) {
            _playCue();
          } else if (_exerciseRemainingSeconds == 0) {
            _playCue(heavy: true);
            final idx = _focusedExerciseIndex;
            if (!_engine.isExerciseVerified(idx) &&
                _engine.verifyExerciseImmediate(idx)) {
              final list = widget.workout.exerciseList;
              _lastCompletedIndex = idx;
              _lastCompletedExercise = idx < list.length ? list[idx] : null;
              final hasRemaining = _engine.activeExerciseIndex != null;
              _restTotalSeconds = _restDurationSeconds;
              _restRemainingSeconds = hasRemaining ? _restDurationSeconds : 0;
              _syncActiveExerciseCountdown(forceReset: true);
              _syncLiveUpdate(isPaused: false);
            }
          }
        }
      }
      setState(() {});
    });
  }

  void _startTimerTicking({bool keepOverlayMounted = false}) {
    _engine.resume();
    _syncActiveExerciseCountdown(forceReset: _exerciseRemainingSeconds == 0);
    setState(() {
      _guidedMode = true;
      if (!keepOverlayMounted) {
        _isCountingDown = false;
      }
    });
    _syncLiveUpdate(isPaused: false);
    _ensureTickTimer();
  }

  void _toggleTimer() {
    if (_isCountingDown) return;
    HapticFeedback.selectionClick();
    if (_engine.isRunning) {
      _tickTimer?.cancel();
      _engine.pause();
      setState(() {});
      _syncLiveUpdate(isPaused: true);
    } else if (!_engine.hasStarted) {
      LiveWorkoutService.instance.ensureNotificationPermission();
      setState(() => _isCountingDown = true);
    } else {
      _startTimerTicking();
    }
  }

  void _resetSession() {
    HapticFeedback.selectionClick();
    _tickTimer?.cancel();
    LiveWorkoutService.instance.stop();
    _engine.reset();
    setState(() {
      _isCountingDown = false;
      _guidedMode = false;
      _focusedExerciseIndex = 0;
      _restRemainingSeconds = 0;
      _restTotalSeconds = _restDurationSeconds;
      _exerciseRemainingSeconds = 0;
      _exerciseTotalSeconds = 0;
      _lastCompletedIndex = null;
      _lastCompletedExercise = null;
      _loggedSetChips.clear();
      _prExerciseIndices.clear();
    });
  }

  void _completeFocusedExercise(int index) {
    if (!_engine.hasStarted) return;
    if (_engine.isExerciseVerified(index)) {
      HapticFeedback.selectionClick();
      setState(() {
        _engine.unverifyExercise(index);
      });
      _syncLiveUpdate(isPaused: !_engine.isRunning);
      return;
    }

    if (!_engine.verifyExerciseImmediate(index)) return;

    _playCue(heavy: true);
    final list = widget.workout.exerciseList;
    final hasRemaining = _engine.activeExerciseIndex != null;
    setState(() {
      _lastCompletedIndex = index;
      _lastCompletedExercise = index < list.length ? list[index] : null;
      _restTotalSeconds = _restDurationSeconds;
      _restRemainingSeconds = hasRemaining ? _restDurationSeconds : 0;
      _syncActiveExerciseCountdown(forceReset: true);
    });
    _syncLiveUpdate(isPaused: !_engine.isRunning);
  }

  Future<void> _openQuickSetLog(int index, Exercise exercise) async {
    HapticFeedback.selectionClick();
    final res = await showQuickSetLogSheet(
      context: context,
      exercise: exercise,
      workout: widget.workout,
    );
    if (res != null && mounted) {
      setState(() {
        _loggedSetChips[index] = res.formatChip();
        if (res.isPersonalRecord) {
          _prExerciseIndices.add(index);
        }
      });
    }
  }

  Future<void> _openExercisePreviewSheet(Exercise exercise) async {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    final videoPath = _resolveVideoAsset(exercise);
    final guideEntry = exercise.guideEntry;
    await showTempoSheet<void>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        var usePose = guideEntry != null && videoPath == null;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            final mc = AppColors.of(ctx);
            final bottomPad = MediaQuery.paddingOf(ctx).bottom;
            return Padding(
              padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          exercise.name,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.35,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      TempoGlassCircleButton(
                        size: 36,
                        enableBlur: false,
                        enableRefraction: false,
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(ctx).pop(),
                        icon: Icon(
                          CupertinoIcons.xmark,
                          size: 15,
                          color: mc.textSecondary,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (usePose && guideEntry != null) ...[
                    WorkoutGuidePosePlayer(
                      entry: guideEntry,
                      borderRadius: 22,
                      secondaryActionLabel: videoPath != null ? 'Video' : null,
                      secondaryActionIcon:
                          videoPath != null ? Icons.videocam_rounded : null,
                      onSecondaryAction: videoPath != null
                          ? () => setSheetState(() => usePose = false)
                          : null,
                    ),
                    const SizedBox(height: 14),
                  ] else if (videoPath != null) ...[
                    TempoLiquidVideoPlayer(
                      assetPath: videoPath,
                      exerciseName: exercise.name,
                      autoPlay: true,
                      initialLooping: true,
                      borderRadius: 22,
                    ),
                    if (guideEntry != null) ...[
                      const SizedBox(height: 8),
                      Align(
                        alignment: Alignment.centerRight,
                        child: GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            setSheetState(() => usePose = true);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: mc.searchBg,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.accessibility_new_rounded,
                                  size: 14,
                                  color: mc.textPrimary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  '3-frame pose guide',
                                  style: TextStyle(
                                    color: mc.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                  ],
                  if (exercise.description.isNotEmpty) ...[
                    Text(
                      exercise.description,
                      style: TextStyle(
                        color: mc.textSecondary,
                        fontSize: 14,
                        height: 1.45,
                      ),
                    ),
                    const SizedBox(height: 14),
                  ],
                  ExerciseMuscleFocusStrip(
                    profile: MuscleRecoveryService.musclesForExercise(
                      exercise.name,
                      bodyFocus: widget.workout.bodyFocus,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: mc.searchBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'Target ${_formatDurationCompact(exercise.duration)}',
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      const Spacer(),
                      TempoLiquidButton(
                        primary: false,
                        height: 40,
                        borderRadius: 999,
                        padding: const EdgeInsets.symmetric(horizontal: 18),
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: Text(
                          'Close',
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _openGuidedExitSheet() async {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    final totalEx = widget.workout.exerciseList.length;
    final elapsedSafe = _engine.elapsedSeconds.clamp(0, 86400);
    final elapsedText =
        '${(elapsedSafe ~/ 60).toString().padLeft(2, '0')}:${(elapsedSafe % 60).toString().padLeft(2, '0')}';
    final doneText = '${_engine.verifiedCount}/$totalEx done';
    await showTempoSheet<void>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 6, 20, bottomPad + 20),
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
                          'Workout in progress',
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.35,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '$elapsedText · $doneText',
                          style: TextStyle(
                            color: mc.textSecondary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  TempoGlassCircleButton(
                    size: 34,
                    enableBlur: false,
                    enableRefraction: false,
                    tooltip: 'Close',
                    onPressed: () => Navigator.of(ctx).pop(),
                    icon: Icon(
                      CupertinoIcons.xmark,
                      size: 15,
                      color: mc.textSecondary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              TempoLiquidButton(
                primary: true,
                height: 52,
                borderRadius: 999,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(ctx).pop();
                },
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      CupertinoIcons.play_fill,
                      size: 16,
                      color: Colors.white,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Continue Workout',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              TempoLiquidButton(
                primary: false,
                height: 52,
                borderRadius: 999,
                onPressed: () {
                  HapticFeedback.selectionClick();
                  Navigator.of(ctx).pop();
                  setState(() => _guidedMode = false);
                },
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      CupertinoIcons.list_bullet,
                      size: 17,
                      color: mc.textPrimary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'View Workout Preview',
                      style: TextStyle(
                        color: mc.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: Divider(height: 1, color: mc.divider),
              ),
              TempoSlideActionBar(
                label: 'Slide to cancel workout',
                icon: CupertinoIcons.xmark,
                accentColor: mc.moveRed,
                height: 54,
                recessedTrack: true,
                onConfirmed: () {
                  Navigator.of(ctx).pop();
                  _resetSession();
                  showTempoToast(context, 'Workout session cancelled');
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _openGuidedQueueSheet() async {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    final exercises = widget.workout.exerciseList;
    await showTempoSheet<void>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.68,
          ),
          child: Padding(
            padding: EdgeInsets.fromLTRB(20, 8, 20, bottomPad + 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Exercise Queue',
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 19,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.35,
                        ),
                      ),
                    ),
                    Text(
                      '${_engine.verifiedCount}/${exercises.length} done',
                      style: TextStyle(
                        color: mc.textSecondary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Flexible(
                  child: ListView.separated(
                    shrinkWrap: true,
                    physics: const BouncingScrollPhysics(),
                    itemCount: exercises.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final ex = exercises[i];
                      final isDone = _engine.isExerciseVerified(i);
                      final isFocused = i == _focusedExerciseIndex;
                      final logged = _loggedSetChips[i];
                      return GestureDetector(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _selectFocusedExercise(i);
                        },
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 12,
                          ),
                          decoration: BoxDecoration(
                            color: isFocused ? mc.accent : mc.searchBg,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 30,
                                height: 30,
                                decoration: BoxDecoration(
                                  color: isFocused
                                      ? Colors.white
                                      : (isDone
                                          ? const Color(0xFF34C759)
                                          : mc.card),
                                  shape: BoxShape.circle,
                                ),
                                child: Center(
                                  child: isDone
                                      ? Icon(
                                          CupertinoIcons.checkmark_alt,
                                          size: 16,
                                          color: isFocused
                                              ? mc.accent
                                              : Colors.white,
                                        )
                                      : Text(
                                          '${i + 1}',
                                          style: TextStyle(
                                            color: isFocused
                                                ? mc.accent
                                                : mc.textPrimary,
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ex.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isFocused
                                            ? Colors.white
                                            : mc.textPrimary,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      logged ??
                                          (isDone
                                              ? 'Completed'
                                              : (isFocused
                                                  ? 'Current  ${_formatDurationCompact(ex.duration)}'
                                                  : _formatDurationCompact(
                                                      ex.duration,
                                                    ))),
                                      style: TextStyle(
                                        color: isFocused
                                            ? Colors.white.withValues(alpha: 0.9)
                                            : (isDone
                                                ? const Color(0xFF34C759)
                                                : mc.textSecondary),
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              Icon(
                                CupertinoIcons.chevron_right,
                                size: 15,
                                color:
                                    isFocused ? Colors.white : mc.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                TempoLiquidButton(
                  primary: false,
                  height: 46,
                  borderRadius: 999,
                  onPressed: () {
                    Navigator.of(ctx).pop();
                    setState(() => _guidedMode = false);
                  },
                  child: Text(
                    'View Workout Preview',
                    style: TextStyle(
                      color: mc.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _openHeaderMenu() {
    final c = AppColors.of(context, listen: false);
    final actions = <TempoPopoverAction>[
      TempoPopoverAction(
        label: 'Workout guide',
        onTap: () => _maybeShowWorkoutTour(forceShow: true),
      ),
      if (_engine.hasStarted)
        TempoPopoverAction(
          label: 'Cancel session',
          textColor: c.moveRed,
          onTap: () {
            _resetSession();
            showTempoToast(context, 'Workout session cancelled');
          },
        ),
    ];

    showTempoPopoverMenu(
      context: context,
      anchorKey: _menuButtonKey,
      actions: actions,
    );
  }

  Future<void> _completeWorkout() async {
    if (_isSaving) return;
    if (!_engine.hasStarted ||
        _engine.verifiedCount < _engine.totalExercises) {
      final left = math.max(0, _engine.totalExercises - _engine.verifiedCount);
      HapticFeedback.heavyImpact();
      showTempoToast(
        context,
        left == 1
            ? 'Finish 1 remaining exercise first'
            : 'Finish $left remaining exercises first',
        showIcon: false,
      );
      return;
    }

    final profileProvider = context.read<ActiveProfileProvider>();
    final profileId = profileProvider.activeProfileId;
    if (profileId == null) return;

    _tickTimer?.cancel();
    _engine.pause();
    LiveWorkoutService.instance.stop();
    setState(() {
      _isCountingDown = false;
      _restRemainingSeconds = 0;
      _isSaving = true;
    });

    try {
      final expectedSec = _engine.expectedTotalSeconds;
      final actualSec = math.max(1, _engine.elapsedSeconds);
      final calories = _engine.estimateVerifiedCalories(
        kcalPerMin: _avgKcalPerMin,
      );

      await TempoRustDb.instance.logCompletedWorkout(
        profileId: profileId,
        workoutId: widget.workout.id,
        title: widget.workout.title,
        durationLabel: widget.workout.duration,
        exercisesLabel: widget.workout.exercises,
        level: widget.workout.level,
        bodyFocus: widget.workout.bodyFocus,
        journeyId: widget.workout.journeyId ?? '',
        journeyName: widget.workout.journeyName ?? '',
        actualDurationSec: actualSec,
        expectedDurationSec: expectedSec,
        caloriesBurned: calories,
        isCheated: false,
      );

      if (widget.workout.journeyId != null &&
          widget.workout.journeyId!.isNotEmpty) {
        await JourneyProgressService.syncJourneyProgressForProfile(
          profileId: profileId,
          journeyId: widget.workout.journeyId!,
          journeyName: widget.workout.journeyName ?? widget.workout.bodyFocus,
          isSelected: true,
          markStarted: true,
        );
      }

      profileProvider.notifyDataChanged();

      if (!mounted) return;
      HapticFeedback.heavyImpact();
      final shouldShare = await showWorkoutCompleteSheet(
        context: context,
        workoutTitle: widget.workout.title,
        formattedDuration: _formatTime(actualSec),
        completedExercises: _engine.verifiedCount,
        totalExercises: _engine.totalExercises,
        caloriesBurned: calories,
        setsLoggedCount: _loggedSetChips.length,
        prCount: _prExerciseIndices.length,
      );
      if (mounted) {
        await GoalCompletionService.instance.checkAndCelebrate(
          context,
          profileId: profileId,
        );
      }
      if (!mounted) return;
      if (shouldShare) {
        await Navigator.of(context).push<void>(
          MaterialPageRoute(
            builder: (_) => ProgressShareScreen(initialDate: DateTime.now()),
          ),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        showTempoToast(context, 'Error saving workout: $e', isError: true);
      }
    }
  }

  String _formatTime(int sec) {
    final safe = sec.clamp(0, 86400);
    final m = (safe ~/ 60).toString().padLeft(2, '0');
    final s = (safe % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  String _formatDurationCompact(int sec) {
    final m = sec ~/ 60;
    final s = sec % 60;
    if (m == 0) return '${s}s';
    if (s == 0) return '${m}m';
    return '${m}m ${s}s';
  }

  int _estimatedFullPreviewKcal() {
    final expectedMin = _engine.expectedTotalSeconds / 60.0;
    return (expectedMin * _avgKcalPerMin).round().clamp(35, 950);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final exercises = widget.workout.exerciseList;
    final activeIdx = _engine.activeExerciseIndex;
    final safeFocused = exercises.isEmpty
        ? 0
        : _focusedExerciseIndex.clamp(0, exercises.length - 1);
    final nextUpEx = (activeIdx != null && activeIdx < exercises.length)
        ? exercises[activeIdx]
        : null;
    final restIndex = _restOptions
        .indexOf(_restDurationSeconds)
        .clamp(0, _restOptions.length - 1);
    final previewKcal = _estimatedFullPreviewKcal();

    return PopScope(
      canPop: !(_engine.hasStarted && _guidedMode),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _engine.hasStarted && _guidedMode) {
          _openGuidedExitSheet();
        }
      },
      child: Scaffold(
        backgroundColor: c.scaffold,
        body: Stack(
          children: [
            if (_engine.hasStarted && _guidedMode)
              WorkoutGuidedStage(
                workout: widget.workout,
                exercises: exercises,
                focusedIndex: safeFocused,
                verifiedIndices: _engine.verifiedIndices,
                loggedSetChips: _loggedSetChips,
                isRunning: _engine.isRunning,
                sessionElapsedSeconds: _engine.elapsedSeconds,
                exerciseRemainingSeconds: _exerciseRemainingSeconds,
                exerciseTotalSeconds: _exerciseTotalSeconds,
                restRemainingSeconds: _restRemainingSeconds,
                restTotalSeconds: _restTotalSeconds,
                lastCompletedExercise: _lastCompletedExercise,
                lastCompletedIndex: _lastCompletedIndex,
                nextUpExercise: nextUpEx,
                isSaving: _isSaving,
                resolveVideoAsset: _resolveVideoAsset,
                onBackPressed: _openGuidedExitSheet,
                onTogglePause: _toggleTimer,
                onOpenQueueSheet: _openGuidedQueueSheet,
                onSelectExercise: _selectFocusedExercise,
                onCompleteFocusedExercise: () =>
                    _completeFocusedExercise(safeFocused),
                onCompleteWorkout: _completeWorkout,
                onAddRest15s: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _restRemainingSeconds += 15;
                    _restTotalSeconds =
                        math.max(_restTotalSeconds, _restRemainingSeconds);
                  });
                },
                onSkipRest: () {
                  _playCue(heavy: true);
                  setState(() {
                    _restRemainingSeconds = 0;
                    _syncActiveExerciseCountdown(forceReset: true);
                  });
                },
                onQuickLogExercise: _openQuickSetLog,
                preferPoseGuide: _preferPoseGuide,
                onToggleDemoMode: () {
                  setState(() => _preferPoseGuide = !_preferPoseGuide);
                },
              )
            else
              Stack(
                children: [
                  CustomScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    slivers: [
                      TempoSliverHeader(
                        title: widget.workout.title,
                        showBackButton: true,
                        actions: [
                          TempoHeaderAction(
                            buttonKey: _menuButtonKey,
                            tooltip: 'Workout options',
                            icon: Icon(
                              CupertinoIcons.ellipsis_vertical,
                              color: c.textPrimary,
                              size: 19,
                            ),
                            onPressed: _openHeaderMenu,
                          ),
                        ],
                      ),
                      SliverPadding(
                        padding: EdgeInsets.fromLTRB(
                          18,
                          8,
                          18,
                          MediaQuery.paddingOf(context).bottom + 116,
                        ),
                        sliver: SliverList.list(
                          children: [
                              // Return-to-Pocket-Trainer banner if user peeked at Preview mid-workout
                              if (_engine.hasStarted && !_guidedMode) ...[
                                GestureDetector(
                                  onTap: () {
                                    HapticFeedback.selectionClick();
                                    setState(() => _guidedMode = true);
                                  },
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 16,
                                      vertical: 14,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.accent,
                                      borderRadius: BorderRadius.circular(22),
                                    ),
                                    child: Row(
                                      children: [
                                        const Icon(
                                          CupertinoIcons.play_circle_fill,
                                          color: Colors.white,
                                          size: 22,
                                        ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              const Text(
                                                'Return to Pocket Trainer',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                              Text(
                                                _restRemainingSeconds > 0
                                                    ? 'Rest break ${_formatTime(_restRemainingSeconds)} remaining'
                                                    : 'Live session ${_formatTime(_engine.elapsedSeconds)}',
                                                style: TextStyle(
                                                  color: Colors.white
                                                      .withValues(alpha: 0.88),
                                                  fontSize: 12.5,
                                                  fontWeight: FontWeight.w500,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const Icon(
                                          CupertinoIcons.chevron_right,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 14),
                              ],

                              // 1. Solid Nutrition-Style Workout Preview Deck with quiet dotted accent
                              AppleCard(
                                key: _previewDeckKey,
                                borderRadius: 24,
                                padding: EdgeInsets.zero,
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(24),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: TempoSubtleHalftoneOverlay(
                                          color: c.accent,
                                          cellSize: 10.5,
                                          dotRadius: 1.0,
                                          opacity: c.isDark ? 0.72 : 0.65,
                                          center: const Alignment(0.86, -0.78),
                                          elliptical: true,
                                          radiusFactor: 0.72,
                                        ),
                                      ),
                                      Padding(
                                        padding: const EdgeInsets.all(18),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    _categoryLabel.toUpperCase(),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: c.textSecondary,
                                                      fontSize: 11,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      letterSpacing: 0.85,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                TempoInvertedPill(
                                                  label: widget.workout.level,
                                                ),
                                              ],
                                            ),
                                            if (widget.workout.description !=
                                                    null &&
                                                widget.workout.description!
                                                    .trim()
                                                    .isNotEmpty) ...[
                                              const SizedBox(height: 6),
                                              Text(
                                                widget.workout.description!
                                                    .trim(),
                                                maxLines: 2,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: c.textSecondary,
                                                  fontSize: 13.5,
                                                  height: 1.42,
                                                ),
                                              ),
                                            ],
                                            const SizedBox(height: 14),

                                            // Hairline-divided Metrics Trio (zero nested boxes)
                                            TempoHairlineStatGrid(
                                              cells: [
                                                TempoStatCell(
                                                  label: 'Duration',
                                                  value:
                                                      widget.workout.duration,
                                                ),
                                                TempoStatCell(
                                                  label: 'Exercises',
                                                  value: '${exercises.length}',
                                                ),
                                                TempoStatCell(
                                                  label: 'Est. Burn',
                                                  value: '$previewKcal',
                                                  unit: 'kcal',
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 14),

                                            // Rest Break Preference (BitChordSegmentedSlider)
                                            Row(
                                              children: [
                                                Text(
                                                  'Rest between exercises',
                                                  style: TextStyle(
                                                    color: c.textSecondary,
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 8),
                                            BitChordSegmentedSlider(
                                              labels: _restLabels,
                                              selectedIndex: restIndex,
                                              onChanged: (idx) =>
                                                  _setRestDuration(
                                                _restOptions[idx],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                              const SizedBox(height: 20),

                              // 2. Clean Exercise List (tap any row to preview form)
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(4, 0, 4, 10),
                                child: Row(
                                  children: [
                                    Text(
                                      'Exercises',
                                      style: TextStyle(
                                        color: c.textPrimary,
                                        fontSize: 18,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: -0.3,
                                      ),
                                    ),
                                    const Spacer(),
                                    Text(
                                      'Tap to preview form',
                                      style: TextStyle(
                                        color: c.textTertiary,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              AppleCard(
                                key: _exerciseListKey,
                                borderRadius: 24,
                                padding:
                                    const EdgeInsets.symmetric(vertical: 6),
                                child: Column(
                                  children: List.generate(
                                    exercises.length,
                                    (idx) {
                                      final ex = exercises[idx];
                                      final isDone =
                                          _engine.isExerciseVerified(idx);
                                      final guideEntry = ex.guideEntry;
                                      return Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (idx > 0)
                                            Divider(
                                              height: 0.6,
                                              thickness: 0.6,
                                              indent: 68,
                                              endIndent: 16,
                                              color: c.divider,
                                            ),
                                          InkWell(
                                            onTap: () =>
                                                _openExercisePreviewSheet(ex),
                                            child: Padding(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                horizontal: 14,
                                                vertical: 11,
                                              ),
                                              child: Row(
                                                children: [
                                                  if (guideEntry != null &&
                                                      !isDone)
                                                    WorkoutGuideThumbnail(
                                                      entry: guideEntry,
                                                      size: 42,
                                                      borderRadius: 12,
                                                    )
                                                  else
                                                    Container(
                                                      width: 42,
                                                      height: 42,
                                                      decoration: BoxDecoration(
                                                        color: isDone
                                                            ? const Color(
                                                                0xFF34C759,
                                                              )
                                                            : c.searchBg,
                                                        borderRadius:
                                                            BorderRadius
                                                                .circular(12),
                                                      ),
                                                      child: Center(
                                                        child: isDone
                                                            ? const Icon(
                                                                CupertinoIcons
                                                                    .checkmark_alt,
                                                                size: 18,
                                                                color: Colors
                                                                    .white,
                                                              )
                                                            : Text(
                                                                '${idx + 1}',
                                                                style: TextStyle(
                                                                  color: c
                                                                      .textPrimary,
                                                                  fontSize:
                                                                      13.5,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  fontFeatures: const [
                                                                    FontFeature
                                                                        .tabularFigures(),
                                                                  ],
                                                                ),
                                                              ),
                                                      ),
                                                    ),
                                                  const SizedBox(width: 12),
                                                  Expanded(
                                                    child: Column(
                                                      crossAxisAlignment:
                                                          CrossAxisAlignment
                                                              .start,
                                                      children: [
                                                        Text(
                                                          ex.name,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color:
                                                                c.textPrimary,
                                                            fontSize: 15,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
                                                        Text(
                                                          guideEntry != null
                                                              ? '${guideEntry.primaryMuscle} · ${guideEntry.equipment} · ${_formatDurationCompact(ex.duration)}'
                                                              : _formatDurationCompact(
                                                                  ex.duration,
                                                                ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color:
                                                                c.textSecondary,
                                                            fontSize: 12.5,
                                                            fontWeight:
                                                                FontWeight.w500,
                                                            fontFeatures: const [
                                                              FontFeature
                                                                  .tabularFigures(),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  Icon(
                                                    CupertinoIcons
                                                        .play_circle_fill,
                                                    size: 22,
                                                    color: c.accent.withValues(
                                                      alpha: 0.85,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),

                  // 3. Rounded Top-Left & Top-Right Bottom Dock CTA Bar
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      padding: EdgeInsets.fromLTRB(
                        18,
                        14,
                        18,
                        MediaQuery.paddingOf(context).bottom + 14,
                      ),
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(28),
                        ),
                        border: Border(
                          top: BorderSide(
                            color: c.isDark
                                ? Colors.white.withValues(alpha: 0.08)
                                : Colors.black.withValues(alpha: 0.05),
                            width: 0.8,
                          ),
                        ),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                              alpha: c.isDark ? 0.32 : 0.08,
                            ),
                            blurRadius: 20,
                            offset: const Offset(0, -6),
                          ),
                        ],
                      ),
                      child: TempoBouncyButton(
                        key: _startCtaKey,
                        height: 54,
                        onPressed: _engine.hasStarted
                            ? () {
                                HapticFeedback.selectionClick();
                                setState(() => _guidedMode = true);
                              }
                            : _toggleTimer,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const Icon(
                              CupertinoIcons.play_fill,
                              size: 18,
                              color: Colors.white,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              _engine.hasStarted
                                  ? 'Return to Pocket Trainer'
                                  : 'Start Workout',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),

            // Full-screen Impeller-Safe 3-2-1-GO Countdown Overlay with
            // bottom-to-top Dither Wave reveal transition into Pocket Trainer
            if (_isCountingDown)
              Positioned.fill(
                child: _SessionCountdownOverlay(
                  workoutTitle: widget.workout.title,
                  onRevealStart: () => _startTimerTicking(
                    keepOverlayMounted: true,
                  ),
                  onComplete: () {
                    if (!_engine.isRunning) {
                      _startTimerTicking();
                    } else if (mounted) {
                      setState(() => _isCountingDown = false);
                    }
                  },
                  onCancel: () => setState(() => _isCountingDown = false),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Impeller-safe frosted 3-2-1-GO countdown overlay with a full-screen
/// bottom-to-top multicolored Dither Wave wipe transition into live workout
/// content (never wraps BackdropFilter inside FadeTransition/Opacity).
class _SessionCountdownOverlay extends StatefulWidget {
  final String workoutTitle;
  final VoidCallback? onRevealStart;
  final VoidCallback onComplete;
  final VoidCallback onCancel;

  const _SessionCountdownOverlay({
    required this.workoutTitle,
    this.onRevealStart,
    required this.onComplete,
    required this.onCancel,
  });

  @override
  State<_SessionCountdownOverlay> createState() =>
      _SessionCountdownOverlayState();
}

class _SessionCountdownOverlayState extends State<_SessionCountdownOverlay>
    with TickerProviderStateMixin {
  late final AnimationController _beatController;
  late final AnimationController _revealController;
  late final AnimationController _wipeController;

  /// Steps: 3 -> 2 -> 1 -> 0 ("GO")
  int _step = 3;
  bool _finished = false;
  bool _isWiping = false;

  @override
  void initState() {
    super.initState();
    _revealController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..forward();

    _wipeController = AnimationController(
      vsync: this,
      duration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 780),
      ),
    );

    _beatController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 920),
    )..addStatusListener(_onBeatStatus);

    HapticFeedback.mediumImpact();
    WorkoutSoundService.instance.playCountdownTick();
    _beatController.forward(from: 0);
  }

  void _onBeatStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !mounted || _finished) return;

    if (_step > 1) {
      setState(() => _step--);
      HapticFeedback.mediumImpact();
      WorkoutSoundService.instance.playCountdownTick();
      _beatController.forward(from: 0);
    } else if (_step == 1) {
      setState(() => _step = 0); // "GO"
      HapticFeedback.heavyImpact();
      WorkoutSoundService.instance.playCountdownGo();
      _beatController.duration = const Duration(milliseconds: 520);
      _beatController.forward(from: 0);
    } else {
      _complete();
    }
  }

  Future<void> _complete() async {
    if (_finished) return;
    _finished = true;
    final appearance = TempoAppearanceService.instance.value;
    final reduced = appearance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);

    widget.onRevealStart?.call();

    if (appearance.ditherWaves && !reduced) {
      _wipeController.duration = TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 780),
      );
      setState(() => _isWiping = true);
      await _wipeController.forward(from: 0.0);
    } else {
      await _revealController.reverse();
    }
    if (mounted) widget.onComplete();
  }

  Future<void> _cancel() async {
    if (_finished) return;
    _finished = true;
    HapticFeedback.selectionClick();
    WorkoutSoundService.instance.stop();
    await _revealController.reverse();
    if (mounted) widget.onCancel();
  }

  @override
  void dispose() {
    WorkoutSoundService.instance.stop();
    _beatController.dispose();
    _revealController.dispose();
    _wipeController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final allowBlur = TempoAppearanceService.instance.value.allowDynamicBlur;
    final label = _step > 0 ? '$_step' : 'GO';

    final body = AnimatedBuilder(
      animation: _revealController,
      builder: (context, child) {
        final v = Curves.easeOutCubic.transform(_revealController.value);
        final scrimAlpha = (c.isDark ? 0.78 : 0.84) * v;
        return Container(
          color: (c.isDark ? Colors.black : Colors.white)
              .withValues(alpha: scrimAlpha),
          child: Opacity(opacity: v, child: child),
        );
      },
      child: SafeArea(
        child: Column(
          children: [
            const Spacer(flex: 2),
            Text(
              'Get ready',
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.2,
              ),
            ),
            const SizedBox(height: 6),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Text(
                widget.workoutTitle,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
            ),
            const SizedBox(height: 44),
            AnimatedBuilder(
              animation: _beatController,
              builder: (_, __) {
                final t = _beatController.value;
                final popCurve = Curves.easeOutBack.transform(
                  (t / 0.35).clamp(0.0, 1.0),
                );
                final exitT = ((t - 0.78) / 0.22).clamp(0.0, 1.0);
                final scale = _step > 0
                    ? (1.38 - 0.38 * popCurve) * (1.0 - 0.14 * exitT)
                    : (0.72 + 0.34 * popCurve);
                final opacity =
                    (t / 0.14).clamp(0.0, 1.0) * (1.0 - exitT * 0.85);
                final ringProgress = _step > 0 ? (1.0 - t) : 1.0;

                return SizedBox(
                  width: 196,
                  height: 196,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      Container(
                        width: 196,
                        height: 196,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: c.accent.withValues(
                            alpha: c.isDark ? 0.08 : 0.06,
                          ),
                        ),
                      ),
                      CustomPaint(
                        size: const Size(184, 184),
                        painter: _CountdownRingPainter(
                          progress: ringProgress,
                          trackColor: c.divider,
                          activeColor: c.accent,
                        ),
                      ),
                      Opacity(
                        opacity: opacity.clamp(0.0, 1.0),
                        child: Transform.scale(
                          scale: scale.clamp(0.5, 1.6),
                          child: Text(
                            label,
                            style: TextStyle(
                              color: _step == 0 ? c.accent : c.textPrimary,
                              fontSize: _step > 0 ? 78 : 56,
                              fontWeight: FontWeight.w800,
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
                );
              },
            ),
            const Spacer(flex: 3),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                TempoLiquidButton(
                  primary: false,
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 22),
                  onPressed: _cancel,
                  child: const Text('Cancel', style: TextStyle(fontSize: 14.5)),
                ),
                const SizedBox(width: 14),
                TempoBouncyButton(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 26),
                  onPressed: _complete,
                  child: const Text('Skip', style: TextStyle(fontSize: 14.5)),
                ),
              ],
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );

    final Widget frostedOverlay = allowBlur
        ? ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
              child: body,
            ),
          )
        : body;

    if (!_isWiping) return frostedOverlay;

    return IgnorePointer(
      child: Stack(
        fit: StackFit.expand,
        children: [
          AnimatedBuilder(
            animation: _wipeController,
            builder: (context, child) => ClipPath(
              clipper: TempoDitherWipeClipper(progress: _wipeController.value),
              child: child,
            ),
            child: frostedOverlay,
          ),
          TempoDitherScreenWipe(
            progress: _wipeController,
            palette: TempoDitherWavePalette.workoutIgnite,
          ),
        ],
      ),
    );
  }
}

class _CountdownRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color activeColor;

  const _CountdownRingPainter({
    required this.progress,
    required this.trackColor,
    required this.activeColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    const strokeWidth = 7.0;
    final radius = (size.width - strokeWidth) / 2;

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeWidth,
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
          ..strokeWidth = strokeWidth
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CountdownRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.activeColor != activeColor;
}
