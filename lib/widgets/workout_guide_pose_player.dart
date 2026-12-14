import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/workout_guide_entry.dart';
import '../theme/app_colors.dart';

/// Crisp monochrome peak-pose (Frame 2) thumbnail for an exercise from
/// `bryllim/workout-guide`, tinted cleanly to Light or Dark Mode ink with zero
/// background box or Impeller `BackdropFilter` overhead inside lists.
class WorkoutGuideThumbnail extends StatelessWidget {
  final WorkoutGuideEntry entry;
  final double size;
  final double borderRadius;
  final bool highlighted;
  final Color? tintOverride;
  final Color? backgroundOverride;

  const WorkoutGuideThumbnail({
    super.key,
    required this.entry,
    this.size = 44,
    this.borderRadius = 13,
    this.highlighted = false,
    this.tintOverride,
    this.backgroundOverride,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bg = backgroundOverride ??
        (highlighted ? c.accentSoft : (c.isDark ? c.cardAlt : c.searchBg));
    final tint = tintOverride ??
        (highlighted ? (c.isDark ? c.accent : c.textPrimary) : c.textPrimary);

    return Container(
      width: size,
      height: size,
      padding: EdgeInsets.all((size * 0.10).clamp(3.0, 8.0)),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(borderRadius),
        border: Border.all(
          color: highlighted
              ? c.accent.withValues(alpha: c.isDark ? 0.55 : 0.45)
              : c.cardBorder,
          width: highlighted ? 1.1 : 0.8,
        ),
      ),
      child: Image.asset(
        entry.thumbnailAssetPath,
        color: tint,
        colorBlendMode: BlendMode.srcIn,
        fit: BoxFit.contain,
        cacheWidth: (size * 3).round().clamp(96, 256),
        filterQuality: FilterQuality.medium,
        errorBuilder: (_, __, ___) => Icon(
          Icons.fitness_center_rounded,
          size: size * 0.44,
          color: c.iconSecondary,
        ),
      ),
    );
  }
}

/// Impeller-native 3-frame animated exercise pose player backed by
/// `bryllim/workout-guide` monochrome lossless WebP frames (`1 → 2 → 3 → 2`).
///
/// - Zero video decoder lag — plays instantly inline inside active workout
///   stages, exercise cards, and builder previews without leaving the screen.
/// - Respects `MediaQuery.disableAnimationsOf(context)` (freezes on peak Frame 2
///   while preserving manual tap-to-step).
/// - Automatically pauses its timer when `TickerMode` is disabled.
class WorkoutGuidePosePlayer extends StatefulWidget {
  final WorkoutGuideEntry entry;
  final double borderRadius;
  final bool compact;
  final bool autoPlay;
  final bool showMetaPills;
  final double? height;

  /// Optional pill action button (e.g., to switch back to MP4 video if available).
  final String? secondaryActionLabel;
  final IconData? secondaryActionIcon;
  final VoidCallback? onSecondaryAction;

  const WorkoutGuidePosePlayer({
    super.key,
    required this.entry,
    this.borderRadius = 24,
    this.compact = false,
    this.autoPlay = true,
    this.showMetaPills = true,
    this.height,
    this.secondaryActionLabel,
    this.secondaryActionIcon,
    this.onSecondaryAction,
  });

  @override
  State<WorkoutGuidePosePlayer> createState() => _WorkoutGuidePosePlayerState();
}

class _WorkoutGuidePosePlayerState extends State<WorkoutGuidePosePlayer> {
  // Ping-pong sequence: Start (1) -> Peak (2) -> End (3) -> Peak (2)
  static const List<int> _sequence = <int>[1, 2, 3, 2];

  Timer? _timer;
  int _seqCursor = 1; // Start on Peak (Frame 2) for instant recognition
  bool _isPlaying = true;
  bool _didPrecache = false;

  int get _activeFrame => _sequence[_seqCursor];

  @override
  void initState() {
    super.initState();
    _isPlaying = widget.autoPlay;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_didPrecache) {
      _didPrecache = true;
      _precacheFrames();
    }
    _syncTimer();
  }

  @override
  void didUpdateWidget(covariant WorkoutGuidePosePlayer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entry.slug != widget.entry.slug) {
      _seqCursor = 1;
      _precacheFrames();
    }
    if (oldWidget.autoPlay != widget.autoPlay) {
      _isPlaying = widget.autoPlay;
    }
    _syncTimer();
  }

  void _precacheFrames() {
    for (final path in widget.entry.frameAssetPaths) {
      precacheImage(AssetImage(path), context).catchError((_) {});
    }
  }

  void _syncTimer() {
    _timer?.cancel();
    _timer = null;

    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final tickerActive = TickerMode.of(context);
    if (!_isPlaying || reducedMotion || !tickerActive) return;

    const stepDuration = Duration(milliseconds: 650);
    _timer = Timer.periodic(stepDuration, (_) {
      if (!mounted) return;
      setState(() {
        _seqCursor = (_seqCursor + 1) % _sequence.length;
      });
    });
  }

  void _togglePlayPause() {
    HapticFeedback.selectionClick();
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (reducedMotion) {
      // Under reduced motion, tapping cleanly steps through frames 1 -> 2 -> 3
      setState(() {
        _seqCursor = (_seqCursor + 1) % 3;
      });
      return;
    }
    setState(() {
      _isPlaying = !_isPlaying;
    });
    _syncTimer();
  }

  void _jumpToFrame(int frameIndex) {
    HapticFeedback.selectionClick();
    final idx = switch (frameIndex) {
      1 => 0,
      2 => 1,
      _ => 2,
    };
    setState(() {
      _seqCursor = idx;
      _isPlaying = false;
    });
    _syncTimer();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final stageBg = c.isDark ? const Color(0xFF15161A) : c.cardAlt;
    final figureColor = c.textPrimary;
    final aspect = widget.compact ? 2.15 : (16 / 10);

    return Container(
      decoration: BoxDecoration(
        color: stageBg,
        borderRadius: BorderRadius.circular(widget.borderRadius),
        border: Border.all(color: c.cardBorder, width: 0.9),
        boxShadow: c.isDark
            ? null
            : [
                BoxShadow(
                  color: c.shadow,
                  blurRadius: 16,
                  offset: const Offset(0, 6),
                ),
              ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(widget.borderRadius),
        child: widget.height != null
            ? SizedBox(
                height: widget.height,
                width: double.infinity,
                child: _buildPoseCanvas(
                  c: c,
                  figureColor: figureColor,
                  reducedMotion: reducedMotion,
                ),
              )
            : AspectRatio(
                aspectRatio: aspect,
                child: _buildPoseCanvas(
                  c: c,
                  figureColor: figureColor,
                  reducedMotion: reducedMotion,
                ),
              ),
      ),
    );
  }

  Widget _buildPoseCanvas({
    required AppColors c,
    required Color figureColor,
    required bool reducedMotion,
  }) {
    return Stack(
            fit: StackFit.expand,
            children: [
              // Subtle studio radial vignette behind the monochrome pose
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    center: Alignment.center,
                    radius: 0.95,
                    colors: c.isDark
                        ? [
                            Colors.white.withValues(alpha: 0.045),
                            Colors.transparent,
                          ]
                        : [
                            Colors.white.withValues(alpha: 0.92),
                            c.searchBg.withValues(alpha: 0.45),
                          ],
                  ),
                ),
              ),

              // Tappable 3-frame animated pose canvas
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _togglePlayPause,
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    widget.compact ? 16 : 24,
                    widget.compact ? 12 : 34,
                    widget.compact ? 16 : 24,
                    widget.compact ? 30 : 40,
                  ),
                  child: AnimatedSwitcher(
                    duration: reducedMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 140),
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: Image.asset(
                      widget.entry.frameAssetPath(_activeFrame),
                      key: ValueKey('${widget.entry.slug}_$_activeFrame'),
                      color: figureColor,
                      colorBlendMode: BlendMode.srcIn,
                      fit: BoxFit.contain,
                      cacheWidth: widget.compact ? 320 : 512,
                      gaplessPlayback: true,
                      filterQuality: FilterQuality.medium,
                      errorBuilder: (_, __, ___) => Center(
                        child: Icon(
                          Icons.fitness_center_rounded,
                          size: 36,
                          color: c.iconSecondary,
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Top-left equipment / muscle pill & optional switch-to-video button
              if (widget.showMetaPills || widget.onSecondaryAction != null)
                Positioned(
                  left: 10,
                  right: 10,
                  top: 10,
                  child: Row(
                    children: [
                      if (widget.showMetaPills)
                        Flexible(
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: c.card.withValues(
                                alpha: c.isDark ? 0.86 : 0.90,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: c.cardBorder,
                                width: 0.8,
                              ),
                            ),
                            child: Text(
                              '${widget.entry.primaryMuscle} · ${widget.entry.equipment}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                      const Spacer(),
                      if (widget.onSecondaryAction != null &&
                          widget.secondaryActionLabel != null)
                        GestureDetector(
                          onTap: () {
                            HapticFeedback.selectionClick();
                            widget.onSecondaryAction!();
                          },
                          child: Container(
                            height: 30,
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: c.card.withValues(
                                alpha: c.isDark ? 0.86 : 0.92,
                              ),
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: c.cardBorder,
                                width: 0.8,
                              ),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (widget.secondaryActionIcon != null) ...[
                                  Icon(
                                    widget.secondaryActionIcon,
                                    size: 14,
                                    color: c.textPrimary,
                                  ),
                                  const SizedBox(width: 4),
                                ],
                                Text(
                                  widget.secondaryActionLabel!,
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),

              // Bottom-center 3-step pose indicator & Play/Pause toggle
              Positioned(
                left: 10,
                right: 10,
                bottom: 8,
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    // 3 clickable frame dots (Start / Peak / End)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: c.card.withValues(alpha: c.isDark ? 0.84 : 0.90),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: c.cardBorder, width: 0.7),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (final idx in const [1, 2, 3])
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _jumpToFrame(idx),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                  vertical: 2,
                                ),
                                child: AnimatedContainer(
                                  duration: reducedMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 160),
                                  width: _activeFrame == idx ? 16 : 6,
                                  height: 6,
                                  decoration: BoxDecoration(
                                    color: _activeFrame == idx
                                        ? c.accent
                                        : c.textTertiary.withValues(alpha: 0.45),
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                ),
                              ),
                            ),
                          const SizedBox(width: 4),
                          Text(
                            '$_activeFrame/3',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Compact Play / Pause pill (or Next Pose under reduced motion)
                    GestureDetector(
                      onTap: _togglePlayPause,
                      child: Container(
                        height: 28,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        decoration: BoxDecoration(
                          color:
                              c.card.withValues(alpha: c.isDark ? 0.84 : 0.90),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: c.cardBorder, width: 0.7),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              reducedMotion
                                  ? Icons.skip_next_rounded
                                  : (_isPlaying
                                      ? Icons.pause_rounded
                                      : Icons.play_arrow_rounded),
                              size: 15,
                              color: c.textPrimary,
                            ),
                            const SizedBox(width: 3),
                            Text(
                              reducedMotion
                                  ? 'Step'
                                  : (_isPlaying ? 'Pause' : 'Play'),
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          );
  }
}
