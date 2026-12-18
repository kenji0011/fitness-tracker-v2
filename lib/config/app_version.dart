/// Fallback release version when native PackageManager is unavailable (e.g. unit tests).
/// On Android, [AppUpdateService.getInstalledVersion] reads the live APK `versionName`.
const String kTempoVersionNumber = '2.2.0';
const String kTempoDisplayVersion = 'V$kTempoVersionNumber - R';
