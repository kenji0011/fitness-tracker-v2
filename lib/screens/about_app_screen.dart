import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_version.dart';
import '../services/app_update_service.dart';
import '../theme/app_colors.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_startup_splash.dart';
import '../widgets/tempo_toast.dart';
import '../widgets/tempo_update_sheet.dart';

class AboutAppScreen extends StatefulWidget {
  const AboutAppScreen({super.key});

  @override
  State<AboutAppScreen> createState() => _AboutAppScreenState();
}

class _AboutAppScreenState extends State<AboutAppScreen> {
  bool _autoUpdateEnabled = true;
  bool _checkingUpdates = false;

  @override
  void initState() {
    super.initState();
    _loadUpdatePrefs();
  }

  Future<void> _loadUpdatePrefs() async {
    final autoUpdate = await AppUpdateService.isAutoUpdateEnabled();
    if (mounted && autoUpdate != _autoUpdateEnabled) {
      setState(() => _autoUpdateEnabled = autoUpdate);
    }
  }

  Future<void> _toggleAutoUpdates(bool enabled) async {
    HapticFeedback.selectionClick();
    setState(() => _autoUpdateEnabled = enabled);
    await AppUpdateService.setAutoUpdateEnabled(enabled);
    if (!mounted) return;
    showTempoToast(
      context,
      enabled ? 'Auto-updates enabled' : 'Auto-updates paused',
    );
  }

  Future<void> _checkForUpdatesManually() async {
    if (_checkingUpdates) return;
    HapticFeedback.selectionClick();
    setState(() => _checkingUpdates = true);
    final res = await AppUpdateService.checkForUpdate(manual: true);
    if (!mounted) return;
    setState(() => _checkingUpdates = false);

    switch (res.status) {
      case TempoUpdateCheckStatus.updateAvailable:
        if (res.release != null) {
          await showTempoUpdateSheet(context, res.release!);
        }
        break;
      case TempoUpdateCheckStatus.upToDate:
        showTempoToast(context, 'Tempo is up to date ($kTempoDisplayVersion)');
        break;
      case TempoUpdateCheckStatus.offlineOrError:
        showTempoToast(
          context,
          'Could not check for updates — verify internet connection',
          isError: true,
        );
        break;
      case TempoUpdateCheckStatus.skipped:
      case TempoUpdateCheckStatus.throttled:
        if (res.release != null) {
          await showTempoUpdateSheet(context, res.release!);
        }
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return Scaffold(
      backgroundColor: c.scaffold,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(
          parent: BouncingScrollPhysics(),
        ),
        slivers: [
          const TempoSliverHeader(
            title: 'About Tempo',
            showBackButton: true,
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 10, 20, 36),
            sliver: SliverList.list(
              children: [
                // Brand Logo & Version Card (no redundant app name heading)
                AppleCard(
                  borderRadius: 24,
                  padding: const EdgeInsets.fromLTRB(24, 26, 24, 24),
                  child: Column(
                    children: [
                      Container(
                        width: 84,
                        height: 84,
                        decoration: BoxDecoration(
                          color: kTempoSplashBackground,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(
                            color: c.isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : Colors.black.withValues(alpha: 0.08),
                            width: 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: c.isDark ? 0.42 : 0.14,
                              ),
                              blurRadius: 18,
                              offset: const Offset(0, 8),
                            ),
                          ],
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(21),
                          child: Image.asset(
                            'assets/tempo_app_icon.png',
                            width: 84,
                            height: 84,
                            cacheWidth: 256,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Center(
                              child: TempoDualRingLogo(size: 56),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        'Your personal offline fitness companion',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.3,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: c.searchBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          kTempoDisplayVersion,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Software Updates Card (App version + Auto-updates)
                AppleCard(
                  borderRadius: 22,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(20),
                    child: Material(
                      type: MaterialType.transparency,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          ValueListenableBuilder<TempoReleaseInfo?>(
                            valueListenable: AppUpdateService.availableRelease,
                            builder: (context, pendingRelease, _) {
                              final hasUpdate = pendingRelease != null;
                              return InkWell(
                                onTap: _checkForUpdatesManually,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 13,
                                  ),
                                  child: Row(
                                    children: [
                                      _modernIconBadge(
                                        c: c,
                                        icon: Icons.system_update_rounded,
                                        color: const Color(0xFF7A6FF0),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          'App version',
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      if (_checkingUpdates)
                                        CupertinoActivityIndicator(
                                          radius: 9,
                                          color: c.accent,
                                        )
                                      else if (hasUpdate)
                                        Container(
                                          width: 8,
                                          height: 8,
                                          margin: const EdgeInsets.only(right: 6),
                                          decoration: BoxDecoration(
                                            color: c.accent,
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                      if (_checkingUpdates)
                                        const SizedBox(width: 6),
                                      Text(
                                        _checkingUpdates
                                            ? 'Checking...'
                                            : kTempoDisplayVersion,
                                        style: TextStyle(
                                          color: c.textTertiary,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 6),
                                      Icon(
                                        CupertinoIcons.chevron_right,
                                        color: c.textTertiary,
                                        size: 15,
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                          _insetDivider(c),
                          Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                _modernIconBadge(
                                  c: c,
                                  icon: Icons.autorenew_rounded,
                                  color: c.accent,
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Text(
                                    'Auto-updates',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 15.5,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                CupertinoSwitch(
                                  activeTrackColor: c.accent,
                                  value: _autoUpdateEnabled,
                                  onChanged: _toggleAutoUpdates,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                const SizedBox(height: 16),

                // Overview Card
                AppleCard(
                  borderRadius: 22,
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Designed Around Your Routine',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 16.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Track daily movement, workouts, hydration, sleep, body metrics, and progress photos in one calm space. Everything stays fast, uncluttered, and ready whenever you train, even without an internet connection.',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 14,
                          height: 1.52,
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 16),

                // Highlights Card
                AppleCard(
                  borderRadius: 22,
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Column(
                    children: [
                      _AboutHighlightRow(
                        icon: CupertinoIcons.lock_shield_fill,
                        color: const Color(0xFF34C759),
                        title: 'Private by Default',
                        subtitle:
                            'Profiles, workout history, and progress photos remain stored directly on your device.',
                      ),
                      _insetDivider(c),
                      _AboutHighlightRow(
                        icon: CupertinoIcons.bolt_fill,
                        color: c.accent,
                        title: 'Offline First',
                        subtitle:
                            'Log sessions, daily goals, and body logs instantly with no accounts or cloud dependency.',
                      ),
                      _insetDivider(c),
                      _AboutHighlightRow(
                        icon: CupertinoIcons.person_2_fill,
                        color: const Color(0xFF0A84FF),
                        title: 'Multiple Local Profiles',
                        subtitle:
                            'Keep separate personal fitness spaces on one phone, each protected by its own 4-digit PIN.',
                      ),
                      _insetDivider(c),
                      const _AboutHighlightRow(
                        icon: CupertinoIcons.arrow_down_doc_fill,
                        color: Color(0xFF5856D6),
                        title: 'Portable Local Backups',
                        subtitle:
                            'Export or restore your training records anytime directly from your device storage.',
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 20),

                Center(
                  child: Text(
                    'Crafted for everyday consistency.',
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _modernIconBadge({
    required AppColors c,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
      ),
      child: Center(
        child: Icon(icon, color: Colors.white, size: 16),
      ),
    );
  }

  Widget _insetDivider(AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(left: 64, right: 18),
      child: Divider(height: 1, thickness: 0.7, color: c.divider),
    );
  }
}

class _AboutHighlightRow extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  const _AboutHighlightRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            margin: const EdgeInsets.only(top: 1),
            decoration: BoxDecoration(
              color: color.withValues(alpha: c.isDark ? 0.22 : 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 17),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  subtitle,
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 13.5,
                    height: 1.42,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
