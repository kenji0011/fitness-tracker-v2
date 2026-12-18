import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../config/app_version.dart';
import '../services/app_update_service.dart';
import '../theme/app_colors.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_startup_splash.dart';
import '../widgets/tempo_toast.dart';
import '../widgets/tempo_update_sheet.dart';
import 'permissions_screen.dart';

/// Mi Fitness-inspired `About this app` screen carrying 100% authentic Tempo
/// details: live app version, manual & automatic update controls, real Android
/// App permissions manager, offline privacy & workout safety statements, and
/// open-source credits.
class AboutAppScreen extends StatefulWidget {
  const AboutAppScreen({super.key});

  @override
  State<AboutAppScreen> createState() => _AboutAppScreenState();
}

class _AboutAppScreenState extends State<AboutAppScreen> {
  final GlobalKey _permissionsRowKey = GlobalKey();
  final GlobalKey _agreementRowKey = GlobalKey();
  final GlobalKey _privacyRowKey = GlobalKey();
  final GlobalKey _safetyRowKey = GlobalKey();
  final GlobalKey _creditsRowKey = GlobalKey();

  bool _autoUpdateEnabled = true;
  bool _checkingUpdates = false;
  String _versionLabel = kTempoVersionNumber;

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    final results = await Future.wait([
      AppUpdateService.isAutoUpdateEnabled(),
      AppUpdateService.getInstalledVersion(),
    ]);
    if (!mounted) return;
    final autoUpdate = results[0] as bool;
    final installedVersion = (results[1] as String).trim();
    setState(() {
      _autoUpdateEnabled = autoUpdate;
      if (installedVersion.isNotEmpty) {
        _versionLabel = installedVersion;
      }
    });
  }

  Future<void> _toggleAutoUpdates(bool enabled) async {
    HapticFeedback.selectionClick();
    setState(() => _autoUpdateEnabled = enabled);
    await AppUpdateService.setAutoUpdateEnabled(enabled);
    if (!mounted) return;
    showTempoToast(
      context,
      enabled ? 'Automatic updates enabled' : 'Automatic updates paused',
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

  void _openPermissions() {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    pushTempoMorphRoute<void>(
      context: context,
      sourceKey: _permissionsRowKey,
      sourceBorderRadius: 16,
      sourceColor: c.scaffold,
      builder: (_) => const PermissionsScreen(),
    );
  }

  void _openDocument({
    required GlobalKey sourceKey,
    required String title,
    required List<({String heading, String body})> sections,
  }) {
    HapticFeedback.selectionClick();
    final c = AppColors.of(context, listen: false);
    pushTempoMorphRoute<void>(
      context: context,
      sourceKey: sourceKey,
      sourceBorderRadius: 16,
      sourceColor: c.scaffold,
      builder: (_) => _AboutDocumentScreen(title: title, sections: sections),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);

    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Back button
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TempoGlassCircleButton(
                  tooltip: 'Back',
                  icon: TempoBackChevron(color: c.textPrimary, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),

            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  0,
                  4,
                  0,
                  MediaQuery.paddingOf(context).bottom + 32,
                ),
                children: [
                  // Large Mi Fitness-style screen title
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 26),
                    child: Text(
                      'About this app',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 30,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.7,
                        height: 1.12,
                      ),
                    ),
                  ),

                  // Centered app icon + name + real version + offline engine line
                  Center(
                    child: Column(
                      children: [
                        Container(
                          width: 88,
                          height: 88,
                          decoration: BoxDecoration(
                            color: kTempoSplashBackground,
                            borderRadius: BorderRadius.circular(24),
                            border: Border.all(
                              color: c.isDark
                                  ? Colors.white.withValues(alpha: 0.14)
                                  : Colors.black.withValues(alpha: 0.08),
                              width: 1,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: c.isDark ? 0.32 : 0.08,
                                ),
                                blurRadius: 18,
                                offset: const Offset(0, 6),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(23),
                            child: Image.asset(
                              'assets/tempo_app_icon.png',
                              width: 88,
                              height: 88,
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
                          'Tempo',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.4,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Version: $_versionLabel',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontSize: 14,
                            fontWeight: FontWeight.w500,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 24),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Divider(
                      height: 1,
                      thickness: 0.7,
                      color: c.divider,
                    ),
                  ),
                  const SizedBox(height: 10),

                  // Clean full-width borderless Mi Fitness-style rows
                  ValueListenableBuilder<TempoReleaseInfo?>(
                    valueListenable: AppUpdateService.availableRelease,
                    builder: (context, pendingRelease, _) {
                      final hasUpdate = pendingRelease != null;
                      return _AboutListRow(
                        title: 'Check for updates',
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_checkingUpdates) ...[
                              CupertinoActivityIndicator(
                                radius: 9,
                                color: c.accent,
                              ),
                              const SizedBox(width: 8),
                            ] else if (hasUpdate) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 9,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: c.accent,
                                  borderRadius: BorderRadius.circular(999),
                                ),
                                child: const Text(
                                  'Update',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Icon(
                              CupertinoIcons.chevron_right,
                              size: 16,
                              color: c.textTertiary,
                            ),
                          ],
                        ),
                        onTap: _checkForUpdatesManually,
                      );
                    },
                  ),

                  _AboutListRow(
                    rowKey: _permissionsRowKey,
                    title: 'App permissions',
                    subtitle: 'Manage live Android permissions used by Tempo',
                    onTap: _openPermissions,
                  ),

                  _AboutListRow(
                    rowKey: _agreementRowKey,
                    title: 'User Agreement',
                    onTap: () => _openDocument(
                      sourceKey: _agreementRowKey,
                      title: 'User Agreement',
                      sections: const [
                        (
                          heading: 'Local-First Personal Fitness Companion',
                          body:
                              'Tempo is designed to help you log workouts, daily steps, nutrition, sleep, hydration, and body measurements directly on your own device without requiring an online account.',
                        ),
                        (
                          heading: 'Your Local Profiles & Backups',
                          body:
                              'Each profile you create is protected by a local PIN and stored on your phone. Because Tempo does not upload your records to cloud servers, please export a local backup before uninstalling the app or switching devices.',
                        ),
                        (
                          heading: 'Wellness Reference Only',
                          body:
                              'Calorie estimates, BMI calculations, recovery readiness, and offline trend insights are provided for personal fitness tracking only and are not a substitute for professional medical diagnosis or treatment.',
                        ),
                      ],
                    ),
                  ),

                  _AboutListRow(
                    rowKey: _privacyRowKey,
                    title: 'Privacy Policy',
                    onTap: () => _openDocument(
                      sourceKey: _privacyRowKey,
                      title: 'Privacy Policy',
                      sections: const [
                        (
                          heading: '100% On-Device Storage',
                          body:
                              'All health logs, workout history, nutrition entries, Ask Tempo conversations, and progress photos are stored locally in your device\'s private Rust SQLite database and app storage.',
                        ),
                        (
                          heading: 'Zero Analytics or Cloud Sync',
                          body:
                              'Tempo does not collect personal telemetry, does not require sign-in, and never sells or transmits your health metrics to third-party servers.',
                        ),
                        (
                          heading: 'Optional Update Checks',
                          body:
                              'When automatic or manual update checks are enabled, Tempo only fetches public release metadata to verify whether a newer signed APK version is available. No profile or health data is included in that request.',
                        ),
                      ],
                    ),
                  ),

                  _AboutListRow(
                    rowKey: _safetyRowKey,
                    title: 'Statement on Workout Safety Precautions',
                    onTap: () => _openDocument(
                      sourceKey: _safetyRowKey,
                      title: 'Workout Safety Precautions',
                      sections: const [
                        (
                          heading: 'Listen to Your Body',
                          body:
                              'Warm up before every training session and scale exercise intensity, load, and range of motion to your current fitness level. Stop immediately if you feel sharp pain, dizziness, or shortness of breath.',
                        ),
                        (
                          heading: 'Consult a Professional When Needed',
                          body:
                              'If you have pre-existing cardiovascular, joint, or metabolic conditions, or are returning from an injury, consult a qualified physician or certified coach before starting a new training plan.',
                        ),
                        (
                          heading: 'Sensor & Metric Accuracy',
                          body:
                              'Step counts, walking distance, and calorie burn are estimated using on-device motion sensors and your profile measurements. They are intended for trend tracking rather than clinical precision.',
                        ),
                      ],
                    ),
                  ),

                  _AboutListRow(
                    rowKey: _creditsRowKey,
                    title: 'Credits & Attribution',
                    subtitle: 'Exercise illustrations & open-source licenses',
                    onTap: () => _openDocument(
                      sourceKey: _creditsRowKey,
                      title: 'Credits & Attribution',
                      sections: const [
                        (
                          heading: 'Exercise Pose Illustrations',
                          body:
                              'Exercise pose illustrations are adapted from Workout Guide by Bryl Lim and Everkinetic, licensed under Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0).',
                        ),
                        (
                          heading: 'Local Storage & Runtime',
                          body:
                              'Built with Flutter and a local Rust SQLite (rusqlite) data engine for fast, reliable offline persistence.',
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 6),

                  // Bottom toggle row (matching Mi Fitness reference layout with Tempo's real Auto-updates toggle)
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 20,
                      vertical: 14,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Automatic App Updates',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 16.5,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: -0.2,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Check for signed Tempo releases automatically so you stay up to date with new features and fixes. No personal health data is ever shared.',
                                style: TextStyle(
                                  color: c.textTertiary,
                                  fontSize: 13,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 14),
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
          ],
        ),
      ),
    );
  }
}

class _AboutListRow extends StatelessWidget {
  final GlobalKey? rowKey;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback onTap;

  const _AboutListRow({
    this.rowKey,
    required this.title,
    this.subtitle,
    this.trailing,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final row = InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 15),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (subtitle != null) ...[
                    const SizedBox(height: 3),
                    Text(
                      subtitle!,
                      style: TextStyle(
                        color: c.textTertiary,
                        fontSize: 13,
                        height: 1.38,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            trailing ??
                Icon(
                  CupertinoIcons.chevron_right,
                  size: 16,
                  color: c.textTertiary,
                ),
          ],
        ),
      ),
    );
    if (rowKey != null) {
      return RepaintBoundary(key: rowKey, child: row);
    }
    return row;
  }
}

class _AboutDocumentScreen extends StatelessWidget {
  final String title;
  final List<({String heading, String body})> sections;

  const _AboutDocumentScreen({
    required this.title,
    required this.sections,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: TempoGlassCircleButton(
                  tooltip: 'Back',
                  icon: TempoBackChevron(color: c.textPrimary, size: 22),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ),
            ),
            Expanded(
              child: ListView(
                physics: const BouncingScrollPhysics(
                  parent: AlwaysScrollableScrollPhysics(),
                ),
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.paddingOf(context).bottom + 36,
                ),
                children: [
                  Text(
                    title,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.6,
                      height: 1.15,
                    ),
                  ),
                  const SizedBox(height: 22),
                  for (final sec in sections) ...[
                    Text(
                      sec.heading,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      sec.body,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 14.5,
                        height: 1.55,
                      ),
                    ),
                    const SizedBox(height: 22),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
