import 'package:flutter/cupertino.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../services/live_workout_service.dart';
import '../theme/app_colors.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_toast.dart';

@immutable
class _TempoPermissionSpec {
  final String id;
  final String title;
  final String description;
  final Permission permission;
  final Permission? legacyFallback;

  const _TempoPermissionSpec({
    required this.id,
    required this.title,
    required this.description,
    required this.permission,
    this.legacyFallback,
  });
}

/// Mi Fitness-inspired live `App permissions` screen listing only the real
/// Android permissions declared and used by Tempo, including HyperIsland
/// Live Updates on supported Android 16+ / HyperOS devices.
class PermissionsScreen extends StatefulWidget {
  const PermissionsScreen({super.key});

  @override
  State<PermissionsScreen> createState() => _PermissionsScreenState();
}

class _PermissionsScreenState extends State<PermissionsScreen>
    with WidgetsBindingObserver {
  static const List<_TempoPermissionSpec> _specs = [
    _TempoPermissionSpec(
      id: 'activity',
      title: 'Physical activity',
      description:
          'For live step counting, walking distance, and daily movement tracking',
      permission: Permission.activityRecognition,
    ),
    _TempoPermissionSpec(
      id: 'camera',
      title: 'Access camera',
      description:
          'For capturing profile avatars and workout progress photos',
      permission: Permission.camera,
    ),
    _TempoPermissionSpec(
      id: 'photos',
      title: 'Photos and media',
      description:
          'For selecting custom photos and saving shareable progress posters',
      permission: Permission.photos,
      legacyFallback: Permission.storage,
    ),
    _TempoPermissionSpec(
      id: 'notifications',
      title: 'Access notifications',
      description:
          'For workout rest timers, active session alerts, and daily reminders',
      permission: Permission.notification,
    ),
    _TempoPermissionSpec(
      id: 'sensors',
      title: 'Body sensors',
      description:
          'For supported on-device motion and fitness sensor readings',
      permission: Permission.sensors,
    ),
  ];

  Map<String, PermissionStatus> _statuses = {};
  LiveUpdateStatus _liveUpdateStatus = LiveUpdateStatus.unsupported;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _check();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      _check();
    }
  }

  Future<PermissionStatus> _readStatus(_TempoPermissionSpec spec) async {
    if (kIsWeb) return PermissionStatus.denied;
    try {
      final status = await spec.permission.status;
      if (status.isGranted || status.isLimited) return status;
      if (spec.legacyFallback != null) {
        final fallback = await spec.legacyFallback!.status;
        if (fallback.isGranted || fallback.isLimited) return fallback;
      }
      return status;
    } catch (_) {
      return PermissionStatus.denied;
    }
  }

  Future<void> _check() async {
    final map = <String, PermissionStatus>{};
    for (final spec in _specs) {
      map[spec.id] = await _readStatus(spec);
    }
    LiveUpdateStatus live = LiveUpdateStatus.unsupported;
    if (!kIsWeb) {
      try {
        live = await LiveWorkoutService.instance.getStatus();
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _statuses = map;
      _liveUpdateStatus = live;
      _loading = false;
    });
  }

  Future<void> _handlePermissionTap(_TempoPermissionSpec spec) async {
    HapticFeedback.selectionClick();
    if (kIsWeb) {
      showTempoToast(context, 'Permissions are managed on Android devices');
      return;
    }

    final current = _statuses[spec.id] ?? PermissionStatus.denied;
    if (current.isGranted || current.isLimited || current.isPermanentlyDenied) {
      await openAppSettings();
      return;
    }

    try {
      var result = await spec.permission.request();
      if (!result.isGranted &&
          !result.isLimited &&
          spec.legacyFallback != null) {
        final fallbackRes = await spec.legacyFallback!.request();
        if (fallbackRes.isGranted || fallbackRes.isLimited) {
          result = fallbackRes;
        }
      }
      await _check();
      if (!mounted) return;
      if (result.isPermanentlyDenied) {
        showTempoToast(
          context,
          'Enable ${spec.title} in Android app settings',
          isError: true,
        );
        await openAppSettings();
      } else if (result.isGranted || result.isLimited) {
        showTempoToast(context, '${spec.title} granted');
      }
    } catch (_) {
      await openAppSettings();
    }
  }

  Future<void> _handleLiveUpdatesTap() async {
    HapticFeedback.selectionClick();
    if (kIsWeb) return;
    await LiveWorkoutService.instance.openLiveUpdatesSettings();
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

            // Large Mi Fitness / HyperOS title
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
              child: Text(
                'App permissions',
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

            Expanded(
              child: _loading
                  ? Center(child: CupertinoActivityIndicator(color: c.accent))
                  : ListView(
                      physics: const BouncingScrollPhysics(
                        parent: AlwaysScrollableScrollPhysics(),
                      ),
                      padding: EdgeInsets.fromLTRB(
                        0,
                        4,
                        0,
                        MediaQuery.paddingOf(context).bottom + 28,
                      ),
                      children: [
                        for (final spec in _specs)
                          _PermissionRow(
                            title: spec.title,
                            description: spec.description,
                            granted: (_statuses[spec.id]?.isGranted ?? false) ||
                                (_statuses[spec.id]?.isLimited ?? false),
                            onTap: () => _handlePermissionTap(spec),
                          ),
                        _PermissionRow(
                          title: 'Live Updates (HyperIsland)',
                          description: _liveUpdateStatus.supported
                              ? 'For showing live workout timers and progress in HyperIsland'
                              : 'Available on Android 16+ / HyperOS 3 devices',
                          granted: _liveUpdateStatus.canPostPromoted,
                          statusOverride: _liveUpdateStatus.supported
                              ? (_liveUpdateStatus.canPostPromoted
                                  ? 'Granted'
                                  : 'Not granted')
                              : 'Unsupported',
                          onTap: _handleLiveUpdatesTap,
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 18, 20, 8),
                          child: Text(
                            'Tempo requests only permissions needed for features you choose to use. All fitness data stays locally on this device.',
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 12.5,
                              height: 1.5,
                            ),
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

class _PermissionRow extends StatelessWidget {
  final String title;
  final String description;
  final bool granted;
  final String? statusOverride;
  final VoidCallback onTap;

  const _PermissionRow({
    required this.title,
    required this.description,
    required this.granted,
    this.statusOverride,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final label = statusOverride ?? (granted ? 'Granted' : 'Not granted');

    return InkWell(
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
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.2,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    description,
                    style: TextStyle(
                      color: c.textTertiary,
                      fontSize: 13,
                      height: 1.38,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 14),
            Text(
              label,
              style: TextStyle(
                color: granted ? c.textSecondary : c.textTertiary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
            const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_right,
              size: 15,
              color: c.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}
