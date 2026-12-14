---
description: Workspace safety rules for building and updating Tempo on physical Android devices.
---

# Tempo Workspace Rules

## Android Device Installs & Updates (Preserve User Data)
- **NEVER run `flutter install`** on a physical Android device unless the user explicitly asks to uninstall or wipe the app. `flutter install` uninstalls the existing app first and permanently deletes local offline SQLite data and user progression.
- **ALWAYS perform in-place APK updates** using Android SDK `adb.exe` with `-r` (replace, keeping app data):
  ```powershell
  & "$env:LOCALAPPDATA\Android\Sdk\platform-tools\adb.exe" -s <device-id> install -r build\app\outputs\flutter-apk\app-release.apk
  ```
- If `adb install -r` fails due to a signing or downgrade conflict (`INSTALL_FAILED_UPDATE_INCOMPATIBLE` / `INSTALL_FAILED_VERSION_DOWNGRADE`), **STOP and ask the user** before uninstalling—never auto-uninstall.
