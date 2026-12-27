import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/cupertino.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jiggicons/jiggicons.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';
import 'bitchord_glass_lens.dart';
import 'bitchord_pill_motion.dart';
import 'liquid_glass_surface.dart';
import 'tempo_jigg_icon.dart';
import 'tempo_morph_route.dart';

class LiquidGlassNavItem {
  final String label;
  final IconData icon;
  final IconData activeIcon;
  final String? jiggIconName;

  const LiquidGlassNavItem({
    required this.label,
    required this.icon,
    required this.activeIcon,
    this.jiggIconName,
  });
}

/// BitChord-calibrated floating Liquid Glass Navigation Bar powered by:
/// - **BitChord / Kyant0 7-band chromatic dispersion circular-dome shader**
///   (`shaders/liquid_glass_lens.frag`, `LENS_HEIGHT = 12 dp`, `LENS_AMOUNT = 14 dp`)
///   running inside a single zero-allocation pooled `RenderProxyBox`
///   (`BackdropFilterLayer`) with 0-frame lag `paint()` coordinates.
/// - **BitChord 120Hz `BitChordPillMotion`** (`1/240 s` semi-implicit Euler
///   substeps, decoupled X/Y lift springs, `PILL_GROW_HEIGHT = 9 dp` overhang,
///   `FOLLOW_TAU = 0.05 s` smooth finger/hover chase, edge rubber-band, and
///   2nd-derivative `±12%` acceleration squash).
/// - **Zero-rebuild glide pipeline:** Outer dock and tab icons stay isolated in
///   `RepaintBoundary` layers while the flat resting pill and lifted crystal
///   lens repaint directly from `BitChordPillMotion` (`0` `setState` calls and
///   `0` shader allocations per frame).
/// - **Full Appearance settings integration:** Honors `Reduce animation`,
///   `Reduce Dynamic Blur`, `Liquid Glass`, and `Better Performance for Glass`.
class LiquidGlassNavBar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final VoidCallback? onProfileDoubleTap;
  final VoidCallback? onAskTempoTap;
  final GlobalKey? askTempoButtonKey;
  final String? profileName;
  final String? profileAvatarPath;
  final List<LiquidGlassNavItem> items;

  const LiquidGlassNavBar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    this.onProfileDoubleTap,
    this.onAskTempoTap,
    this.askTempoButtonKey,
    this.profileName,
    this.profileAvatarPath,
    this.items = const [
      LiquidGlassNavItem(
        label: 'Summary',
        icon: CupertinoIcons.heart,
        activeIcon: CupertinoIcons.heart_fill,
        jiggIconName: 'heart',
      ),
      LiquidGlassNavItem(
        label: 'Workout',
        icon: CupertinoIcons.bolt_circle,
        activeIcon: CupertinoIcons.bolt_circle_fill,
        jiggIconName: 'dumbbell',
      ),
      LiquidGlassNavItem(
        label: 'Nutrition',
        icon: Icons.eco_outlined,
        activeIcon: Icons.eco_rounded,
      ),
      LiquidGlassNavItem(
        label: 'Progress',
        icon: CupertinoIcons.chart_bar_square,
        activeIcon: CupertinoIcons.chart_bar_square_fill,
        jiggIconName: 'trophy',
      ),
      LiquidGlassNavItem(
        label: 'Profile',
        icon: CupertinoIcons.person_crop_circle,
        activeIcon: CupertinoIcons.person_crop_circle_fill,
      ),
    ],
  });

  @override
  State<LiquidGlassNavBar> createState() => _LiquidGlassNavBarState();
}

class _LiquidGlassNavBarState extends State<LiquidGlassNavBar>
    with TickerProviderStateMixin {
  ui.FragmentProgram? _program;

  late final BitChordPillMotion _motion;
  late final ValueNotifier<int> _activeVisualIndex;

  /// Per-tab SF-Symbols-inspired spring click bounce animation (Profile avatar)
  late final AnimationController _iconBounceController;
  int _bouncingTabIndex = -1;

  /// Per-tab Jiggicon spring controllers
  late List<JiggIconController> _jiggControllers;

  Timer? _jiggPlayTimer;
  Timer? _holdLiftTimer;
  DateTime? _lastProfileTapTime;
  int? _lastTriggeredTab;
  int _lastHapticIndex = 0;

  // Low-slop pointer scrub state (eliminates Flutter's 18 dp horizontal drag deadzone)
  int? _activePointerId;
  Offset _pointerDownLocal = Offset.zero;
  bool _isScrubbing = false;
  bool _isHovering = false;
  double _currentTotalWidth = 0.0;

  @override
  void initState() {
    super.initState();
    _lastHapticIndex = widget.currentIndex;
    _activeVisualIndex = ValueNotifier<int>(widget.currentIndex);

    _motion = BitChordPillMotion(
      vsync: this,
      initialIndex: widget.currentIndex,
    )..reduceMotion = TempoAppearanceService.instance.reduceAnimation;

    _loadShader();

    final speed = TempoAnimationSpeedService.instance;
    _iconBounceController = AnimationController(
      vsync: this,
      duration: speed.scale(const Duration(milliseconds: 420)),
    );
    _jiggControllers = List<JiggIconController>.generate(
      widget.items.length,
      (_) => JiggIconController(),
    );

    speed.notifier.addListener(_syncSpeedDurations);
    TempoAppearanceService.instance.notifier.addListener(_syncAppearance);
  }

  void _syncAppearance() {
    if (!mounted) return;
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    _motion.reduceMotion = reduced;
  }

  void _syncSpeedDurations() {
    final speed = TempoAnimationSpeedService.instance;
    _iconBounceController.duration =
        speed.scale(const Duration(milliseconds: 420));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _motion.reduceMotion = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
  }

  Future<void> _loadShader() async {
    final existing = TempoLiquidShaderCache.program;
    if (existing != null) {
      _program = existing;
      return;
    }
    final program = await TempoLiquidShaderCache.load();
    if (program != null && mounted) {
      setState(() => _program = program);
    }
  }

  @override
  void didUpdateWidget(covariant LiquidGlassNavBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.items.length != widget.items.length) {
      for (final ctrl in _jiggControllers) {
        ctrl.dispose();
      }
      _jiggControllers = List<JiggIconController>.generate(
        widget.items.length,
        (_) => JiggIconController(),
      );
    }
    if (oldWidget.currentIndex != widget.currentIndex && !_isScrubbing) {
      _lastHapticIndex = widget.currentIndex;
      if (!_isHovering) {
        _activeVisualIndex.value = widget.currentIndex;
        _motion.animateTo(widget.currentIndex);
      }
      if (_lastTriggeredTab != widget.currentIndex) {
        _triggerIconBounce(widget.currentIndex, delayed: true);
      }
      _lastTriggeredTab = null;
    }
  }

  @override
  void dispose() {
    TempoAnimationSpeedService.instance.notifier
        .removeListener(_syncSpeedDurations);
    TempoAppearanceService.instance.notifier.removeListener(_syncAppearance);
    _jiggPlayTimer?.cancel();
    _holdLiftTimer?.cancel();
    _motion.dispose();
    _activeVisualIndex.dispose();
    _iconBounceController.dispose();
    for (final ctrl in _jiggControllers) {
      ctrl.dispose();
    }
    super.dispose();
  }

  void _triggerIconBounce(int index, {bool delayed = false}) {
    _jiggPlayTimer?.cancel();
    if (_motion.reduceMotion) return;
    void playNow() {
      if (!mounted) return;
      _bouncingTabIndex = index;
      _iconBounceController.forward(from: 0);
      if (index >= 0 && index < _jiggControllers.length) {
        _jiggControllers[index].play();
      }
    }

    if (!delayed) {
      playNow();
      return;
    }
    _jiggPlayTimer = Timer(const Duration(milliseconds: 70), playNow);
  }

  double _dxToUnclampedPos(double localDx, double totalWidth) {
    if (totalWidth <= 0 || widget.items.isEmpty) return 0.0;
    final tabWidth = totalWidth / widget.items.length;
    return (localDx - tabWidth * 0.5) / tabWidth;
  }

  int _posToIndex(double pos) =>
      pos.round().clamp(0, widget.items.length - 1);

  void _enterScrubMode(double localDx, double totalWidth) {
    if (_isScrubbing) return;
    _holdLiftTimer?.cancel();
    _jiggPlayTimer?.cancel();
    _isScrubbing = true;
    final rawPos = _dxToUnclampedPos(localDx, totalWidth);
    final nearest = _posToIndex(rawPos);
    _lastHapticIndex = nearest;
    _activeVisualIndex.value = nearest;
    _motion.startDrag();
    _motion.dragTo(rawPos, itemCount: widget.items.length);
    HapticFeedback.lightImpact();
  }

  void _handlePointerDown(PointerDownEvent event, double totalWidth) {
    if (_activePointerId != null) return;
    if (event.kind == PointerDeviceKind.mouse &&
        event.buttons != kPrimaryButton) {
      return;
    }
    _activePointerId = event.pointer;
    _pointerDownLocal = event.localPosition;
    _isScrubbing = false;
    _holdLiftTimer?.cancel();

    // Holding a thumb briefly (110 ms) lifts the BitChord crystal lens right
    // under your finger with zero horizontal movement required!
    _holdLiftTimer = Timer(const Duration(milliseconds: 110), () {
      if (!mounted || _activePointerId != event.pointer || _isScrubbing) return;
      _enterScrubMode(_pointerDownLocal.dx, _currentTotalWidth);
    });
  }

  void _handlePointerMove(PointerMoveEvent event, double totalWidth) {
    if (event.pointer != _activePointerId) return;
    final dx = (event.localPosition.dx - _pointerDownLocal.dx).abs();
    final dy = (event.localPosition.dy - _pointerDownLocal.dy).abs();

    if (!_isScrubbing) {
      // Responsive 6 dp threshold (3× faster engagement than Flutter's 18 dp drag slop)
      if (dx >= 6.0 && dx >= dy * 0.8) {
        _enterScrubMode(event.localPosition.dx, totalWidth);
      } else if (dy > 24.0) {
        _holdLiftTimer?.cancel();
      }
      return;
    }

    final rawPos = _dxToUnclampedPos(event.localPosition.dx, totalWidth);
    _motion.dragTo(rawPos, itemCount: widget.items.length);

    final nearest = _posToIndex(rawPos);
    if (nearest != _lastHapticIndex) {
      _lastHapticIndex = nearest;
      _activeVisualIndex.value = nearest;
      HapticFeedback.selectionClick();
      _triggerIconBounce(nearest);
    }
  }

  void _handlePointerUp(PointerUpEvent event, double totalWidth) {
    if (event.pointer != _activePointerId) return;
    _holdLiftTimer?.cancel();
    _activePointerId = null;

    if (_isScrubbing) {
      _isScrubbing = false;
      // Match BitChord (FloatingTabBar.kt:916): commit the exact tab under the
      // finger on lift so fast flicks always land where you release, while the
      // spring glides the lifted crystal lens smoothly into that slot!
      final targetIndex = _posToIndex(
        _dxToUnclampedPos(event.localPosition.dx, totalWidth),
      );
      _activeVisualIndex.value = targetIndex;
      _motion.release(targetIndex);
      if (targetIndex != widget.currentIndex) {
        _lastTriggeredTab = targetIndex;
        _triggerIconBounce(targetIndex, delayed: true);
        widget.onTap(targetIndex);
      } else {
        _triggerIconBounce(targetIndex);
      }
      return;
    }

    _handleTapAt(event.localPosition.dx, totalWidth);
  }

  void _handlePointerCancel(PointerCancelEvent event) {
    if (event.pointer != _activePointerId) return;
    _holdLiftTimer?.cancel();
    _activePointerId = null;
    if (_isScrubbing) {
      _isScrubbing = false;
      _activeVisualIndex.value = widget.currentIndex;
      _motion.release(widget.currentIndex);
    }
  }

  void _handleTapAt(double localDx, double totalWidth) {
    final index = _posToIndex(_dxToUnclampedPos(localDx, totalWidth));
    final isProfileTab = index == widget.items.length - 1;

    // Instant double-tap check on Profile tab (zero single-tap delay!)
    if (isProfileTab && widget.onProfileDoubleTap != null) {
      final now = DateTime.now();
      if (_lastProfileTapTime != null &&
          now.difference(_lastProfileTapTime!).inMilliseconds <= 320) {
        _lastProfileTapTime = null;
        HapticFeedback.mediumImpact();
        widget.onProfileDoubleTap!();
        return;
      }
      _lastProfileTapTime = now;
    } else {
      _lastProfileTapTime = null;
    }

    final switchingTab = index != widget.currentIndex;
    HapticFeedback.selectionClick();
    _lastTriggeredTab = index;
    _activeVisualIndex.value = index;
    if (switchingTab) {
      // BitChord behavior: tapping another tab lifts the crystal lens & glides!
      _motion.animateTo(index);
      _triggerIconBounce(index, delayed: true);
      widget.onTap(index);
    } else {
      _triggerIconBounce(index);
    }
  }

  // Only allow real pointer hover (mouse / trackpad / stylus) — never touch!
  bool _isPointerHoverDevice(PointerEvent event) =>
      event.kind != PointerDeviceKind.touch;

  void _handleHoverEnter(PointerEnterEvent event, double totalWidth) {
    if (!_isPointerHoverDevice(event) || _isScrubbing) return;
    _isHovering = true;
    final rawPos = _dxToUnclampedPos(event.localPosition.dx, totalWidth);
    _motion.startDrag();
    _motion.dragTo(rawPos, itemCount: widget.items.length);
    _activeVisualIndex.value = _posToIndex(rawPos);
  }

  void _handleHoverMove(PointerHoverEvent event, double totalWidth) {
    if (!_isPointerHoverDevice(event) || _isScrubbing) return;
    _isHovering = true;
    final rawPos = _dxToUnclampedPos(event.localPosition.dx, totalWidth);
    _motion.dragTo(rawPos, itemCount: widget.items.length);
    _activeVisualIndex.value = _posToIndex(rawPos);
  }

  void _handleHoverExit(PointerExitEvent event) {
    if (!_isHovering) return;
    _isHovering = false;
    if (!_isScrubbing) {
      _activeVisualIndex.value = widget.currentIndex;
      _motion.release(widget.currentIndex);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final isDark = c.isDark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final bottomPadding = MediaQuery.of(context).padding.bottom;

    return ValueListenableBuilder<TempoAppearanceSettings>(
      valueListenable: TempoAppearanceService.instance.notifier,
      builder: (context, appearance, _) {
        _motion.reduceMotion = appearance.reduceAnimation ||
            MediaQuery.disableAnimationsOf(context);

        final hasAskTempo = widget.onAskTempoTap != null;
        final hPad = hasAskTempo ? 14.0 : 18.0;
        final maxDockWidth = hasAskTempo ? 428.0 : 368.0;
        const capsuleHeight = 58.0;
        const capsuleRadius = capsuleHeight * 0.5;
        const coachGap = 10.0;
        const growHeight = BitChordPillMotion.pillGrowHeightDp;
        // Extra vertical allowance around the capsule so the lifted lens can
        // stand boldly past the top and bottom edges of the dock (+9 dp).
        const capsuleInsetV = 9.0;
        const dockBoxHeight = capsuleHeight + capsuleInsetV * 2.0;

        final pillDock = SizedBox(
          height: dockBoxHeight,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final totalWidth = constraints.maxWidth;
              _currentTotalWidth = totalWidth;
              final tabWidth = totalWidth / widget.items.length;
              _motion.stepDp = tabWidth;

              const restInset = 4.0;
              final restSize = Size(
                (tabWidth - restInset * 2.0).clamp(34.0, 140.0),
                (capsuleHeight - restInset * 2.0).clamp(36.0, 52.0),
              );
              const liftedH = capsuleHeight + growHeight;
              final minLiftedW = restSize.width + 6.0;
              final maxLiftedW = math.max(minLiftedW, tabWidth * 1.24);
              final liftedW = (liftedH * restSize.width / restSize.height)
                  .clamp(minLiftedW, maxLiftedW);
              final liftedSize = Size(liftedW, liftedH);

              final showLiftedGlass =
                  appearance.useLiquidGlass && !appearance.reduceAnimation;

              return MouseRegion(
                onEnter: (e) => _handleHoverEnter(e, totalWidth),
                onHover: (e) => _handleHoverMove(e, totalWidth),
                onExit: _handleHoverExit,
                child: Listener(
                  behavior: HitTestBehavior.opaque,
                  onPointerDown: (e) => _handlePointerDown(e, totalWidth),
                  onPointerMove: (e) => _handlePointerMove(e, totalWidth),
                  onPointerUp: (e) => _handlePointerUp(e, totalWidth),
                  onPointerCancel: _handlePointerCancel,
                  child: Stack(
                    clipBehavior: Clip.none,
                    alignment: Alignment.center,
                    children: [
                      // LAYER 1 (STATIC): BitChord Liquid Glass Outer Capsule
                      Positioned(
                        left: 0,
                        right: 0,
                        top: capsuleInsetV,
                        bottom: capsuleInsetV,
                        child: RepaintBoundary(
                          child: _OpticalLiquidGlassDock(
                            radius: capsuleRadius,
                            isDark: isDark,
                            dpr: dpr,
                            program: _program,
                            appearance: appearance,
                            cardColor: c.card,
                            borderColor: c.cardBorder,
                          ),
                        ),
                      ),

                      // LAYER 2A (PAINT-ONLY): Resting Flat Selection Pill
                      // Repaints directly from `_motion` with 0 widget rebuilds!
                      Positioned.fill(
                        child: IgnorePointer(
                          child: CustomPaint(
                            painter: _FlatSelectionPillPainter(
                              motion: _motion,
                              tabWidth: tabWidth,
                              itemCount: widget.items.length,
                              dockBoxHeight: dockBoxHeight,
                              restSize: restSize,
                              liftedSize: liftedSize,
                              isDark: isDark,
                              clearWhileLifted:
                                  appearance.useGlassRefraction &&
                                      showLiftedGlass,
                            ),
                          ),
                        ),
                      ),

                      // LAYER 2B (ISOLATED): Icons-Only Tab Cells
                      // Only updates when the highlighted integer tab changes!
                      Positioned(
                        left: 0,
                        right: 0,
                        top: capsuleInsetV,
                        bottom: capsuleInsetV,
                        child: RepaintBoundary(
                          child: ValueListenableBuilder<int>(
                            valueListenable: _activeVisualIndex,
                            builder: (context, activeIdx, _) {
                              return AnimatedBuilder(
                                animation: _iconBounceController,
                                builder: (context, _) {
                                  return Row(
                                    children: List.generate(
                                      widget.items.length,
                                      (i) => _buildTabCell(
                                        index: i,
                                        isActive: i == activeIdx,
                                        c: c,
                                        isDark: isDark,
                                      ),
                                    ),
                                  );
                                },
                              );
                            },
                          ),
                        ),
                      ),

                      // LAYER 3 (TOP, ZERO-ALLOCATION POOLED GPU LENS):
                      // BitChord 7-band chromatic dispersion crystal droplet!
                      // Listens directly to `_motion` in RenderObject -> 0 rebuilds!
                      if (showLiftedGlass)
                        Positioned.fill(
                          child: IgnorePointer(
                            child: BitChordGlassLensBox(
                              program: _program,
                              repaint: _motion,
                              isDark: isDark,
                              dpr: dpr,
                              useRefractionShader:
                                  appearance.useGlassRefraction,
                              frameBuilder: (_) {
                                if (_motion.isFlat || tabWidth <= 0) {
                                  return BitChordLensFrame.inactive;
                                }
                                final liveSize = _motion.liveSize(
                                  restSize,
                                  liftedSize,
                                );
                                final cx = (_motion.position + 0.5) * tabWidth;
                                final cy = dockBoxHeight * 0.5;
                                final localRect = Rect.fromCenter(
                                  center: Offset(cx, cy),
                                  width: liveSize.width,
                                  height: liveSize.height,
                                );
                                final presence = _motion.glassPresence;
                                final material = _motion.material;
                                final rimAlpha =
                                    (material * _motion.rimFactor)
                                        .clamp(0.0, 1.0);
                                return BitChordLensFrame(
                                  active: true,
                                  rect: localRect,
                                  borderRadius: liveSize.height * 0.5,
                                  refractionHeightDp: 12.0 * presence,
                                  refractionAmountDp: 14.0 * material,
                                  depthEffect: 0.45,
                                  aberration: 1.0,
                                  rimAlpha: rimAlpha,
                                  shadowAlpha: rimAlpha,
                                  material: material,
                                  toneGrade: 0.25,
                                );
                              },
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        );

        return Padding(
          padding: EdgeInsets.fromLTRB(
            hPad,
            0,
            hPad,
            bottomPadding > 0 ? bottomPadding : 12,
          ),
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxDockWidth),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: pillDock),
                  if (hasAskTempo) ...[
                    const SizedBox(width: coachGap),
                    _AskTempoGlassCircleButton(
                      diameter: capsuleHeight,
                      buttonKey: widget.askTempoButtonKey,
                      isDark: isDark,
                      dpr: dpr,
                      program: _program,
                      appearance: appearance,
                      accentColor: c.accent,
                      cardColor: c.card,
                      borderColor: c.cardBorder,
                      onTap: widget.onAskTempoTap!,
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTabCell({
    required int index,
    required bool isActive,
    required AppColors c,
    required bool isDark,
  }) {
    final item = widget.items[index];
    final activeTint = isActive ? c.accent : c.navInactive;
    final isProfileTab = index == widget.items.length - 1;
    final hasProfileAvatar =
        isProfileTab && (widget.profileName?.trim().isNotEmpty ?? false);

    final isJiggTab = item.jiggIconName != null && !hasProfileAvatar;
    final animVal =
        (_bouncingTabIndex == index && _iconBounceController.isAnimating)
            ? _iconBounceController.value
            : 0.0;
    final bounceScale = (!isJiggTab && animVal > 0)
        ? 1.0 +
            0.24 * math.sin(animVal * math.pi) * (1.0 - animVal * 0.35)
        : 1.0;

    return Expanded(
      child: Semantics(
        label: item.label,
        button: true,
        selected: isActive,
        child: KeyedSubtree(
          key: ValueKey('nav_tab_${item.label.toLowerCase()}'),
          child: Center(
            child: Transform.scale(
              scale: bounceScale,
              child: hasProfileAvatar
                  ? ExcludeSemantics(
                      child: LocalProfileAvatar(
                        name: widget.profileName!,
                        avatarPath: widget.profileAvatarPath ?? '',
                        size: 25,
                        showBorder: true,
                        borderWidth: 1.8,
                        borderColor: isActive
                            ? c.accent
                            : (isDark
                                ? Colors.white.withValues(alpha: 0.35)
                                : Colors.white),
                        showShadow: false,
                      ),
                    )
                  : _buildNavIcon(
                      index: index,
                      item: item,
                      isActive: isActive,
                      color: activeTint,
                    ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildNavIcon({
    required int index,
    required LiquidGlassNavItem item,
    required bool isActive,
    required Color color,
  }) {
    final jiggName = item.jiggIconName;
    if (jiggName != null) {
      final ctrl =
          index < _jiggControllers.length ? _jiggControllers[index] : null;
      return TempoJiggIcon(
        jiggName,
        variant: isActive ? JiggIconVariant.solid : JiggIconVariant.outline,
        size: 24,
        color: color,
        controller: ctrl,
        trigger: JiggIconTrigger.none,
        fallbackIcon: isActive ? item.activeIcon : item.icon,
      );
    }
    return Icon(
      isActive ? item.activeIcon : item.icon,
      size: 24,
      color: color,
    );
  }
}

/// Standalone detached circular Liquid Glass button ("Ask Tempo" coach orb)
/// matching the exact optical glass calibration and fixed height of the
/// adjacent floating navigation capsule.
class _AskTempoGlassCircleButton extends StatefulWidget {
  final double diameter;
  final GlobalKey? buttonKey;
  final bool isDark;
  final double dpr;
  final ui.FragmentProgram? program;
  final TempoAppearanceSettings appearance;
  final Color accentColor;
  final Color cardColor;
  final Color borderColor;
  final VoidCallback onTap;

  const _AskTempoGlassCircleButton({
    required this.diameter,
    this.buttonKey,
    required this.isDark,
    required this.dpr,
    required this.program,
    required this.appearance,
    required this.accentColor,
    required this.cardColor,
    required this.borderColor,
    required this.onTap,
  });

  @override
  State<_AskTempoGlassCircleButton> createState() =>
      _AskTempoGlassCircleButtonState();
}

class _AskTempoGlassCircleButtonState
    extends State<_AskTempoGlassCircleButton> {
  final JiggIconController _jiggCtrl = JiggIconController();
  bool _pressed = false;

  @override
  void dispose() {
    _jiggCtrl.dispose();
    super.dispose();
  }

  void _handleTap() {
    HapticFeedback.selectionClick();
    _jiggCtrl.play();
    widget.onTap();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = widget.appearance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    final radius = widget.diameter * 0.5;
    final pressDur = reduced
        ? Duration.zero
        : TempoAnimationSpeedService.instance
            .scale(const Duration(milliseconds: 95));
    final releaseDur = reduced
        ? Duration.zero
        : TempoAnimationSpeedService.instance
            .scale(const Duration(milliseconds: 300));

    final orbContent = SizedBox(
      width: widget.diameter,
      height: widget.diameter,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: _OpticalLiquidGlassDock(
              radius: radius,
              isDark: widget.isDark,
              dpr: widget.dpr,
              program: widget.program,
              appearance: widget.appearance,
              cardColor: widget.cardColor,
              borderColor: widget.borderColor,
            ),
          ),
          ExcludeSemantics(
            child: TempoJiggIcon(
              'message',
              variant: JiggIconVariant.solid,
              size: (widget.diameter * 0.42).clamp(21.0, 25.0),
              color: widget.accentColor,
              controller: _jiggCtrl,
              fallbackIcon: Icons.chat_bubble_rounded,
            ),
          ),
        ],
      ),
    );

    // Use KeyedSubtree (not RepaintBoundary) so the BackdropFilter inside
    // _OpticalLiquidGlassDock samples the live scene behind the navbar
    // identically to the adjacent navigation capsule.
    final keyedOrb = widget.buttonKey != null
        ? KeyedSubtree(
            key: widget.buttonKey,
            child: orbContent,
          )
        : orbContent;

    final interactiveButton = Semantics(
      label: 'Ask Tempo',
      button: true,
      child: GestureDetector(
        key: const ValueKey('ask_tempo_fab'),
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: _handleTap,
        child: TweenAnimationBuilder<double>(
          tween: Tween<double>(begin: 0.0, end: _pressed ? 1.0 : 0.0),
          duration: _pressed ? pressDur : releaseDur,
          curve: _pressed ? Curves.easeOutCubic : Curves.easeOutBack,
          builder: (context, p, child) {
            if (p <= 0.001) return child!;
            final sx = 1.0 + 0.055 * p;
            final sy = 1.0 - 0.065 * p;
            return Transform(
              alignment: Alignment.center,
              transform: Matrix4.diagonal3Values(sx, sy, 1.0),
              child: child,
            );
          },
          child: keyedOrb,
        ),
      ),
    );

    if (widget.buttonKey == null) return interactiveButton;

    // Hide the underlying circular glass orb cleanly while its morphed route
    // is open or animating, without ever wrapping BackdropFilter in Opacity,
    // while keeping GestureDetector mounted for 0ms rapid re-tap interruptibility.
    return ValueListenableBuilder<Key?>(
      valueListenable: activeTempoMorphAnchorKey,
      builder: (context, activeMorphKey, child) {
        if (activeMorphKey == widget.buttonKey) {
          return GestureDetector(
            key: const ValueKey('ask_tempo_fab'),
            behavior: HitTestBehavior.opaque,
            onTap: _handleTap,
            child: SizedBox.square(dimension: widget.diameter),
          );
        }
        return child!;
      },
      child: interactiveButton,
    );
  }
}

/// Outer floating navbar capsule calibrated to BitChord's `Modifier.liquidGlass`:
/// - Full Liquid Glass: vibrant `sigma = 8.5` translucent blur + live optical
///   dome refraction (`shaders/liquid_glass_lens.frag`) + translucent BitChord
///   tint (`#121212 @ 36%` Dark / `#FAFAFA @ 38%` Light) + crisp 45° specular rim.
/// - Better Performance for Glass: smooth `sigma = 16.0` frosted blur without
///   the refraction shader + matching translucent tint & specular rim.
/// - Liquid Glass OFF: classic soft `sigma = 18.0` frosted blur.
/// - Reduce Dynamic Blur ON: zero `BackdropFilter`, clean opaque `c.card` capsule.
class _OpticalLiquidGlassDock extends StatelessWidget {
  final double radius;
  final bool isDark;
  final double dpr;
  final ui.FragmentProgram? program;
  final TempoAppearanceSettings appearance;
  final Color cardColor;
  final Color borderColor;

  const _OpticalLiquidGlassDock({
    required this.radius,
    required this.isDark,
    required this.dpr,
    required this.program,
    required this.appearance,
    required this.cardColor,
    required this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    if (appearance.reduceDynamicBlur) {
      return Container(
        decoration: BoxDecoration(
          color: cardColor,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(
            color: isDark
                ? Colors.white.withValues(alpha: 0.10)
                : borderColor,
            width: 0.7,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
              blurRadius: 20,
              spreadRadius: -3,
              offset: const Offset(0, 8),
            ),
          ],
        ),
      );
    }

    // Exact BitChord LiquidGlass.kt blur calibration:
    // 8.5 dp when optical lens refraction is active (so colors behind glow
    // vividly through the glass!), 16 dp frosted fallback under Better Performance.
    final blurSigma = !appearance.liquidGlass
        ? 18.0
        : (appearance.betterGlassPerformance ? 16.0 : 8.5);

    final surfaceTint = isDark
        ? const Color(0xFF121212).withValues(alpha: 0.36)
        : const Color(0xFFFAFAFA).withValues(alpha: 0.38);

    final inner = Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        color: surfaceTint,
        border: Border.all(
          color: appearance.liquidGlass
              ? (isDark
                  ? Colors.white.withValues(alpha: 0.14)
                  : Colors.white.withValues(alpha: 0.62))
              : borderColor,
          width: appearance.liquidGlass ? 0.6 : 0.8,
        ),
      ),
    );

    final rimmedInner = appearance.liquidGlass
        ? TempoTouchLightEffect(
            borderRadius: radius,
            intensity: 0.85,
            scatterGain: 0.92,
            child: CustomPaint(
              foregroundPainter: LiquidGlassRimPainter(
                borderRadius: radius,
                isDark: isDark,
                intensity: isDark ? 1.05 : 0.96,
                strokeWidth: 1.05,
                showTopMeniscus: false,
              ),
              child: inner,
            ),
          )
        : inner;

    final refractedOrPlain = appearance.useGlassRefraction
        ? BitChordGlassLensBox(
            program: program,
            isDark: isDark,
            dpr: dpr,
            useRefractionShader: true,
            enableContactLight: true,
            frameBuilder: (sz) {
              if (sz.isEmpty) return BitChordLensFrame.inactive;
              return BitChordLensFrame(
                active: true,
                rect: Offset.zero & sz,
                borderRadius: radius,
                refractionHeightDp: 16.0,
                refractionAmountDp: 18.0,
                depthEffect: 0.45,
                aberration: 0.45,
                rimAlpha: 0.35,
                shadowAlpha: 0.0,
                material: 1.0,
                toneGrade: 0.78,
              );
            },
            child: rimmedInner,
          )
        : rimmedInner;

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: isDark
                ? Colors.black.withValues(alpha: 0.48)
                : Colors.black.withValues(alpha: 0.09),
            blurRadius: 24,
            spreadRadius: -3,
            offset: const Offset(0, 9),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: BackdropFilter(
          filter: ui.ImageFilter.blur(
            sigmaX: blurSigma,
            sigmaY: blurSigma,
            tileMode: ui.TileMode.clamp,
          ),
          child: refractedOrPlain,
        ),
      ),
    );
  }
}

/// Paint-only resting selection pill driven directly by [BitChordPillMotion].
/// Fades smoothly out (`1 - material`) when the crystal refraction lens lifts
/// so the lifted lens stays 100% transparent glass (exact BitChord handoff).
class _FlatSelectionPillPainter extends CustomPainter {
  final BitChordPillMotion motion;
  final double tabWidth;
  final int itemCount;
  final double dockBoxHeight;
  final Size restSize;
  final Size liftedSize;
  final bool isDark;
  final bool clearWhileLifted;

  _FlatSelectionPillPainter({
    required this.motion,
    required this.tabWidth,
    required this.itemCount,
    required this.dockBoxHeight,
    required this.restSize,
    required this.liftedSize,
    required this.isDark,
    required this.clearWhileLifted,
  }) : super(repaint: motion);

  @override
  void paint(Canvas canvas, Size size) {
    final alphaFactor =
        clearWhileLifted ? (1.0 - motion.material).clamp(0.0, 1.0) : 1.0;
    if (alphaFactor <= 0.004 || tabWidth <= 0) return;

    final liveSize = motion.liveSize(restSize, liftedSize);
    final cx = (motion.position + 0.5) * tabWidth;
    final cy = dockBoxHeight * 0.5;
    final rect = Rect.fromCenter(
      center: Offset(cx, cy),
      width: liveSize.width,
      height: liveSize.height,
    );
    final rrect = RRect.fromRectAndRadius(
      rect,
      Radius.circular(liveSize.height * 0.5),
    );

    final fillPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: isDark
            ? [
                Colors.white.withValues(alpha: 0.16 * alphaFactor),
                Colors.white.withValues(alpha: 0.12 * alphaFactor),
                Colors.white.withValues(alpha: 0.14 * alphaFactor),
              ]
            : [
                const Color(0xFF1C1C1E).withValues(alpha: 0.125 * alphaFactor),
                const Color(0xFF1C1C1E).withValues(alpha: 0.095 * alphaFactor),
                const Color(0xFF1C1C1E).withValues(alpha: 0.110 * alphaFactor),
              ],
        stops: const [0.0, 0.52, 1.0],
      ).createShader(rect);
    canvas.drawRRect(rrect, fillPaint);

    final borderPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.65
      ..color = isDark
          ? Colors.white.withValues(alpha: 0.11 * alphaFactor)
          : Colors.black.withValues(alpha: 0.045 * alphaFactor);
    canvas.drawRRect(rrect, borderPaint);
  }

  @override
  bool shouldRepaint(covariant _FlatSelectionPillPainter oldDelegate) =>
      oldDelegate.tabWidth != tabWidth ||
      oldDelegate.dockBoxHeight != dockBoxHeight ||
      oldDelegate.restSize != restSize ||
      oldDelegate.liftedSize != liftedSize ||
      oldDelegate.isDark != isDark ||
      oldDelegate.clearWhileLifted != clearWhileLifted;
}
