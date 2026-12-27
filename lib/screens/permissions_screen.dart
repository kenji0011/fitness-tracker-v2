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
      description: 'Live step counting and daily movement tracking',
      permission: Permission.activityRecognition,
    ),
    _TempoPermissionSpec(
      id: 'camera',
      title: 'Access camera',
      description: 'Profile avatars and workout progress photos',
      permission: Permission.camera,
    ),
    _TempoPermissionSpec(
      id: 'photos',
      title: 'Photos and media',
      description: 'Picking custom photos and saving share posters',
      permission: Permission.photos,
      legacyFallback: Permission.storage,
    ),
    _TempoPermissionSpec(
      id: 'notifications',
      title: 'Access notifications',
      description: 'Workout rest timers and active session alerts',
      permission: Permission.notification,
    ),
    _TempoPermissionSpec(
      id: 'sensors',
      title: 'Body sensors',
      description: 'On-device motion and fitness sensor readings',
      permission: Permission.sensors,
    ),
  ];

  Map<String, PermissionStatus> _statuses = {};
  LiveUpdateStatus _liveUpdateStatus = LiveUpdateStatus.unsupported;
  bool _loaded = false;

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
      _loaded = true;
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
      body: CustomScrollView(
        physics: const BouncingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          const TempoSliverHeader(
            title: 'App permissions',
            showBackButton: true,
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              0,
              4,
              0,
              MediaQuery.paddingOf(context).bottom + 28,
            ),
            sliver: SliverList.list(
              children: [
                for (int i = 0; i < _specs.length; i++) ...[
                  if (i > 0)
                    Divider(
                      height: 0.6,
                      thickness: 0.6,
                      indent: 20,
                      endIndent: 20,
                      color: c.divider,
                    ),
                  _PermissionRow(
                    title: _specs[i].title,
                    description: _specs[i].description,
                    granted: (_statuses[_specs[i].id]?.isGranted ?? false) ||
                        (_statuses[_specs[i].id]?.isLimited ?? false),
                    statusOverride: _loaded ? null : '',
                    onTap: () => _handlePermissionTap(_specs[i]),
                  ),
                ],
                Divider(
                  height: 0.6,
                  thickness: 0.6,
                  indent: 20,
                  endIndent: 20,
                  color: c.divider,
                ),
                _PermissionRow(
                  title: 'Live Updates (HyperIsland)',
                  description: _liveUpdateStatus.supported
                      ? 'Live workout timers and progress in HyperIsland'
                      : 'Available on Android 16+ / HyperOS 3 devices',
                  granted: _liveUpdateStatus.canPostPromoted,
                  statusOverride: !_loaded
                      ? ''
                      : (_liveUpdateStatus.supported
                          ? (_liveUpdateStatus.canPostPromoted
                              ? 'Granted'
                              : 'Not granted')
                          : 'Unsupported'),
                  onTap: _handleLiveUpdatesTap,
                ),
              ],
            ),
          ),
        ],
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
                color: granted ? c.textPrimary : c.textTertiary,
                fontSize: 13.5,
                fontWeight: granted ? FontWeight.w600 : FontWeight.w500,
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
