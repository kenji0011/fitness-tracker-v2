import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jiggicons/jiggicons.dart';

import '../services/app_update_service.dart';
import '../theme/app_colors.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'tempo_jigg_icon.dart';
import 'tempo_sliver_header.dart';
import 'tempo_toast.dart';

/// Displays Tempo's floating bottom update sheet with generous clearance above
/// Android's bottom navigation bar (gesture pill or 3-button bar).
Future<void> showTempoUpdateSheet(
  BuildContext context,
  TempoReleaseInfo release,
) {
  return showTempoSheet<void>(
    context: context,
    backgroundColor: null,
    skirtColor: Colors.transparent,
    showDragHandle: false,
    useRootNavigator: true,
    builder: (_) => _TempoUpdateFloatingModal(release: release),
  );
}

enum _UpdatePhase {
  idle,
  downloading,
  verifying,
  needsPermission,
  readyToInstall,
  error,
}

class _ReleaseNoteSection {
  final String? heading;
  final List<_ReleaseNoteItem> items;

  const _ReleaseNoteSection({this.heading, required this.items});
}

class _ReleaseNoteItem {
  final String? lead;
  final String body;
  final bool isBullet;

  const _ReleaseNoteItem({
    this.lead,
    required this.body,
    required this.isBullet,
  });
}

class _TempoUpdateFloatingModal extends StatefulWidget {
  final TempoReleaseInfo release;

  const _TempoUpdateFloatingModal({required this.release});

  @override
  State<_TempoUpdateFloatingModal> createState() =>
      _TempoUpdateFloatingModalState();
}

class _TempoUpdateFloatingModalState extends State<_TempoUpdateFloatingModal>
    with WidgetsBindingObserver {
  final JiggIconController _rocketController = JiggIconController();
  TempoDownloadCancelToken? _cancelToken;

  _UpdatePhase _phase = _UpdatePhase.idle;
  int _receivedBytes = 0;
  int _totalBytes = 0;
  String? _downloadedPath;
  String? _errorMessage;
  bool _awaitingPermissionReturn = false;
  late final List<_ReleaseNoteSection> _sections;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _totalBytes = widget.release.apkSizeBytes;
    _sections = _parseReleaseNotes(widget.release.releaseNotes);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _cancelToken?.cancel();
    _rocketController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _awaitingPermissionReturn &&
        _downloadedPath != null &&
        mounted) {
      _awaitingPermissionReturn = false;
      _launchInstaller(_downloadedPath!);
    }
  }

  Future<void> _startDownloadAndInstall() async {
    HapticFeedback.selectionClick();
    _rocketController.play();

    if (_downloadedPath != null) {
      await _launchInstaller(_downloadedPath!);
      return;
    }

    final token = TempoDownloadCancelToken();
    _cancelToken = token;

    setState(() {
      _phase = _UpdatePhase.downloading;
      _receivedBytes = 0;
      _totalBytes = widget.release.apkSizeBytes;
      _errorMessage = null;
    });

    try {
      final path = await AppUpdateService.downloadApk(
        widget.release,
        cancelToken: token,
        onProgress: (received, total) {
          if (!mounted) return;
          final effectiveTotal =
              total > 0 ? total : widget.release.apkSizeBytes;
          final verifying = effectiveTotal > 0 && received >= effectiveTotal;
          setState(() {
            _receivedBytes = received;
            _totalBytes = effectiveTotal;
            if (verifying && _phase == _UpdatePhase.downloading) {
              _phase = _UpdatePhase.verifying;
            }
          });
        },
      );

      if (!mounted) return;
      _downloadedPath = path;
      await _launchInstaller(path);
    } on TempoDownloadCancelledException {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.idle;
        _receivedBytes = 0;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  Future<void> _launchInstaller(String filePath) async {
    final canInstall = await AppUpdateService.canInstallPackages();
    if (!mounted) return;
    if (!canInstall) {
      setState(() {
        _phase = _UpdatePhase.needsPermission;
      });
      return;
    }

    setState(() => _phase = _UpdatePhase.readyToInstall);
    final res = await AppUpdateService.installApk(filePath);
    if (!mounted) return;

    if (res.needsPermission) {
      setState(() => _phase = _UpdatePhase.needsPermission);
      return;
    }

    if (!res.ok) {
      setState(() {
        _phase = _UpdatePhase.error;
        _errorMessage = res.message ?? 'Could not open Android installer.';
      });
    }
  }

  Future<void> _openPermissionSettings() async {
    HapticFeedback.selectionClick();
    _awaitingPermissionReturn = true;
    final opened = await AppUpdateService.openInstallPermissionSettings();
    if (!opened && mounted) {
      _awaitingPermissionReturn = false;
      showTempoToast(
        context,
        'Open Android Settings to allow Tempo to install updates',
        isError: true,
      );
    }
  }

  void _cancelDownload() {
    HapticFeedback.selectionClick();
    _cancelToken?.cancel();
  }

  Future<void> _skipVersion() async {
    HapticFeedback.selectionClick();
    await AppUpdateService.skipVersion(widget.release.version);
    if (!mounted) return;
    Navigator.of(context).pop();
    showTempoToast(context, 'Skipped ${widget.release.displayVersion}');
  }

  String _formatMb(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  /// Parses GitHub release markdown into clean, structured sections with
  /// zero raw backticks, duplicate title lines, or stray markdown tokens.
  static List<_ReleaseNoteSection> _parseReleaseNotes(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return const [
        _ReleaseNoteSection(
          heading: "What's New",
          items: [
            _ReleaseNoteItem(
              body:
                  'Performance improvements, bug fixes, and the latest Tempo features.',
              isBullet: false,
            ),
          ],
        ),
      ];
    }

    final sections = <_ReleaseNoteSection>[];
    String? currentHeading;
    var currentItems = <_ReleaseNoteItem>[];

    void flushSection() {
      if (currentItems.isNotEmpty) {
        sections.add(
          _ReleaseNoteSection(heading: currentHeading, items: currentItems),
        );
        currentItems = <_ReleaseNoteItem>[];
      }
    }

    final headingPattern = RegExp(r'^#{1,4}\s+(.+)$');
    final bulletPattern = RegExp(r'^\s*[\-\*•]\s+(.+)$');
    final versionTitlePattern = RegExp(
      r'^tempo(\s+fitness)?\s+v?\d+\.\d+',
      caseSensitive: false,
    );

    for (final rawLine in trimmed.split('\n')) {
      final line = rawLine.trim();
      if (line.isEmpty || line == '---') continue;

      final headingMatch = headingPattern.firstMatch(line);
      if (headingMatch != null) {
        final headingText = _stripInlineMarkdown(headingMatch.group(1)!);
        // Skip redundant top-level version banner (already shown in header)
        if (versionTitlePattern.hasMatch(headingText)) continue;
        flushSection();
        currentHeading = headingText;
        continue;
      }

      final bulletMatch = bulletPattern.firstMatch(rawLine);
      final isBullet = bulletMatch != null;
      final content = _stripInlineMarkdown(
        isBullet ? bulletMatch.group(1)! : line,
      );
      if (content.isEmpty || versionTitlePattern.hasMatch(content)) continue;

      // Split bold lead-in phrase (`Feature Name: description`) for clear scanning
      final colonIdx = content.indexOf(':');
      if (isBullet && colonIdx > 2 && colonIdx < 48) {
        final lead = content.substring(0, colonIdx).trim();
        final rest = content.substring(colonIdx + 1).trim();
        currentItems.add(
          _ReleaseNoteItem(
            lead: lead,
            body: rest.isEmpty ? '' : rest,
            isBullet: true,
          ),
        );
      } else {
        currentItems.add(_ReleaseNoteItem(body: content, isBullet: isBullet));
      }
    }

    flushSection();

    if (sections.isEmpty) {
      return const [
        _ReleaseNoteSection(
          heading: "What's New",
          items: [
            _ReleaseNoteItem(
              body:
                  'Performance improvements, bug fixes, and the latest Tempo features.',
              isBullet: false,
            ),
          ],
        ),
      ];
    }
    return sections;
  }

  static String _stripInlineMarkdown(String text) {
    return text
        .replaceAll('**', '')
        .replaceAll('__', '')
        .replaceAll('`', '')
        .trim();
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomInset = math.max(MediaQuery.viewPaddingOf(context).bottom, 14.0);
    // Generous bottom clearance above Android gesture pill / 3-button nav bar
    final floatingBottomMargin = bottomInset + 20.0;

    final progress = (_totalBytes > 0)
        ? (_receivedBytes / _totalBytes).clamp(0.0, 1.0)
        : 0.0;
    final pct = (progress * 100).round();

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, floatingBottomMargin),
      child: Container(
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(26),
          border: Border.all(color: c.cardBorder, width: 1.0),
          boxShadow: c.isDark
              ? null
              : [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.14),
                    blurRadius: 28,
                    spreadRadius: -8,
                    offset: const Offset(0, 12),
                  ),
                ],
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 10, 20, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Drag pill
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textTertiary.withValues(alpha: 0.32),
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Header: Semantic Rocket Badge + Title + High-Contrast Version Row + 44dp Dismiss
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: c.accentSoft,
                      shape: BoxShape.circle,
                    ),
                    child: Center(
                      child: TempoJiggIcon(
                        'rocket',
                        variant: JiggIconVariant.solid,
                        color: c.accent,
                        size: 22,
                        controller: _rocketController,
                        trigger: JiggIconTrigger.appear,
                        fallbackIcon: Icons.rocket_launch_rounded,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Update Available',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 19,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.35,
                            height: 1.15,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 6,
                          runSpacing: 4,
                          children: [
                            if (AppUpdateService.currentDisplayVersion !=
                                widget.release.displayVersion) ...[
                              Text(
                                AppUpdateService.currentDisplayVersion,
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                              Icon(
                                Icons.arrow_forward_rounded,
                                size: 13,
                                color: c.textTertiary,
                              ),
                            ],
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: c.accentSoft,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                widget.release.displayVersion,
                                style: TextStyle(
                                  // Light Mode contrast guardrail: avoid low-contrast
                                  // small orange ink on light surfaces.
                                  color: c.isDark ? c.accent : c.textPrimary,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            Text(
                              '· ${widget.release.formattedSize}',
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  TempoGlassCircleButton(
                    size: 44,
                    tooltip: 'Dismiss',
                    enableBlur: false,
                    onPressed: () {
                      _cancelToken?.cancel();
                      Navigator.of(context).pop();
                    },
                    icon: Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: c.icon,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 16),
              Divider(height: 1, thickness: 1, color: c.divider),

              // Hairline-framed structured release notes (no nested box clutter)
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 200),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int s = 0; s < _sections.length; s++) ...[
                        if (s > 0) const SizedBox(height: 12),
                        if (_sections[s].heading != null) ...[
                          Text(
                            _sections[s].heading!.toUpperCase(),
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.85,
                            ),
                          ),
                          const SizedBox(height: 6),
                        ],
                        for (int i = 0; i < _sections[s].items.length; i++) ...[
                          if (i > 0) const SizedBox(height: 6),
                          _buildNoteItem(c, _sections[s].items[i]),
                        ],
                      ],
                    ],
                  ),
                ),
              ),

              Divider(height: 1, thickness: 1, color: c.divider),
              const SizedBox(height: 16),

              // Dynamic action & progress area
              if (_phase == _UpdatePhase.downloading ||
                  _phase == _UpdatePhase.verifying) ...[
                Row(
                  children: [
                    Text(
                      _phase == _UpdatePhase.verifying
                          ? 'Verifying package...'
                          : 'Downloading update...',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      _totalBytes > 0
                          ? '${_formatMb(_receivedBytes)} / ${_formatMb(_totalBytes)} MB ($pct%)'
                          : '${_formatMb(_receivedBytes)} MB',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: LinearProgressIndicator(
                    value: _phase == _UpdatePhase.verifying
                        ? null
                        : (_totalBytes > 0 ? progress : null),
                    minHeight: 6,
                    backgroundColor: c.searchBg,
                    valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                  ),
                ),
                const SizedBox(height: 14),
                _SheetSecondaryPill(
                  label: 'Cancel download',
                  textColor: c.textPrimary,
                  backgroundColor: c.searchBg,
                  height: 46,
                  onPressed: _cancelDownload,
                ),
              ] else if (_phase == _UpdatePhase.needsPermission) ...[
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.cardAlt,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.cardBorder),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.verified_user_outlined,
                        size: 18,
                        color: c.textPrimary,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Enable "Allow from this source" in Android Settings for Tempo — installation resumes automatically when you return.',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 13,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                TempoBouncyButton(
                  height: 48,
                  onPressed: _openPermissionSettings,
                  child: const Text('Allow in Settings'),
                ),
              ] else ...[
                if (_phase == _UpdatePhase.error && _errorMessage != null) ...[
                  Container(
                    margin: const EdgeInsets.only(bottom: 12),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: c.moveRed.withValues(alpha: c.isDark ? 0.16 : 0.10),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.error_outline_rounded,
                          size: 18,
                          color: c.moveRed,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _errorMessage!,
                            style: TextStyle(
                              color: c.isDark ? c.textPrimary : c.moveRed,
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                TempoBouncyButton(
                  height: 50,
                  onPressed: _startDownloadAndInstall,
                  child: Text(
                    _phase == _UpdatePhase.readyToInstall
                        ? 'Install update'
                        : (_phase == _UpdatePhase.error
                            ? 'Retry download'
                            : 'Update now'),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _SheetSecondaryPill(
                        label: 'Later',
                        textColor: c.textPrimary,
                        backgroundColor: c.searchBg,
                        height: 44,
                        onPressed: () {
                          HapticFeedback.selectionClick();
                          Navigator.of(context).pop();
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _SheetSecondaryPill(
                        label: 'Skip version',
                        textColor: c.textSecondary,
                        backgroundColor: c.cardAlt,
                        height: 44,
                        onPressed: _skipVersion,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildNoteItem(AppColors c, _ReleaseNoteItem item) {
    final textStyle = TextStyle(
      color: c.textSecondary,
      fontSize: 13.5,
      height: 1.42,
    );

    final Widget textWidget = item.lead != null
        ? Text.rich(
            TextSpan(
              children: [
                TextSpan(
                  text: item.body.isEmpty ? item.lead! : '${item.lead!}: ',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.42,
                  ),
                ),
                if (item.body.isNotEmpty)
                  TextSpan(text: item.body, style: textStyle),
              ],
            ),
          )
        : Text(
            item.body,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 13.5,
              height: 1.42,
            ),
          );

    if (!item.isBullet) return textWidget;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 7, right: 9),
          child: Container(
            width: 4.5,
            height: 4.5,
            decoration: BoxDecoration(
              color: c.textTertiary,
              shape: BoxShape.circle,
            ),
          ),
        ),
        Expanded(child: textWidget),
      ],
    );
  }
}

class _SheetSecondaryPill extends StatefulWidget {
  final String label;
  final Color textColor;
  final Color backgroundColor;
  final double height;
  final VoidCallback onPressed;

  const _SheetSecondaryPill({
    required this.label,
    required this.textColor,
    required this.backgroundColor,
    required this.height,
    required this.onPressed,
  });

  @override
  State<_SheetSecondaryPill> createState() => _SheetSecondaryPillState();
}

class _SheetSecondaryPillState extends State<_SheetSecondaryPill> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => setState(() => _pressed = true),
      onTapUp: (_) => setState(() => _pressed = false),
      onTapCancel: () => setState(() => _pressed = false),
      onTap: widget.onPressed,
      child: AnimatedScale(
        scale: _pressed ? 0.96 : 1.0,
        duration: const Duration(milliseconds: 110),
        curve: Curves.easeOutCubic,
        child: Container(
          height: widget.height,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          decoration: BoxDecoration(
            color: widget.backgroundColor,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            widget.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: widget.textColor,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}
