import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:intl/intl.dart';
import 'package:jiggicons/jiggicons.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/app_update_service.dart';
import '../services/local_backup_service.dart';
import '../services/local_media_service.dart';
import '../services/step_counter_sync.dart';
import '../services/tempo_rust_db.dart';
import '../services/weight_unit_helper.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/pin_pad_sheet.dart';
import '../widgets/step_accuracy_warning_sheet.dart';
import '../widgets/tempo_jigg_icon.dart';
import '../widgets/tempo_morph_route.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_spotlight_tour.dart';
import '../widgets/tempo_toast.dart';
import 'about_app_screen.dart';
import 'appearance_settings_screen.dart';
import 'avatar_crop_screen.dart';
import 'intro_walkthrough_screen.dart';

class MyProfile extends StatefulWidget {
  final int refreshVersion;
  final bool showChatbot;
  final VoidCallback? onOpenProfileSwitcher;

  const MyProfile({
    super.key,
    this.refreshVersion = 0,
    this.showChatbot = false,
    this.onOpenProfileSwitcher,
  });

  @override
  State<MyProfile> createState() => _MyProfileState();
}

class _MyProfileState extends State<MyProfile> {
  final GlobalKey _aboutTempoTileKey = GlobalKey();
  final ImagePicker _imagePicker = ImagePicker();
  String _weightUnit = 'kg';
  bool _liveStepsEnabled = false;
  bool _wasTickerEnabled = false;
  bool _needsRefresh = false;
  final GlobalKey _avatarHintKey = GlobalKey();
  final GlobalKey _identityHintKey = GlobalKey();

  @override
  void initState() {
    super.initState();
    _loadProfilePrefs();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.of(context);
    if (enabled && !_wasTickerEnabled) {
      if (_needsRefresh) {
        _needsRefresh = false;
        _loadProfilePrefs();
      }
      _maybeShowSpotlight();
    }
    _wasTickerEnabled = enabled;
  }

  void _maybeShowSpotlight({bool forceShow = false}) {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null || pid.isEmpty) return;
    TempoSpotlightTour.showIfNeeded(
      context: context,
      profileId: pid,
      screenId: 'profile',
      forceShow: forceShow,
      delay: forceShow
          ? const Duration(milliseconds: 120)
          : const Duration(milliseconds: 520),
      steps: [
        TempoSpotlightStep(
          targetKey: _avatarHintKey,
          title: 'Crop your profile photo',
          description:
              'Tap your avatar anytime to upload from gallery or camera with pinch-to-zoom circular cropping.',
          borderRadius: 999,
          padding: const EdgeInsets.all(6),
        ),
        TempoSpotlightStep(
          targetKey: _identityHintKey,
          title: 'Quick profile switcher',
          description:
              'Double-tap your profile header or the Profile tab icon to switch between local profiles.',
          borderRadius: 20,
        ),
      ],
    );
  }

  @override
  void didUpdateWidget(covariant MyProfile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refreshVersion != oldWidget.refreshVersion) {
      if (TickerMode.of(context)) {
        _needsRefresh = false;
        _loadProfilePrefs();
      } else {
        _needsRefresh = true;
      }
    }
  }

  Future<void> _loadProfilePrefs() async {
    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    final unit = await WeightUnitHelper.loadUnit(pid);
    final liveSteps =
        pid != null ? await StepCounterSync.isLiveEnabled(pid) : false;
    if (mounted && (unit != _weightUnit || liveSteps != _liveStepsEnabled)) {
      setState(() {
        _weightUnit = unit;
        _liveStepsEnabled = liveSteps;
      });
    }
  }

  Future<void> _toggleLiveSteps(bool wantEnabled) async {
    final profileProvider = context.read<ActiveProfileProvider>();
    final pid = profileProvider.activeProfileId;
    if (pid == null) return;
    HapticFeedback.selectionClick();

    if (wantEnabled && await StepCounterSync.shouldShowAccuracyWarning(pid)) {
      if (!mounted) return;
      final choice = await showStepAccuracyWarningSheet(context);
      if (!mounted || choice == null || !choice.proceed) return;
      if (choice.suppressForToday) {
        await StepCounterSync.dismissAccuracyWarningForToday(pid);
      }
    }

    final res = await StepCounterSync.requestAndToggleLiveSteps(pid, wantEnabled);
    if (!mounted) return;
    setState(() => _liveStepsEnabled = res.enabled);
    profileProvider.notifyDataChanged();
    if (res.enabled) {
      showTempoToast(context, 'Live step counter enabled');
    } else if (wantEnabled && res.deniedPermanently) {
      showTempoToast(
        context,
        'Enable Physical Activity in phone settings',
        isError: true,
      );
      await openAppSettings();
    } else if (wantEnabled) {
      showTempoToast(
        context,
        'Physical Activity permission is needed for live steps',
        isError: true,
      );
    } else {
      showTempoToast(context, 'Live step counter paused');
    }
  }

  Future<void> _changeAvatar(LocalProfile profile) async {
    final c = AppColors.of(context, listen: false);
    final source = await showTempoSheet<ImageSource>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 10, 20, bottomPad + 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: mc.accent.withValues(
                        alpha: mc.isDark ? 0.22 : 0.13,
                      ),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      CupertinoIcons.camera_fill,
                      color: mc.accent,
                      size: 19,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Update profile photo',
                      style: TextStyle(
                        color: mc.textPrimary,
                        fontSize: 19,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                      ),
                    ),
                  ),
                  GestureDetector(
                    onTap: () => Navigator.of(ctx).pop(),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: mc.searchBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        CupertinoIcons.xmark,
                        size: 16,
                        color: mc.textSecondary,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              _sheetActionRow(
                c: mc,
                icon: CupertinoIcons.photo_fill,
                badgeColor: const Color(0xFF4B9EF7),
                label: 'Choose from gallery',
                onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
              ),
              const SizedBox(height: 10),
              _sheetActionRow(
                c: mc,
                icon: CupertinoIcons.camera_fill,
                badgeColor: mc.accent,
                label: 'Take photo',
                onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
              ),
            ],
          ),
        );
      },
    );
    if (source == null || !mounted) return;

    final picked = await _imagePicker.pickImage(
      source: source,
      imageQuality: 92,
      maxWidth: 1600,
    );
    if (picked == null || !mounted) return;

    final croppedBytes = await Navigator.of(context).push<Uint8List?>(
      MaterialPageRoute(
        builder: (_) => AvatarCropScreen(imagePath: picked.path),
      ),
    );
    if (croppedBytes == null || !mounted) return;

    final savedPath = await LocalMediaService.saveProfileAvatarBytes(
      profileId: profile.id,
      bytes: croppedBytes,
    );
    if (!mounted) return;
    await context.read<ActiveProfileProvider>().updateActiveProfile(
          avatarPath: savedPath,
        );
    if (mounted) {
      showTempoToast(context, 'Profile photo updated');
    }
  }

  Future<void> _editProfileDetails(LocalProfile profile) async {
    final nameCtrl = TextEditingController(text: profile.displayName);
    final heightCtrl = TextEditingController(
      text: profile.heightCm > 0 ? profile.heightCm.toStringAsFixed(0) : '',
    );
    final weightCtrl = TextEditingController(
      text: profile.weightKg > 0
          ? WeightUnitHelper.toDisplay(profile.weightKg, _weightUnit)
              .toStringAsFixed(1)
          : '',
    );
    final calGoalCtrl =
        TextEditingController(text: profile.dailyCaloriesGoal.toString());
    final minGoalCtrl =
        TextEditingController(text: profile.dailyMinutesGoal.toString());
    final stepsGoalCtrl =
        TextEditingController(text: profile.dailyStepsGoal.toString());

    final c = AppColors.of(context, listen: false);
    bool wantsPhotoChange = false;
    final saved = await showTempoSheet<bool>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomInset = MediaQuery.viewInsetsOf(ctx).bottom > 0
            ? MediaQuery.viewInsetsOf(ctx).bottom
            : MediaQuery.paddingOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 4, 20, bottomInset + 20),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Clean Modal Header
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Edit Profile',
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.35,
                        ),
                      ),
                    ),
                    GestureDetector(
                      onTap: () => Navigator.of(ctx).pop(false),
                      child: Container(
                        width: 34,
                        height: 34,
                        decoration: BoxDecoration(
                          color: mc.searchBg,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          CupertinoIcons.xmark,
                          size: 16,
                          color: mc.textSecondary,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Centered Avatar + Inline Display Name Header
                Center(
                  child: GestureDetector(
                    onTap: () {
                      wantsPhotoChange = true;
                      Navigator.of(ctx).pop(false);
                    },
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        LocalProfileAvatar(
                          name: profile.displayName,
                          avatarPath: profile.avatarPath,
                          size: 72,
                          showBorder: true,
                          showShadow: false,
                        ),
                        Positioned(
                          right: -2,
                          bottom: -2,
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: mc.accent,
                              shape: BoxShape.circle,
                              border: Border.all(color: mc.card, width: 2),
                            ),
                            child: const Icon(
                              CupertinoIcons.camera_fill,
                              size: 12,
                              color: Colors.white,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  height: 46,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: mc.searchBg,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TextField(
                    controller: nameCtrl,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: mc.textPrimary,
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      disabledBorder: InputBorder.none,
                      isDense: true,
                      contentPadding: EdgeInsets.zero,
                      hintText: 'Display name',
                      hintStyle: TextStyle(
                        color: mc.textTertiary,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Body Stats (2-Column Hairline Split)
                _modalSectionLabel('BODY STATS', mc),
                _modalGroupedTray(
                  mc,
                  children: [
                    _sheetSplitRow(
                      left: _sheetCompactField(
                        label: 'Height',
                        unit: 'cm',
                        ctrl: heightCtrl,
                        c: mc,
                      ),
                      right: _sheetCompactField(
                        label: 'Weight',
                        unit: _weightUnit,
                        ctrl: weightCtrl,
                        c: mc,
                      ),
                      c: mc,
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Daily Goals
                _modalSectionLabel('DAILY GOALS', mc),
                _modalGroupedTray(
                  mc,
                  children: [
                    _sheetInputRow(
                      label: 'Calories',
                      unit: 'kcal',
                      ctrl: calGoalCtrl,
                      c: mc,
                      icon: CupertinoIcons.flame_fill,
                      badgeColor: const Color(0xFFF36432),
                    ),
                    _sheetInputRow(
                      label: 'Activity',
                      unit: 'min',
                      ctrl: minGoalCtrl,
                      c: mc,
                      icon: CupertinoIcons.clock_fill,
                      badgeColor: const Color(0xFF56B7FF),
                    ),
                    _sheetInputRow(
                      label: 'Steps',
                      ctrl: stepsGoalCtrl,
                      c: mc,
                      icon: Icons.directions_run_rounded,
                      badgeColor: const Color(0xFF34C759),
                    ),
                  ],
                ),
                const SizedBox(height: 20),

                TempoBouncyButton(
                  height: 50,
                  backgroundColor: mc.accent,
                  foregroundColor: Colors.white,
                  onPressed: () {
                    HapticFeedback.lightImpact();
                    Navigator.of(ctx).pop(true);
                  },
                  child: const Text(
                    'Save Changes',
                    style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );

    if (wantsPhotoChange && mounted) {
      await _changeAvatar(profile);
    } else if (saved == true && mounted) {
      final parsedWeight = double.tryParse(weightCtrl.text.trim());
      final weightKg = parsedWeight != null
          ? WeightUnitHelper.fromDisplay(parsedWeight, _weightUnit)
          : null;
      await context.read<ActiveProfileProvider>().updateActiveProfile(
            displayName: nameCtrl.text.trim().isNotEmpty
                ? nameCtrl.text.trim()
                : null,
            heightCm: double.tryParse(heightCtrl.text.trim()),
            weightKg: weightKg,
            dailyCaloriesGoal: int.tryParse(calGoalCtrl.text.trim()),
            dailyMinutesGoal: int.tryParse(minGoalCtrl.text.trim()),
            dailyStepsGoal: int.tryParse(stepsGoalCtrl.text.trim()),
          );
    }

    nameCtrl.dispose();
    heightCtrl.dispose();
    weightCtrl.dispose();
    calGoalCtrl.dispose();
    minGoalCtrl.dispose();
    stepsGoalCtrl.dispose();
  }

  Widget _modalSectionLabel(String text, AppColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 0, 6, 7),
      child: Text(
        text,
        style: TextStyle(
          color: c.textTertiary,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.65,
        ),
      ),
    );
  }

  Widget _modalGroupedTray(
    AppColors c, {
    required List<Widget> children,
  }) {
    final items = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(
          Divider(
            height: 0.6,
            thickness: 0.6,
            indent: 14,
            endIndent: 14,
            color: c.divider,
          ),
        );
      }
      items.add(children[i]);
    }
    return Container(
      decoration: BoxDecoration(
        color: c.searchBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
          color: c.isDark
              ? Colors.white.withValues(alpha: 0.08)
              : Colors.black.withValues(alpha: 0.045),
          width: 0.8,
        ),
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }

  Widget _sheetInputRow({
    required String label,
    required TextEditingController ctrl,
    required AppColors c,
    required IconData icon,
    required Color badgeColor,
    String? unit,
    bool numeric = true,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: badgeColor,
              shape: BoxShape.circle,
            ),
            child: Center(
              child: Icon(icon, color: Colors.white, size: 16),
            ),
          ),
          const SizedBox(width: 12),
          Text(
            label,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextField(
              controller: ctrl,
              textAlign: TextAlign.right,
              keyboardType: numeric
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : TextInputType.text,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              decoration: InputDecoration(
                isDense: true,
                filled: false,
                border: InputBorder.none,
                focusedBorder: InputBorder.none,
                enabledBorder: InputBorder.none,
                disabledBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 4),
                hintText: numeric ? '0' : 'Enter name',
                hintStyle: TextStyle(color: c.textTertiary),
              ),
            ),
          ),
          if (unit != null) ...[
            const SizedBox(width: 6),
            Text(
              unit,
              style: TextStyle(
                color: c.textTertiary,
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _sheetSplitRow({
    required Widget left,
    required Widget right,
    required AppColors c,
  }) {
    return IntrinsicHeight(
      child: Row(
        children: [
          Expanded(child: left),
          Container(
            width: 0.7,
            margin: const EdgeInsets.symmetric(vertical: 10),
            color: c.divider,
          ),
          Expanded(child: right),
        ],
      ),
    );
  }

  Widget _sheetCompactField({
    required String label,
    required String unit,
    required TextEditingController ctrl,
    required AppColors c,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: ctrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 16.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  decoration: const InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.symmetric(vertical: 2),
                  ),
                ),
              ),
              Text(
                unit,
                style: TextStyle(
                  color: c.textTertiary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _changePin(LocalProfile profile) async {
    final provider = context.read<ActiveProfileProvider>();

    final currentPin = await showApplePinPadSheet(
      context: context,
      title: 'Current PIN',
      subtitle: 'Verify your existing 4-digit PIN',
      onVerify: (pin) => TempoRustDb.instance.verifyPin(profile.id, pin),
    );
    if (currentPin == null || !mounted) return;

    final newPin = await showApplePinPadSheet(
      context: context,
      title: 'New 4-Digit PIN',
      subtitle: 'Choose a new 4-digit PIN',
    );
    if (newPin == null || !mounted) return;

    final confirmed = await showApplePinPadSheet(
      context: context,
      title: 'Confirm New PIN',
      subtitle: 'Re-enter your new 4-digit PIN',
      onVerify: (p) async => p == newPin,
    );
    if (confirmed == null || !mounted) return;

    try {
      await provider.changePin(
        profileId: profile.id,
        currentPin: currentPin,
        newPin: newPin,
      );
      if (mounted) {
        showTempoToast(context, '4-digit PIN updated');
      }
    } catch (e) {
      if (mounted) {
        showTempoToast(context, 'Could not update PIN: $e', isError: true);
      }
    }
  }

  String _formatFriendlyBackupDate(DateTime dt) {
    final local = dt.toLocal();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    final timeStr = DateFormat('h:mm a').format(local);
    if (diff == 0) return 'Today · $timeStr';
    if (diff == 1) return 'Yesterday · $timeStr';
    return '${DateFormat('MMM d, yyyy').format(local)} · $timeStr';
  }

  Widget _sheetActionRow({
    required AppColors c,
    required IconData icon,
    required Color badgeColor,
    required String label,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        decoration: BoxDecoration(
          color: c.searchBg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: badgeColor,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: Colors.white, size: 17),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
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

  Future<void> _openBackupSheet(LocalProfile profile) async {
    final c = AppColors.of(context, listen: false);
    final profileProvider = context.read<ActiveProfileProvider>();
    List<LocalBackupEntry> backups = await LocalBackupService.listBackups();
    bool busy = false;
    if (!mounted) return;

    await showTempoSheet<void>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final mc = AppColors.of(ctx);
          final safeBottom = MediaQuery.paddingOf(ctx).bottom;
          final maxH = MediaQuery.sizeOf(ctx).height * 0.68;
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: maxH),
            child: Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, safeBottom + 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Backup & Restore',
                          style: TextStyle(
                            color: mc.textPrimary,
                            fontSize: 20,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -0.35,
                          ),
                        ),
                      ),
                      GestureDetector(
                        onTap: () => Navigator.of(ctx).pop(),
                        child: Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: mc.searchBg,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            CupertinoIcons.xmark,
                            size: 16,
                            color: mc.textSecondary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Keep a safe copy of your workouts and progress on this phone.',
                    style: TextStyle(
                      color: mc.textSecondary,
                      fontSize: 13.5,
                      height: 1.4,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TempoBouncyButton(
                    height: 50,
                    backgroundColor: mc.accent,
                    foregroundColor: Colors.white,
                    onPressed: busy
                        ? null
                        : () async {
                            setSheetState(() => busy = true);
                            try {
                              await LocalBackupService.exportProfileBackup(
                                profile,
                              );
                              final updated =
                                  await LocalBackupService.listBackups();
                              if (ctx.mounted) {
                                setSheetState(() {
                                  backups = updated;
                                  busy = false;
                                });
                              }
                              if (mounted) {
                                showTempoToast(context, 'Backup saved');
                              }
                            } catch (_) {
                              if (ctx.mounted) {
                                setSheetState(() => busy = false);
                              }
                              if (mounted) {
                                showTempoToast(
                                  context,
                                  'Could not save backup',
                                  isError: true,
                                );
                              }
                            }
                          },
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const TempoJiggIcon(
                          'download',
                          variant: JiggIconVariant.solid,
                          color: Colors.white,
                          size: 18,
                          trigger: JiggIconTrigger.appear,
                          fallbackIcon: CupertinoIcons.tray_arrow_down_fill,
                        ),
                        const SizedBox(width: 8),
                        Text(
                          busy ? 'Saving...' : 'Back Up Now',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 18),
                  Text(
                    'SAVED BACKUPS',
                    style: TextStyle(
                      color: mc.textTertiary,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.65,
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (backups.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 18,
                      ),
                      decoration: BoxDecoration(
                        color: mc.searchBg,
                        borderRadius: BorderRadius.circular(18),
                      ),
                      child: Text(
                        'No saved backups yet.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: mc.textSecondary,
                          fontSize: 13.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    )
                  else
                    Flexible(
                      child: Container(
                        decoration: BoxDecoration(
                          color: mc.searchBg,
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: ListView.separated(
                          shrinkWrap: true,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 4,
                          ),
                          itemCount: backups.length,
                          separatorBuilder: (_, __) => Divider(
                            height: 1,
                            thickness: 0.5,
                            color: mc.divider,
                          ),
                          itemBuilder: (_, i) {
                            final entry = backups[i];
                            final friendlyDate =
                                _formatFriendlyBackupDate(entry.modifiedAt);
                            return Padding(
                              padding: const EdgeInsets.symmetric(vertical: 11),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          friendlyDate,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: mc.textPrimary,
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          'Saved on this phone',
                                          style: TextStyle(
                                            color: mc.textTertiary,
                                            fontSize: 12,
                                            fontWeight: FontWeight.w500,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  GestureDetector(
                                    onTap: busy
                                        ? null
                                        : () async {
                                            setSheetState(() => busy = true);
                                            try {
                                              await LocalBackupService
                                                  .restoreBackupFile(
                                                profileId: profile.id,
                                                filePath: entry.filePath,
                                              );
                                              await profileProvider
                                                  .refreshProfiles();
                                              await _loadProfilePrefs();
                                              if (ctx.mounted) {
                                                Navigator.of(ctx).pop();
                                              }
                                              if (mounted) {
                                                showTempoToast(
                                                  context,
                                                  'Backup restored',
                                                );
                                              }
                                            } catch (_) {
                                              if (ctx.mounted) {
                                                setSheetState(
                                                  () => busy = false,
                                                );
                                              }
                                              if (mounted) {
                                                showTempoToast(
                                                  context,
                                                  'Could not restore backup',
                                                  isError: true,
                                                );
                                              }
                                            }
                                          },
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 14,
                                        vertical: 7,
                                      ),
                                      decoration: BoxDecoration(
                                        color: mc.accent,
                                        borderRadius:
                                            BorderRadius.circular(999),
                                      ),
                                      child: const Text(
                                        'Restore',
                                        style: TextStyle(
                                          color: Colors.white,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmDeleteProfile(LocalProfile profile) async {
    final pin = await showApplePinPadSheet(
      context: context,
      title: 'Delete ${profile.displayName}?',
      subtitle: 'Enter 4-digit PIN to permanently delete local data',
      onVerify: (entered) =>
          TempoRustDb.instance.verifyPin(profile.id, entered),
    );
    if (pin == null || !mounted) return;

    await context.read<ActiveProfileProvider>().deleteProfile(profile.id);
  }

  String _profileMetaLine(LocalProfile profile) {
    final parts = <String>[];
    if (profile.gender.trim().isNotEmpty &&
        profile.gender.toLowerCase() != 'prefer not to say') {
      parts.add(profile.gender.trim());
    }
    if (profile.heightCm > 0) {
      parts.add('${profile.heightCm.toStringAsFixed(0)}cm');
    }
    if (profile.weightKg > 0) {
      parts.add(
        WeightUnitHelper.format(
          profile.weightKg,
          _weightUnit,
          decimals: 1,
          includeSpace: false,
        ),
      );
    }
    if (profile.age > 0) {
      parts.add('${profile.age}');
    } else if (profile.bmi > 0) {
      parts.add('BMI ${profile.bmi.toStringAsFixed(1)}');
    }
    return parts.isEmpty ? 'Tap to complete profile details' : parts.join(' | ');
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final themeProvider = context.watch<ThemeProvider>();
    final profileProvider = context.watch<ActiveProfileProvider>();
    final profile = profileProvider.activeProfile;

    if (profile == null) {
      return Scaffold(
        backgroundColor: c.scaffold,
        body: Center(child: CupertinoActivityIndicator(color: c.accent)),
      );
    }

    return Scaffold(
      backgroundColor: c.scaffold,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          const TempoSliverHeader(title: 'Profile'),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(18, 6, 18, 128),
            sliver: SliverList.list(
              children: [
                // --- Fitness-Themed Centered Hero Profile Card ---
                GestureDetector(
                  key: _identityHintKey,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _editProfileDetails(profile),
                  onDoubleTap: () {
                    HapticFeedback.mediumImpact();
                    widget.onOpenProfileSwitcher?.call();
                  },
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(28),
                    child: Container(
                      decoration: BoxDecoration(
                        color: c.card,
                        borderRadius: BorderRadius.circular(28),
                        border: Border.all(color: c.cardBorder, width: 0.8),
                      ),
                      child: Stack(
                        children: [
                          // Bespoke Dotted Matrix + Slanted Dumbbell Shadow Overlay Backdrop
                          Positioned.fill(
                            child: RepaintBoundary(
                              child: CustomPaint(
                                painter: _ProfileFitnessBackdropPainter(
                                  isDark: c.isDark,
                                  accent: c.accent,
                                ),
                              ),
                            ),
                          ),
                          // Floating top-right Liquid Glass Pencil Edit button
                          Positioned(
                            top: 12,
                            right: 12,
                            child: TempoGlassCircleButton(
                              size: 38,
                              tooltip: 'Edit profile',
                              onPressed: () => _editProfileDetails(profile),
                              icon: Icon(
                                CupertinoIcons.pencil,
                                size: 16,
                                color: c.textPrimary,
                              ),
                            ),
                          ),
                          // Centered Avatar + Name + Athletic Metrics
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 26, 20, 22),
                            child: SizedBox(
                              width: double.infinity,
                              child: Column(
                                children: [
                                  GestureDetector(
                                    key: _avatarHintKey,
                                    onTap: () => _changeAvatar(profile),
                                    child: Stack(
                                      clipBehavior: Clip.none,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.all(3),
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: c.accent.withValues(
                                                alpha: c.isDark ? 0.65 : 0.45,
                                              ),
                                              width: 2,
                                            ),
                                          ),
                                          child: LocalProfileAvatar(
                                            name: profile.displayName,
                                            avatarPath: profile.avatarPath,
                                            size: 84,
                                            showBorder: false,
                                            showShadow: false,
                                          ),
                                        ),
                                        Positioned(
                                          right: 0,
                                          bottom: 0,
                                          child: Container(
                                            width: 28,
                                            height: 28,
                                            decoration: BoxDecoration(
                                              color: c.accent,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: c.card,
                                                width: 2.2,
                                              ),
                                            ),
                                            child: const Icon(
                                              CupertinoIcons.camera_fill,
                                              size: 13,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 14),
                                  Text(
                                    profile.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 24,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.5,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 5,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.isDark
                                          ? Colors.white.withValues(alpha: 0.07)
                                          : Colors.black.withValues(alpha: 0.045),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text(
                                      _profileMetaLine(profile),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12.8,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // --- Single Unified Settings Card (No Section Headers) ---
                _groupedSettingsCard(
                  c: c,
                  children: [
                    _settingTile(
                      icon: Icons.palette_rounded,
                      badgeColor: const Color(0xFF7A6FF0),
                      title: 'Appearance',
                      trailingText: switch (themeProvider.themeMode) {
                        ThemeMode.system => 'System',
                        ThemeMode.dark => 'Dark',
                        ThemeMode.light => 'Light',
                      },
                      c: c,
                      onTapWithContext: (rowCtx) => pushTempoMorphRoute<void>(
                        context: context,
                        sourceContext: rowCtx,
                        sourceBorderRadius: 18,
                        builder: (_) => const AppearanceSettingsScreen(),
                      ),
                    ),
                    _switchTile(
                      c: c,
                      icon: Icons.directions_run_rounded,
                      badgeColor: const Color(0xFF34C759),
                      title: 'Live step counter',
                      value: _liveStepsEnabled,
                      onChanged: _toggleLiveSteps,
                    ),
                    _settingTile(
                      icon: Icons.backup_rounded,
                      badgeColor: c.accent,
                      title: 'Backup & restore',
                      c: c,
                      onTap: () => _openBackupSheet(profile),
                    ),
                    _settingTile(
                      icon: Icons.pin_rounded,
                      badgeColor: const Color(0xFF30D158),
                      title: 'Change 4-digit PIN',
                      c: c,
                      onTap: () => _changePin(profile),
                    ),
                    _settingTile(
                      icon: CupertinoIcons.lock_shield_fill,
                      badgeColor: const Color(0xFF34C759),
                      title: 'Lock profile',
                      c: c,
                      onTap: () => profileProvider.lockSession(),
                    ),
                    _settingTile(
                      icon: CupertinoIcons.question,
                      badgeColor: const Color(0xFF30B0C7),
                      title: 'App guide',
                      c: c,
                      onTapWithContext: (rowCtx) => pushTempoMorphRoute<void>(
                        context: context,
                        sourceContext: rowCtx,
                        sourceBorderRadius: 18,
                        builder: (_) => IntroWalkthroughScreen(
                          isReplay: true,
                          onComplete: () => Navigator.of(context).pop(),
                        ),
                      ),
                    ),
                    ValueListenableBuilder<TempoReleaseInfo?>(
                      valueListenable: AppUpdateService.availableRelease,
                      builder: (context, pendingRelease, _) {
                        final hasUpdate = pendingRelease != null;
                        return RepaintBoundary(
                          key: _aboutTempoTileKey,
                          child: _settingTile(
                            icon: CupertinoIcons.info_circle,
                            badgeColor: const Color(0xFF0A84FF),
                            title: 'About Tempo',
                            trailingWidget: hasUpdate
                                ? Container(
                                    width: 8,
                                    height: 8,
                                    margin: const EdgeInsets.only(right: 6),
                                    decoration: BoxDecoration(
                                      color: c.accent,
                                      shape: BoxShape.circle,
                                    ),
                                  )
                                : null,
                            c: c,
                            onTap: () => pushTempoMorphRoute<void>(
                              context: context,
                              sourceKey: _aboutTempoTileKey,
                              sourceBorderRadius: 18,
                              sourceColor: c.card,
                              builder: (_) => const AboutAppScreen(),
                            ),
                          ),
                        );
                      },
                    ),
                    _settingTile(
                      icon: CupertinoIcons.person_crop_circle_badge_xmark,
                      badgeColor: const Color(0xFFFF3B30),
                      title: 'Delete local profile',
                      titleColor: c.moveRed,
                      c: c,
                      onTap: () => _confirmDeleteProfile(profile),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _groupedSettingsCard({
    required AppColors c,
    required List<Widget> children,
  }) {
    final separated = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) {
        separated.add(
          Divider(
            height: 0.6,
            thickness: 0.6,
            indent: 62,
            endIndent: 16,
            color: c.divider,
          ),
        );
      }
      separated.add(children[i]);
    }

    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Material(
          type: MaterialType.transparency,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: separated,
          ),
        ),
      ),
    );
  }

  Widget _switchTile({
    required AppColors c,
    required IconData icon,
    required Color badgeColor,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10.5),
      child: Row(
        children: [
          _modernIconBadge(icon, badgeColor, c),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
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
            value: value,
            onChanged: onChanged,
          ),
        ],
      ),
    );
  }

  Widget _modernIconBadge(IconData icon, Color color, AppColors c) {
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

  Widget _settingTile({
    required IconData icon,
    required Color badgeColor,
    required String title,
    required AppColors c,
    VoidCallback? onTap,
    void Function(BuildContext rowContext)? onTapWithContext,
    Color? titleColor,
    String? trailingText,
    Widget? trailingWidget,
    bool showChevron = true,
  }) {
    final hasTap = onTap != null || onTapWithContext != null;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 13.5,
      ),
      child: Row(
        children: [
          _modernIconBadge(icon, badgeColor, c),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: titleColor ?? c.textPrimary,
                fontSize: 15.5,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          if (trailingWidget != null) trailingWidget,
          if (trailingText != null) ...[
            if (trailingWidget != null) const SizedBox(width: 4),
            Text(
              trailingText,
              style: TextStyle(
                color: c.textTertiary,
                fontSize: 14,
                fontWeight: FontWeight.w500,
              ),
            ),
          ],
          if (showChevron && hasTap) ...[
            if (trailingText != null || trailingWidget != null)
              const SizedBox(width: 6),
            Icon(
              CupertinoIcons.chevron_right,
              color: c.textTertiary,
              size: 15,
            ),
          ],
        ],
      ),
    );

    if (!hasTap) return content;

    return Builder(
      builder: (rowCtx) => InkWell(
        onTap: () {
          HapticFeedback.selectionClick();
          if (onTapWithContext != null) {
            onTapWithContext(rowCtx);
          } else {
            onTap?.call();
          }
        },
        child: content,
      ),
    );
  }
}

/// Bespoke Impeller-native backdrop for the centered Profile hero card:
/// full-bleed architectural dotted pattern behind all content, warm ambient
/// Tempo Orange glow, and a slanted physical dumbbell shadow overlay.
class _ProfileFitnessBackdropPainter extends CustomPainter {
  final bool isDark;
  final Color accent;

  const _ProfileFitnessBackdropPainter({
    required this.isDark,
    required this.accent,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // 1. Subtle ambient Tempo Orange radial warmth behind the centered avatar
    final glowPaint = Paint()
      ..shader = RadialGradient(
        center: const Alignment(0, -0.42),
        radius: 0.95,
        colors: [
          accent.withValues(alpha: isDark ? 0.20 : 0.12),
          accent.withValues(alpha: isDark ? 0.05 : 0.025),
          Colors.transparent,
        ],
        stops: const [0.0, 0.56, 1.0],
      ).createShader(rect);
    canvas.drawRect(rect, glowPaint);

    // 2. Full-card dotted pattern behind all content with soft edge feathering
    const spacing = 13.0;
    final dotBaseColor = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final maxDotAlpha = isDark ? 0.095 : 0.072;
    final dotPaint = Paint()..style = PaintingStyle.fill;
    final cx = size.width * 0.5;
    final cy = size.height * 0.5;
    final maxDist = math.sqrt(cx * cx + cy * cy);

    for (double y = 10; y < size.height - 6; y += spacing) {
      for (double x = 10; x < size.width - 6; x += spacing) {
        final dx = x - cx;
        final dy = y - cy;
        final distNorm = (math.sqrt(dx * dx + dy * dy) / maxDist).clamp(0.0, 1.0);
        // Keep dots crisp across the whole backdrop, subtly softer at far corners
        final alpha = maxDotAlpha * (1.0 - distNorm * 0.42);
        dotPaint.color = dotBaseColor.withValues(alpha: alpha);
        canvas.drawCircle(Offset(x, y), 1.05, dotPaint);
      }
    }

    // 3. Large slanted dumbbell shadow overlay sweeping behind the card content
    _paintSlantedDumbbellShadow(
      canvas: canvas,
      center: Offset(size.width * 0.80, size.height * 0.58),
      angleRad: -0.44, // ~ -25 degrees slanted overlay
      scale: (size.width / 340.0).clamp(0.85, 1.25),
      opacityScale: 1.0,
    );

    // Subtle secondary balancing dumbbell shadow echo on upper-left
    _paintSlantedDumbbellShadow(
      canvas: canvas,
      center: Offset(size.width * 0.14, size.height * 0.26),
      angleRad: -0.44,
      scale: (size.width / 340.0).clamp(0.85, 1.25) * 0.56,
      opacityScale: 0.52,
    );
  }

  void _paintSlantedDumbbellShadow({
    required Canvas canvas,
    required Offset center,
    required double angleRad,
    required double scale,
    required double opacityScale,
  }) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.rotate(angleRad);
    canvas.scale(scale);

    final dumbbellPath = Path()
      // Center knurled bar
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-64, -7.5, 128, 15),
          const Radius.circular(6),
        ),
      )
      // Left inner heavy plate
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-76, -42, 22, 84),
          const Radius.circular(8),
        ),
      )
      // Left outer bevel plate
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-96, -32, 16, 64),
          const Radius.circular(7),
        ),
      )
      // Left end cap
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(-105, -13, 7, 26),
          const Radius.circular(3.5),
        ),
      )
      // Right inner heavy plate
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(54, -42, 22, 84),
          const Radius.circular(8),
        ),
      )
      // Right outer bevel plate
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(80, -32, 16, 64),
          const Radius.circular(7),
        ),
      )
      // Right end cap
      ..addRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(98, -13, 7, 26),
          const Radius.circular(3.5),
        ),
      );

    // Soft cast shadow behind the dumbbell silhouette
    canvas.save();
    canvas.translate(4, 9);
    final castShadowPaint = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF1C1C1E))
          .withValues(alpha: (isDark ? 0.34 : 0.085) * opacityScale)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 12);
    canvas.drawPath(dumbbellPath, castShadowPaint);
    canvas.restore();

    // Translucent directional gradient shadow overlay
    final overlayBase = isDark ? Colors.white : const Color(0xFF1C1C1E);
    final overlayPaint = Paint()
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [
          overlayBase.withValues(
            alpha: (isDark ? 0.115 : 0.085) * opacityScale,
          ),
          overlayBase.withValues(
            alpha: (isDark ? 0.045 : 0.032) * opacityScale,
          ),
        ],
      ).createShader(const Rect.fromLTWH(-110, -48, 220, 96));
    canvas.drawPath(dumbbellPath, overlayPaint);

    // Faint specular rim along top edge of the slanted dumbbell overlay
    final rimPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.85
      ..color = (isDark ? Colors.white : Colors.black)
          .withValues(alpha: (isDark ? 0.09 : 0.04) * opacityScale);
    canvas.drawPath(dumbbellPath, rimPaint);

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ProfileFitnessBackdropPainter oldDelegate) =>
      oldDelegate.isDark != isDark || oldDelegate.accent != accent;
}
