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
import '../widgets/tempo_liquid_switch.dart';
import '../widgets/tempo_minimal_primitives.dart';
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
              Padding(
                padding: const EdgeInsets.only(left: 4),
                child: Text(
                  'Profile photo',
                  style: TextStyle(
                    color: mc.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                decoration: BoxDecoration(
                  color: mc.searchBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => Navigator.of(ctx).pop(ImageSource.gallery),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 15,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.photo_library_outlined,
                                size: 20,
                                color: mc.textPrimary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Choose from gallery',
                                  style: TextStyle(
                                    color: mc.textPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: mc.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Divider(
                      height: 1,
                      thickness: 0.7,
                      indent: 48,
                      color: mc.divider,
                    ),
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => Navigator.of(ctx).pop(ImageSource.camera),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 15,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.photo_camera_outlined,
                                size: 20,
                                color: mc.textPrimary,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Text(
                                  'Take photo',
                                  style: TextStyle(
                                    color: mc.textPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 18,
                                color: mc.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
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
                Text(
                  'Edit Profile',
                  style: TextStyle(
                    color: mc.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.35,
                  ),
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
                      icon: Icons.local_fire_department_outlined,
                    ),
                    _sheetInputRow(
                      label: 'Activity',
                      unit: 'min',
                      ctrl: minGoalCtrl,
                      c: mc,
                      icon: Icons.schedule_rounded,
                    ),
                    _sheetInputRow(
                      label: 'Steps',
                      ctrl: stepsGoalCtrl,
                      c: mc,
                      icon: Icons.directions_run_rounded,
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
      ),
      child: Column(mainAxisSize: MainAxisSize.min, children: items),
    );
  }

  Widget _sheetInputRow({
    required String label,
    required TextEditingController ctrl,
    required AppColors c,
    required IconData icon,
    String? unit,
    bool numeric = true,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Icon(icon, color: c.iconSecondary, size: 19),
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
                  Text(
                    'Backup & Restore',
                    style: TextStyle(
                      color: mc.textPrimary,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.35,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Save or restore a local copy of your workouts and progress.',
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
                                    child: Text(
                                      friendlyDate,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: mc.textPrimary,
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures(),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  GestureDetector(
                                    onTap: busy
                                        ? null
                                        : () async {
                                            final ok = await showTempoSheet<bool>(
                                              context: ctx,
                                              backgroundColor: mc.card,
                                              borderRadius: 28,
                                              showDragHandle: true,
                                              builder: (confirmCtx) {
                                                final cc =
                                                    AppColors.of(confirmCtx);
                                                final safeB =
                                                    MediaQuery.paddingOf(
                                                      confirmCtx,
                                                    ).bottom;
                                                return Padding(
                                                  padding: EdgeInsets.fromLTRB(
                                                    20,
                                                    8,
                                                    20,
                                                    safeB + 20,
                                                  ),
                                                  child: Column(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .stretch,
                                                    children: [
                                                      Text(
                                                        'Restore backup?',
                                                        style: TextStyle(
                                                          color: cc.textPrimary,
                                                          fontSize: 18,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          letterSpacing: -0.3,
                                                        ),
                                                      ),
                                                      const SizedBox(height: 6),
                                                      Text(
                                                        'This replaces your current local profile data with the selected backup.',
                                                        style: TextStyle(
                                                          color:
                                                              cc.textSecondary,
                                                          fontSize: 13.5,
                                                          height: 1.4,
                                                        ),
                                                      ),
                                                      const SizedBox(
                                                        height: 18,
                                                      ),
                                                      Row(
                                                        children: [
                                                          Expanded(
                                                            child:
                                                                TempoLiquidButton(
                                                              primary: false,
                                                              height: 46,
                                                              borderRadius: 999,
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                    confirmCtx,
                                                                  ).pop(false),
                                                              child: Text(
                                                                'Cancel',
                                                                style:
                                                                    TextStyle(
                                                                  color: cc
                                                                      .textPrimary,
                                                                  fontSize: 15,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                ),
                                                              ),
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 10,
                                                          ),
                                                          Expanded(
                                                            child:
                                                                TempoBouncyButton(
                                                              height: 46,
                                                              onPressed: () =>
                                                                  Navigator.of(
                                                                    confirmCtx,
                                                                  ).pop(true),
                                                              child: const Text(
                                                                'Restore',
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                );
                                              },
                                            );
                                            if (ok != true || !ctx.mounted) {
                                              return;
                                            }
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
      parts.add('${profile.heightCm.toStringAsFixed(0)} cm');
    }
    if (profile.weightKg > 0) {
      parts.add(
        WeightUnitHelper.format(
          profile.weightKg,
          _weightUnit,
          decimals: 1,
          includeSpace: true,
        ),
      );
    }
    if (profile.age > 0) {
      parts.add('${profile.age}');
    } else if (profile.bmi > 0) {
      parts.add('BMI ${profile.bmi.toStringAsFixed(1)}');
    }
    return parts.isEmpty ? 'Tap to add details' : parts.join(' · ');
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

    final stepsFormatted =
        NumberFormat.decimalPattern().format(profile.dailyStepsGoal);

    return Scaffold(
      backgroundColor: c.scaffold,
      body: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          TempoSliverHeader(
            title: 'Profile',
            actions: [
              TempoHeaderAction(
                tooltip: 'Edit profile',
                icon: Icon(
                  Icons.edit_rounded,
                  size: 19,
                  color: c.textPrimary,
                ),
                onPressed: () => _editProfileDetails(profile),
              ),
            ],
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(
              16,
              4,
              16,
              MediaQuery.paddingOf(context).bottom + 114,
            ),
            sliver: SliverList.list(
              children: [
                // 1. Minimal Architectural Identity & Daily Goals Card
                AppleCard(
                  key: _identityHintKey,
                  borderRadius: 24,
                  padding: EdgeInsets.zero,
                  onTap: () => _editProfileDetails(profile),
                  onDoubleTap: () {
                    HapticFeedback.mediumImpact();
                    widget.onOpenProfileSwitcher?.call();
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 18, 16, 16),
                        child: Row(
                          children: [
                            GestureDetector(
                              key: _avatarHintKey,
                              onTap: () => _changeAvatar(profile),
                              child: Stack(
                                clipBehavior: Clip.none,
                                children: [
                                  LocalProfileAvatar(
                                    name: profile.displayName,
                                    avatarPath: profile.avatarPath,
                                    size: 64,
                                    showBorder: false,
                                    showShadow: false,
                                  ),
                                  Positioned(
                                    right: -1,
                                    bottom: -1,
                                    child: Container(
                                      width: 22,
                                      height: 22,
                                      decoration: BoxDecoration(
                                        color: c.searchBg,
                                        shape: BoxShape.circle,
                                      ),
                                      child: Icon(
                                        Icons.photo_camera_rounded,
                                        size: 11.5,
                                        color: c.textPrimary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    profile.displayName,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 22,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: -0.5,
                                      height: 1.15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    _profileMetaLine(profile),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13.5,
                                      fontWeight: FontWeight.w500,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
                        child: TempoHairlineStatGrid(
                          showTopHairline: true,
                          showBottomHairline: false,
                          cellPadding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 12,
                          ),
                          cells: [
                            TempoStatCell(
                              label: 'Calories',
                              value: '${profile.dailyCaloriesGoal}',
                              unit: 'kcal',
                            ),
                            TempoStatCell(
                              label: 'Steps',
                              value: stepsFormatted,
                            ),
                            TempoStatCell(
                              label: 'Activity',
                              value: '${profile.dailyMinutesGoal}',
                              unit: 'min',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 2. Preferences & App Card (Calm Monochrome Minimalism)
                _groupedSettingsCard(
                  c: c,
                  children: [
                    _settingTile(
                      icon: Icons.palette_outlined,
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
                      title: 'Live step counter',
                      value: _liveStepsEnabled,
                      onChanged: _toggleLiveSteps,
                    ),
                    _settingTile(
                      icon: Icons.backup_outlined,
                      title: 'Backup & restore',
                      c: c,
                      onTap: () => _openBackupSheet(profile),
                    ),
                    _settingTile(
                      icon: Icons.help_outline_rounded,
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
                            icon: Icons.info_outline_rounded,
                            title: 'About Tempo',
                            trailingWidget: hasUpdate
                                ? Container(
                                    width: 7.5,
                                    height: 7.5,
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
                  ],
                ),
                const SizedBox(height: 12),

                // 3. Security & Local Profile Card
                _groupedSettingsCard(
                  c: c,
                  children: [
                    _settingTile(
                      icon: Icons.pin_outlined,
                      title: 'Change 4-digit PIN',
                      c: c,
                      onTap: () => _changePin(profile),
                    ),
                    _settingTile(
                      icon: Icons.lock_outline_rounded,
                      title: 'Lock profile',
                      c: c,
                      onTap: () => profileProvider.lockSession(),
                    ),
                    _settingTile(
                      icon: Icons.delete_outline_rounded,
                      iconColor: c.moveRed,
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
            indent: 52,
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
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Icon(icon, color: c.iconSecondary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.1,
              ),
            ),
          ),
          const SizedBox(width: 10),
          TempoLiquidSwitch(
            activeTrackColor: c.accent,
            value: value,
            onChanged: onChanged,
            semanticsLabel: title,
          ),
        ],
      ),
    );
  }

  Widget _settingTile({
    required IconData icon,
    required String title,
    required AppColors c,
    VoidCallback? onTap,
    void Function(BuildContext rowContext)? onTapWithContext,
    Color? iconColor,
    Color? titleColor,
    String? trailingText,
    Widget? trailingWidget,
    bool showChevron = true,
  }) {
    final hasTap = onTap != null || onTapWithContext != null;
    final content = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: 16,
        vertical: 14.5,
      ),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            child: Icon(icon, color: iconColor ?? c.iconSecondary, size: 20),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                color: titleColor ?? c.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w500,
                letterSpacing: -0.1,
              ),
            ),
          ),
          if (trailingWidget != null) trailingWidget,
          if (trailingText != null) ...[
            if (trailingWidget != null) const SizedBox(width: 4),
            Text(
              trailingText,
              style: TextStyle(
                color: c.textSecondary,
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
              size: 14,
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
