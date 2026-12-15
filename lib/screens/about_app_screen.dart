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
        showTempoToast(
          context,
          'Tempo is up to date (${AppUpdateService.currentDisplayVersion})',
        );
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
            padding: const EdgeInsets.fromLTRB(18, 8, 18, 36),
            sliver: SliverList.list(
              children: [
                // 1. Hero Brand Card (Single Version Display)
                AppleCard(
                  borderRadius: 26,
                  padding: const EdgeInsets.fromLTRB(22, 24, 22, 22),
                  child: Column(
                    children: [
                      Container(
                        width: 76,
                        height: 76,
                        decoration: BoxDecoration(
                          color: kTempoSplashBackground,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: c.isDark
                                ? Colors.white.withValues(alpha: 0.14)
                                : Colors.black.withValues(alpha: 0.08),
                            width: 1,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(19),
                          child: Image.asset(
                            'assets/tempo_app_icon.png',
                            width: 76,
                            height: 76,
                            cacheWidth: 256,
                            fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) => const Center(
                              child: TempoDualRingLogo(size: 50),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      Text(
                        'Tempo',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.5,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Private, offline-first fitness tracking.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 4.5,
                        ),
                        decoration: BoxDecoration(
                          color: c.searchBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          kTempoDisplayVersion,
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 2. Updates Card (No redundant version text)
                AppleCard(
                  borderRadius: 24,
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(22),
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
                                        icon: Icons.system_update_rounded,
                                        color: const Color(0xFF7A6FF0),
                                      ),
                                      const SizedBox(width: 14),
                                      Expanded(
                                        child: Text(
                                          'Check for updates',
                                          style: TextStyle(
                                            color: c.textPrimary,
                                            fontSize: 15.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ),
                                      if (_checkingUpdates) ...[
                                        CupertinoActivityIndicator(
                                          radius: 9,
                                          color: c.accent,
                                        ),
                                        const SizedBox(width: 6),
                                      ] else if (hasUpdate) ...[
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.accent,
                                            borderRadius:
                                                BorderRadius.circular(999),
                                          ),
                                          child: const Text(
                                            'Update',
                                            style: TextStyle(
                                              color: Colors.white,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 6),
                                      ],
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

                const SizedBox(height: 14),

                // 3. Compact 2×2 Hairline Highlights Grid
                AppleCard(
                  borderRadius: 24,
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    children: [
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(
                              child: _HighlightTile(
                                icon: CupertinoIcons.bolt_fill,
                                color: c.accent,
                                title: 'Offline First',
                                subtitle: 'Works without internet or accounts',
                              ),
                            ),
                            VerticalDivider(
                              width: 16,
                              thickness: 0.6,
                              color: c.divider,
                            ),
                            const Expanded(
                              child: _HighlightTile(
                                icon: CupertinoIcons.lock_shield_fill,
                                color: Color(0xFF34C759),
                                title: 'On-Device Privacy',
                                subtitle: 'Your logs never leave this phone',
                              ),
                            ),
                          ],
                        ),
                      ),
                      Divider(height: 20, thickness: 0.6, color: c.divider),
                      IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            const Expanded(
                              child: _HighlightTile(
                                icon: CupertinoIcons.person_2_fill,
                                color: Color(0xFF0A84FF),
                                title: 'PIN Profiles',
                                subtitle: 'Separate spaces on one device',
                              ),
                            ),
                            VerticalDivider(
                              width: 16,
                              thickness: 0.6,
                              color: c.divider,
                            ),
                            const Expanded(
                              child: _HighlightTile(
                                icon: CupertinoIcons.arrow_down_doc_fill,
                                color: Color(0xFF6B63F6),
                                title: 'Local Backups',
                                subtitle: 'Save and restore anytime',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 14),

                // 4. Concise Credits & Attribution (CC BY-SA 4.0)
                AppleCard(
                  borderRadius: 24,
                  padding: const EdgeInsets.all(18),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Exercise Pose Illustrations',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        'Adapted from Workout Guide by Bryl Lim and Everkinetic under CC BY-SA 4.0.',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          height: 1.45,
                        ),
                      ),
                    ],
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
      padding: const EdgeInsets.only(left: 62, right: 16),
      child: Divider(height: 0.6, thickness: 0.6, color: c.divider),
    );
  }
}

class _HighlightTile extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;

  const _HighlightTile({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: Colors.white, size: 15),
          ),
          const SizedBox(height: 9),
          Text(
            title,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subtitle,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 12,
              height: 1.35,
            ),
          ),
        ],
      ),
    );
  }
}
