import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:permission_handler/permission_handler.dart';

import 'tempo_rust_db.dart';

/// Accurate, reboot-safe, closed-app catch-up step counter sync engine backed by
/// the phone's hardware `TYPE_STEP_COUNTER` (cumulative steps since device boot).
///
/// Features:
/// - Explicit per-profile user opt-in toggle (`live_steps_enabled_<profileId>`).
/// - 1:1 live step accuracy with zero double-counting.
/// - Realistic human cadence spike guard (filters impossible hardware glitches
///   while preserving full closed-app / pocket walking catch-up).
/// - Desk-pickup jitter suppression when pedestrian status is stationary.
/// - Mid-day phone reboot resilience and manual entry preservation.
class StepCounterSync {
  static String _checkpointKey(String profileId) => 'step_sync_v1_$profileId';
  static String _enabledKey(String profileId) =>
      'live_steps_enabled_$profileId';
  static String _warningDateKey(String profileId) =>
      'live_steps_accuracy_notice_date_$profileId';
  static String _hourlyKey(String profileId, String dateKey) =>
      'hourly_steps_v1_${profileId}_$dateKey';
  static String _hourlyIndexKey(String profileId) =>
      'hourly_steps_index_v1_$profileId';

  /// Loads the 24-hour step breakdown (`index 0..23`) recorded for [dateKey].
  /// Returns a 24-element list of non-negative integers.
  static Future<List<int>> loadHourlySteps({
    required TempoRustDb db,
    required String profileId,
    required String dateKey,
  }) async {
    final buckets = List<int>.filled(24, 0);
    if (profileId.isEmpty || dateKey.isEmpty) return buckets;
    final raw = await db.getSetting(_hourlyKey(profileId, dateKey));
    if (raw == null || raw.isEmpty) return buckets;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        final len = decoded.length < 24 ? decoded.length : 24;
        for (int i = 0; i < len; i++) {
          final v = (decoded[i] as num?)?.toInt() ?? 0;
          buckets[i] = v < 0 ? 0 : v;
        }
      }
    } catch (_) {}
    return buckets;
  }

  /// Adds [delta] steps into the [hour] bucket (`0..23`) for [dateKey] and
  /// prunes stored hourly bucket keys older than 30 days.
  static Future<List<int>> recordHourlyDelta({
    required TempoRustDb db,
    required String profileId,
    required String dateKey,
    required int hour,
    required int delta,
  }) async {
    final buckets = await loadHourlySteps(
      db: db,
      profileId: profileId,
      dateKey: dateKey,
    );
    if (profileId.isEmpty || dateKey.isEmpty || delta <= 0) return buckets;
    final h = hour.clamp(0, 23);
    buckets[h] = (buckets[h] + delta).clamp(0, 200000);
    await db.setSetting(_hourlyKey(profileId, dateKey), jsonEncode(buckets));

    // Maintain a lightweight 30-day rolling index so settings never grow unbounded.
    final idxRaw = await db.getSetting(_hourlyIndexKey(profileId));
    final keys = <String>[];
    if (idxRaw != null && idxRaw.isNotEmpty) {
      try {
        final decoded = jsonDecode(idxRaw);
        if (decoded is List) {
          for (final item in decoded) {
            final s = item?.toString() ?? '';
            if (s.isNotEmpty) keys.add(s);
          }
        }
      } catch (_) {}
    }
    if (!keys.contains(dateKey)) {
      keys.add(dateKey);
      keys.sort();
      while (keys.length > 30) {
        final expired = keys.removeAt(0);
        await db.setSetting(_hourlyKey(profileId, expired), '');
      }
      await db.setSetting(_hourlyIndexKey(profileId), jsonEncode(keys));
    }

    return buckets;
  }

  /// Returns `true` if the Live Step Counter accuracy notice should be shown
  /// when toggling ON (returns `false` only if dismissed earlier today).
  static Future<bool> shouldShowAccuracyWarning(
    String profileId, {
    String? todayKeyOverride,
  }) async {
    if (profileId.isEmpty) return true;
    final today = todayKeyOverride ?? TempoRustDb.todayKey();
    final saved =
        await TempoRustDb.instance.getSetting(_warningDateKey(profileId));
    return saved != today;
  }

  /// Suppresses the Live Step Counter accuracy notice for the rest of today.
  static Future<void> dismissAccuracyWarningForToday(
    String profileId, {
    String? todayKeyOverride,
  }) async {
    if (profileId.isEmpty) return;
    final today = todayKeyOverride ?? TempoRustDb.todayKey();
    await TempoRustDb.instance.setSetting(_warningDateKey(profileId), today);
  }

  static Future<bool> isLiveEnabled(String profileId) async {
    if (profileId.isEmpty) return false;
    final raw = await TempoRustDb.instance.getSetting(_enabledKey(profileId));
    return raw == '1';
  }

  static Future<void> setLiveEnabled(String profileId, bool enabled) async {
    if (profileId.isEmpty) return;
    await TempoRustDb.instance.setSetting(
      _enabledKey(profileId),
      enabled ? '1' : '0',
    );
  }

  /// Handles user toggle ON/OFF cleanly, requesting `ACTIVITY_RECOGNITION`
  /// permission when enabling on mobile.
  static Future<({bool enabled, bool deniedPermanently})>
      requestAndToggleLiveSteps(String profileId, bool wantEnabled) async {
    if (!wantEnabled) {
      await setLiveEnabled(profileId, false);
      return (enabled: false, deniedPermanently: false);
    }

    if (kIsWeb) {
      await setLiveEnabled(profileId, true);
      return (enabled: true, deniedPermanently: false);
    }

    try {
      var status = await Permission.activityRecognition.status;
      if (!status.isGranted) {
        status = await Permission.activityRecognition.request();
      }
      if (status.isGranted) {
        await setLiveEnabled(profileId, true);
        return (enabled: true, deniedPermanently: false);
      }
      await setLiveEnabled(profileId, false);
      return (
        enabled: false,
        deniedPermanently: status.isPermanentlyDenied,
      );
    } catch (_) {
      // Fallback for desktop/test environments without native permission channel
      await setLiveEnabled(profileId, true);
      return (enabled: true, deniedPermanently: false);
    }
  }

  /// Pure computation returning `(deltaToAdd, nextLastSensor)`.
  static ({int delta, int nextLastSensor}) computeDelta({
    required String todayKey,
    required int sensorSteps,
    required String? savedDateKey,
    required int? savedLastSensor,
    int? savedUpdatedMs,
    int? nowMs,
    bool isStationary = false,
  }) {
    if (sensorSteps < 0) {
      return (delta: 0, nextLastSensor: savedLastSensor ?? 0);
    }

    // First reading ever, or first reading on a brand-new calendar day:
    // establish today's baseline without crediting prior boot-lifetime steps.
    if (savedDateKey != todayKey || savedLastSensor == null) {
      return (delta: 0, nextLastSensor: sensorSteps);
    }

    int rawDelta;
    if (sensorSteps >= savedLastSensor) {
      rawDelta = sensorSteps - savedLastSensor;
    } else {
      // Device rebooted mid-day (hardware counter reset to 0): credit all steps
      // walked since reboot on top of today's already-stored steps.
      rawDelta = sensorSteps;
    }

    if (rawDelta <= 0) {
      return (delta: 0, nextLastSensor: sensorSteps);
    }

    // Filter tiny 1-2 step desk-pickup jitter when the phone reports stationary
    // over a short burst (< 2 seconds).
    final elapsedMs = (savedUpdatedMs != null && nowMs != null)
        ? (nowMs - savedUpdatedMs).clamp(0, 86400000)
        : null;
    if (isStationary && rawDelta <= 2 && elapsedMs != null && elapsedMs < 2000) {
      return (delta: 0, nextLastSensor: sensorSteps);
    }

    // Realistic human cadence guard: max ~4.5 steps/sec (fast sprint) plus a
    // generous burst allowance of 25 steps for hardware batch delivery.
    int maxPlausibleDelta = 100000;
    if (elapsedMs != null && elapsedMs > 0) {
      final elapsedSec = elapsedMs / 1000.0;
      maxPlausibleDelta = ((elapsedSec * 4.5).ceil() + 25).clamp(25, 100000);
    }

    if (rawDelta > maxPlausibleDelta) {
      // Reject impossible hardware glitch spike while re-syncing checkpoint
      return (delta: 0, nextLastSensor: sensorSteps);
    }

    return (delta: rawDelta, nextLastSensor: sensorSteps);
  }

  /// Processes a live [sensorSteps] reading for [profileId], persisting both
  /// the updated checkpoint and any newly walked step delta into [TempoRustDb].
  /// Returns the updated total daily steps if steps changed, or `null` if unchanged.
  static Future<int?> ingestHardwareSteps({
    required TempoRustDb db,
    required String profileId,
    required int sensorSteps,
    String? todayKeyOverride,
    int? nowMsOverride,
    bool isStationary = false,
  }) async {
    final todayKey = todayKeyOverride ?? TempoRustDb.todayKey();
    final nowMs = nowMsOverride ?? DateTime.now().millisecondsSinceEpoch;
    final raw = await db.getSetting(_checkpointKey(profileId));

    String? savedDateKey;
    int? savedLastSensor;
    int? savedUpdatedMs;
    if (raw != null && raw.isNotEmpty) {
      try {
        final map = jsonDecode(raw);
        if (map is Map) {
          savedDateKey = map['dateKey']?.toString();
          savedLastSensor = (map['lastSensor'] as num?)?.toInt();
          savedUpdatedMs = (map['updatedMs'] as num?)?.toInt();
        }
      } catch (_) {}
    }

    final result = computeDelta(
      todayKey: todayKey,
      sensorSteps: sensorSteps,
      savedDateKey: savedDateKey,
      savedLastSensor: savedLastSensor,
      savedUpdatedMs: savedUpdatedMs,
      nowMs: nowMs,
      isStationary: isStationary,
    );

    await db.setSetting(
      _checkpointKey(profileId),
      jsonEncode({
        'dateKey': todayKey,
        'lastSensor': result.nextLastSensor,
        'updatedMs': nowMs,
      }),
    );

    if (result.delta <= 0) return null;

    final summary = await db.getDashboardSummary(profileId);
    final updatedTotal = (summary.today.steps + result.delta).clamp(0, 200000);
    await db.upsertDailyActivity(
      profileId: profileId,
      dateKey: todayKey,
      steps: updatedTotal,
    );
    final nowLocal = DateTime.fromMillisecondsSinceEpoch(nowMs).toLocal();
    await recordHourlyDelta(
      db: db,
      profileId: profileId,
      dateKey: todayKey,
      hour: nowLocal.hour,
      delta: result.delta,
    );
    return updatedTotal;
  }
}
