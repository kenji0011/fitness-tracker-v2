import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../services/active_profile_provider.dart';
import '../services/animation_speed_service.dart';
import '../services/app_update_service.dart';
import '../theme/app_colors.dart';
import '../widgets/ask_tempo_sheet.dart';
import '../widgets/liquid_glass_nav_bar.dart';
import '../widgets/tempo_startup_splash.dart';
import '../widgets/tempo_update_sheet.dart';
import 'health_dashboard.dart';
import 'my_profile.dart';
import 'nutrition_detail_screen.dart';
import 'profile_switcher_screen.dart';
import 'progress_tracking_screen.dart';
import 'workout_screen.dart';

/// Main Tempo navigation shell hosting the 5 core tabs:
/// 0: Summary | 1: Workout | 2: Nutrition | 3: Progress | 4: Profile
/// Tabs mount lazily on first visit for fast cold startup, then stay alive
/// inside animated tab panes so scroll positions are preserved.
class TempoShellScreen extends StatefulWidget {
  const TempoShellScreen({super.key});

  @override
  State<TempoShellScreen> createState() => _TempoShellScreenState();
}

class _TempoShellScreenState extends State<TempoShellScreen> {
  int _currentIndex = 0;
  final Set<int> _mountedTabs = {0};
  String? _lastProfileId;
  int? _progressTabRequest;
  int _progressTabNonce = 0;
  final GlobalKey _askTempoButtonKey = GlobalKey();

  static bool _didRunStartupUpdateCheck = false;

  @override
  void initState() {
    super.initState();
    _scheduleStartupUpdateCheck();
  }

  Future<void> _scheduleStartupUpdateCheck() async {
    if (_didRunStartupUpdateCheck) return;
    if (WidgetsBinding.instance.runtimeType.toString().contains('Test')) return;
    _didRunStartupUpdateCheck = true;

    // Reclaim any cached APK left over from a previous completed update.
    await AppUpdateService.cleanupStaleApks();

    // Wait cleanly past the 120Hz startup splash before checking GitHub Releases.
    await TempoStartupSplash.waitForCompletion();
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    if (!mounted) return;

    final result = await AppUpdateService.checkForUpdate(manual: false);
    if (!mounted) return;
    if (result.status == TempoUpdateCheckStatus.updateAvailable &&
        result.release != null) {
      await showTempoUpdateSheet(context, result.release!);
    }
  }

  void _onSelectTab(int index, {int? progressTab}) {
    if (_currentIndex == index &&
        _mountedTabs.contains(index) &&
        progressTab == null) {
      return;
    }
    setState(() {
      _currentIndex = index;
      _mountedTabs.add(index);
      if (progressTab != null) {
        _progressTabRequest = progressTab;
        _progressTabNonce++;
      }
    });
  }

  double _swipeDeltaX = 0;
  bool _swipeFromEdge = false;

  void _handleHorizontalDragStart(DragStartDetails details) {
    final width = MediaQuery.sizeOf(context).width;
    final x = details.globalPosition.dx;
    // Leave a 28px margin on both screen edges so Android's system
    // Predictive Back gesture is never intercepted.
    _swipeFromEdge = x < 28 || x > width - 28;
    _swipeDeltaX = 0;
  }

  void _handleHorizontalDragUpdate(DragUpdateDetails details) {
    if (_swipeFromEdge) return;
    _swipeDeltaX += details.delta.dx;
  }

  void _handleHorizontalDragEnd(DragEndDetails details) {
    if (_swipeFromEdge) {
      _swipeDeltaX = 0;
      _swipeFromEdge = false;
      return;
    }
    final velocity = details.primaryVelocity ?? 0;
    const minVelocity = 340.0;
    const minDistance = 68.0;

    if (velocity < -minVelocity || _swipeDeltaX < -minDistance) {
      // Swipe left -> next section
      if (_currentIndex < 4) {
        _onSelectTab(_currentIndex + 1);
      }
    } else if (velocity > minVelocity || _swipeDeltaX > minDistance) {
      // Swipe right -> previous section
      if (_currentIndex > 0) {
        _onSelectTab(_currentIndex - 1);
      }
    }
    _swipeDeltaX = 0;
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profileProvider = context.watch<ActiveProfileProvider>();
    final activeProfile = profileProvider.activeProfile;
    final activeProfileId = activeProfile?.id ?? 'none';
    final dataVersion = profileProvider.dataVersion;

    // Reset lazy tab cache cleanly when switching profiles
    if (_lastProfileId != activeProfileId) {
      _lastProfileId = activeProfileId;
      _mountedTabs
        ..clear()
        ..add(_currentIndex);
    }

    return Scaffold(
      backgroundColor: c.scaffold,
      extendBody: true,
      body: GestureDetector(
        behavior: HitTestBehavior.translucent,
        onHorizontalDragStart: _handleHorizontalDragStart,
        onHorizontalDragUpdate: _handleHorizontalDragUpdate,
        onHorizontalDragEnd: _handleHorizontalDragEnd,
        child: KeyedSubtree(
          key: ValueKey('profile_shell_$activeProfileId'),
          child: Stack(
            fit: StackFit.expand,
            children: [
              _AnimatedTabPane(
                active: _currentIndex == 0,
                mounted: _mountedTabs.contains(0),
                child: HealthDashboard(
                  refreshVersion: dataVersion,
                  onSwitchToWorkouts: () => _onSelectTab(1),
                  onSwitchToNutrition: () => _onSelectTab(2),
                  onSwitchToProgress: () => _onSelectTab(3),
                  onDoubleTapProfileSwitcher: () =>
                      showProfileSwitcherSheet(context),
                ),
              ),
              _AnimatedTabPane(
                active: _currentIndex == 1,
                mounted: _mountedTabs.contains(1),
                child: WorkoutScreen(
                  showChatbot: false,
                  refreshVersion: dataVersion,
                ),
              ),
              _AnimatedTabPane(
                active: _currentIndex == 2,
                mounted: _mountedTabs.contains(2),
                child: NutritionDetailScreen(
                  embedded: true,
                  refreshVersion: dataVersion,
                ),
              ),
              _AnimatedTabPane(
                active: _currentIndex == 3,
                mounted: _mountedTabs.contains(3),
                child: ProgressTrackingScreen(
                  embedded: true,
                  refreshVersion: dataVersion,
                  requestedTab: _progressTabRequest,
                  requestedTabNonce: _progressTabNonce,
                ),
              ),
              _AnimatedTabPane(
                active: _currentIndex == 4,
                mounted: _mountedTabs.contains(4),
                child: MyProfile(
                  refreshVersion: dataVersion,
                  showChatbot: false,
                  onOpenProfileSwitcher: () =>
                      showProfileSwitcherSheet(context),
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: LiquidGlassNavBar(
        currentIndex: _currentIndex,
        onTap: _onSelectTab,
        onProfileDoubleTap: () => showProfileSwitcherSheet(context),
        askTempoButtonKey: _askTempoButtonKey,
        onAskTempoTap: () => showAskTempoSheet(
          context,
          sourceKey: _askTempoButtonKey,
          onOpenWorkoutsTab: () => _onSelectTab(1),
          onOpenNutritionTab: () => _onSelectTab(2),
          onOpenProgressTab: () => _onSelectTab(3, progressTab: 1),
        ),
        profileName: activeProfile?.displayName,
        profileAvatarPath: activeProfile?.avatarPath,
      ),
    );
  }
}

class _AnimatedTabPane extends StatefulWidget {
  final bool active;
  final bool mounted;
  final Widget child;

  const _AnimatedTabPane({
    required this.active,
    required this.mounted,
    required this.child,
  });

  @override
  State<_AnimatedTabPane> createState() => _AnimatedTabPaneState();
}

class _AnimatedTabPaneState extends State<_AnimatedTabPane> {
  late bool _offstage;

  @override
  void initState() {
    super.initState();
    _offstage = !widget.active;
  }

  @override
  void didUpdateWidget(covariant _AnimatedTabPane oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && _offstage) {
      _offstage = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.mounted) return const SizedBox.shrink();
    final tabDuration = TempoAnimationSpeedService.instance
        .scale(const Duration(milliseconds: 180));
    return Offstage(
      offstage: _offstage && !widget.active,
      child: IgnorePointer(
        ignoring: !widget.active,
        child: ExcludeSemantics(
          excluding: !widget.active,
          child: AnimatedOpacity(
            opacity: widget.active ? 1.0 : 0.0,
            duration: tabDuration,
            curve: Curves.easeOutCubic,
            onEnd: () {
              if (!widget.active && !_offstage && mounted) {
                setState(() => _offstage = true);
              }
            },
            child: AnimatedScale(
              scale: widget.active ? 1.0 : 0.985,
              duration: tabDuration,
              curve: Curves.easeOutCubic,
              child: TickerMode(
                enabled: widget.active,
                child: widget.child,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
