import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';

import '../models/local_profile.dart';
import '../services/active_profile_provider.dart';
import '../services/local_media_service.dart';
import '../theme/app_colors.dart';
import '../widgets/bitchord_segmented_slider.dart';
import '../widgets/hyperos_dropdown_menu.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/pin_pad_sheet.dart';
import '../widgets/tempo_startup_splash.dart';
import '../widgets/tempo_toast.dart';
import 'avatar_crop_screen.dart';

/// Opens the Profile Switcher modal sheet.
/// Users double-tap any profile to verify its 4-digit PIN and switch, or create a new local profile.
Future<void> showProfileSwitcherSheet(BuildContext context) {
  final c = AppColors.of(context, listen: false);
  return showTempoSheet<void>(
    context: context,
    backgroundColor: c.card,
    borderRadius: 28,
    showDragHandle: true,
    builder: (ctx) => const _ProfileSwitcherSheet(),
  );
}

/// Full-screen Liquid Glass Profile Gate shown on first launch or when switching users.
class ProfileGateScreen extends StatefulWidget {
  const ProfileGateScreen({super.key});

  @override
  State<ProfileGateScreen> createState() => _ProfileGateScreenState();
}

class _ProfileGateScreenState extends State<ProfileGateScreen> {
  String? _hintProfileName;

  void _showDoubleTapHint(String name) {
    HapticFeedback.selectionClick();
    setState(() => _hintProfileName = name);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted && _hintProfileName == name) {
        setState(() => _hintProfileName = null);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final profileProvider = context.watch<ActiveProfileProvider>();
    final profiles = profileProvider.profiles;

    return Scaffold(
      backgroundColor: c.scaffold,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              const Center(
                child: TempoDualRingLogo(size: 36, glowIntensity: 0.0),
              ),
              const SizedBox(height: 18),
              Text(
                profiles.isEmpty ? 'Welcome to Tempo' : 'Choose Your Profile',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 30,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.8,
                ),
              ),
              const SizedBox(height: 8),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: Text(
                  profiles.isEmpty
                      ? 'Private, on-device fitness tracking stored locally on your phone.'
                      : (_hintProfileName != null
                          ? 'Double-tap $_hintProfileName to sign in'
                          : 'Double-tap a profile to continue'),
                  key: ValueKey(_hintProfileName ?? 'default'),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: _hintProfileName != null
                        ? c.textPrimary
                        : c.textSecondary,
                    fontSize: 14.5,
                    fontWeight: _hintProfileName != null
                        ? FontWeight.w600
                        : FontWeight.w500,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 30),
              Expanded(
                child: profiles.isEmpty
                    ? Center(
                        child: Text(
                          'Create separate local profiles anytime.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 14,
                          ),
                        ),
                      )
                    : GridView.builder(
                        physics: const BouncingScrollPhysics(),
                        padding: EdgeInsets.only(
                          bottom: MediaQuery.paddingOf(context).bottom + 24,
                        ),
                        gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          mainAxisSpacing: 14,
                          crossAxisSpacing: 14,
                          mainAxisExtent: 176.0 +
                              (MediaQuery.textScalerOf(context)
                                          .scale(1.0)
                                          .clamp(1.0, 1.5) -
                                      1.0) *
                                  75.0,
                        ),
                        itemCount: profiles.length + 1,
                        itemBuilder: (ctx, idx) {
                          if (idx == profiles.length) {
                            return _AddProfileTileCard(
                              onTap: () => showCreateProfileModal(context),
                            );
                          }

                          final profile = profiles[idx];
                          return _ProfileTileCard(
                            profile: profile,
                            onSingleTap: () =>
                                _showDoubleTapHint(profile.displayName),
                            onDoubleTapSwitch: () =>
                                _unlockProfile(context, profile),
                          );
                        },
                      ),
              ),
              if (profiles.isEmpty) ...[
                const SizedBox(height: 16),
                TempoBouncyButton(
                  height: 54,
                  onPressed: () => showCreateProfileModal(context),
                  child: const Text('Create First Profile'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _unlockProfile(
    BuildContext context,
    LocalProfile profile,
  ) async {
    final provider = context.read<ActiveProfileProvider>();
    await showApplePinPadSheet(
      context: context,
      title: profile.displayName,
      subtitle: 'Enter passcode',
      onVerify: (pin) => provider.switchProfileWithPin(profile.id, pin),
    );
  }
}

class _AddProfileTileCard extends StatelessWidget {
  final VoidCallback onTap;

  const _AddProfileTileCard({required this.onTap});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      onTap: () {
        HapticFeedback.selectionClick();
        onTap();
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              color: c.searchBg,
              shape: BoxShape.circle,
            ),
            child: Icon(
              Icons.add_rounded,
              color: c.textPrimary,
              size: 32,
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Add Profile',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 16,
              fontWeight: FontWeight.w600,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileSwitcherSheet extends StatelessWidget {
  const _ProfileSwitcherSheet();

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final provider = context.watch<ActiveProfileProvider>();
    final profiles = provider.profiles;
    final activeId = provider.activeProfileId;

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.76,
      ),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          MediaQuery.paddingOf(context).bottom + 20,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Switch Profile',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.4,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Double-tap a profile to switch',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () async {
                    Navigator.of(context).pop();
                    await showCreateProfileModal(context);
                  },
                  child: Container(
                    height: 36,
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    decoration: BoxDecoration(
                      color: c.searchBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.add_rounded,
                          size: 16,
                          color: c.textPrimary,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          'New',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Flexible(
              child: Container(
                decoration: BoxDecoration(
                  color: c.searchBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                clipBehavior: Clip.antiAlias,
                child: ListView.separated(
                  padding: EdgeInsets.zero,
                  shrinkWrap: true,
                  itemCount: profiles.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 0.6,
                    thickness: 0.6,
                    indent: 76,
                    endIndent: 14,
                    color: c.divider,
                  ),
                  itemBuilder: (ctx, i) {
                    final profile = profiles[i];
                    final isCurrent = profile.id == activeId;
                    return _ProfileRowCard(
                      profile: profile,
                      isActive: isCurrent,
                      onDoubleTapSwitch: () async {
                        if (isCurrent) {
                          Navigator.of(context).pop();
                          return;
                        }
                        final pin = await showApplePinPadSheet(
                          context: context,
                          title: 'Switch to ${profile.displayName}',
                          subtitle: 'Enter passcode',
                          onVerify: (enteredPin) =>
                              provider.switchProfileWithPin(
                            profile.id,
                            enteredPin,
                          ),
                        );
                        if (pin != null && context.mounted) {
                          Navigator.of(context).pop();
                        }
                      },
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileTileCard extends StatelessWidget {
  final LocalProfile profile;
  final VoidCallback onSingleTap;
  final VoidCallback onDoubleTapSwitch;

  const _ProfileTileCard({
    required this.profile,
    required this.onSingleTap,
    required this.onDoubleTapSwitch,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      onTap: onSingleTap,
      onDoubleTap: () {
        HapticFeedback.mediumImpact();
        onDoubleTapSwitch();
      },
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          LocalProfileAvatar(
            name: profile.displayName,
            avatarPath: profile.avatarPath,
            size: 84,
            showBorder: false,
            showShadow: false,
          ),
          const SizedBox(height: 15),
          Text(
            profile.displayName,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 17,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.25,
            ),
          ),
        ],
      ),
    );
  }
}

class _ProfileRowCard extends StatefulWidget {
  final LocalProfile profile;
  final bool isActive;
  final VoidCallback onDoubleTapSwitch;

  const _ProfileRowCard({
    required this.profile,
    required this.isActive,
    required this.onDoubleTapSwitch,
  });

  @override
  State<_ProfileRowCard> createState() => _ProfileRowCardState();
}

class _ProfileRowCardState extends State<_ProfileRowCard> {
  bool _showDoubleTapPrompt = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        if (widget.isActive) return;
        HapticFeedback.selectionClick();
        setState(() => _showDoubleTapPrompt = true);
        Future.delayed(const Duration(seconds: 2), () {
          if (mounted) setState(() => _showDoubleTapPrompt = false);
        });
      },
      onDoubleTap: () {
        HapticFeedback.mediumImpact();
        widget.onDoubleTapSwitch();
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            LocalProfileAvatar(
              name: widget.profile.displayName,
              avatarPath: widget.profile.avatarPath,
              size: 48,
              showBorder: false,
              showShadow: false,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    widget.profile.displayName,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (!widget.isActive && _showDoubleTapPrompt) ...[
                    const SizedBox(height: 2),
                    Text(
                      'Double-tap to switch',
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            if (widget.isActive)
              Text(
                'Active',
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Modal to create a brand-new local profile with Name, optional Avatar, Body stats,
/// Fitness Goal (HyperOS dropdown), Gender (`BitChordSegmentedSlider`), and 4-digit PIN.
Future<void> showCreateProfileModal(BuildContext context) {
  final c = AppColors.of(context, listen: false);
  return showTempoSheet<void>(
    context: context,
    backgroundColor: c.card,
    borderRadius: 28,
    showDragHandle: true,
    builder: (ctx) => const _CreateProfileSheet(),
  );
}

class _CreateProfileSheet extends StatefulWidget {
  const _CreateProfileSheet();

  @override
  State<_CreateProfileSheet> createState() => _CreateProfileSheetState();
}

class _CreateProfileSheetState extends State<_CreateProfileSheet> {
  final _nameCtrl = TextEditingController();
  final _heightCtrl = TextEditingController(text: '170');
  final _weightCtrl = TextEditingController(text: '68');
  final _ageCtrl = TextEditingController(text: '24');
  final GlobalKey _goalRowKey = GlobalKey();

  String _gender = 'Male';
  String _goal = 'general_fitness';
  String _pickedImagePath = '';
  bool _goalMenuOpen = false;
  bool _saving = false;

  static const _genderLabels = ['Male', 'Female', 'Other'];
  static const _genderValues = ['Male', 'Female', 'Prefer not to say'];

  static const _goals = <MapEntry<String, String>>[
    MapEntry('general_fitness', 'General Health & Wellness'),
    MapEntry('weight_loss', 'Weight Loss'),
    MapEntry('strength_power', 'Strength & Power'),
    MapEntry('cardio', 'Cardio Fitness'),
    MapEntry('muscular_endurance', 'Muscular Endurance'),
  ];

  String get _goalLabel => _goals
      .firstWhere((e) => e.key == _goal, orElse: () => _goals.first)
      .value;

  @override
  void dispose() {
    _nameCtrl.dispose();
    _heightCtrl.dispose();
    _weightCtrl.dispose();
    _ageCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final picker = ImagePicker();
    final xfile = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 92,
      maxWidth: 1600,
    );
    if (xfile == null || !mounted) return;
    final croppedBytes = await Navigator.of(context).push<Uint8List?>(
      MaterialPageRoute(
        builder: (_) => AvatarCropScreen(imagePath: xfile.path),
      ),
    );
    if (croppedBytes == null || !mounted) return;
    final tempPath = await LocalMediaService.saveTempAvatarBytes(croppedBytes);
    if (tempPath.isNotEmpty && mounted) {
      setState(() => _pickedImagePath = tempPath);
    }
  }

  Future<void> _openGoalMenu() async {
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() => _goalMenuOpen = true);
    final picked = await showHyperOsDropdownMenu<String>(
      context: context,
      rowKey: _goalRowKey,
      selectedValue: _goal,
      options: _goals
          .map((e) => HyperOsDropdownOption(value: e.key, label: e.value))
          .toList(),
    );
    if (mounted) {
      setState(() {
        if (picked != null) _goal = picked;
        _goalMenuOpen = false;
      });
    }
  }

  Future<void> _continueToPin() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      showTempoToast(context, 'Please enter a profile name', isError: true);
      return;
    }

    final pin1 = await showApplePinPadSheet(
      context: context,
      title: 'Create 4-Digit PIN',
      subtitle: 'Protects $name\'s local profile',
    );
    if (pin1 == null || !mounted) return;

    final pin2 = await showApplePinPadSheet(
      context: context,
      title: 'Confirm 4-Digit PIN',
      subtitle: 'Re-enter your 4-digit PIN',
      onVerify: (entered) async => entered == pin1,
    );
    if (pin2 == null || !mounted) return;

    setState(() => _saving = true);
    try {
      final provider = context.read<ActiveProfileProvider>();
      final created = await provider.createProfile(
        displayName: name,
        pin: pin1,
        gender: _gender,
        age: int.tryParse(_ageCtrl.text.trim()) ?? 0,
        heightCm: double.tryParse(_heightCtrl.text.trim()) ?? 170.0,
        weightKg: double.tryParse(_weightCtrl.text.trim()) ?? 68.0,
        fitnessGoal: _goal,
      );

      if (_pickedImagePath.isNotEmpty) {
        final localPath = await LocalMediaService.saveProfileAvatar(
          profileId: created.id,
          sourcePath: _pickedImagePath,
        );
        await provider.updateActiveProfile(avatarPath: localPath);
      }

      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        showTempoToast(context, 'Could not create profile: $e', isError: true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final genderIdx = _genderValues.indexOf(_gender).clamp(0, 2);

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.88,
        ),
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            4,
            20,
            (bottomInset > 0 ? 12.0 : safeBottom) + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'New Profile',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                ),
              ),
              const SizedBox(height: 16),

              // Scrollable Form Body
              Flexible(
                child: SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: GestureDetector(
                          onTap: _pickAvatar,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              LocalProfileAvatar(
                                name: _nameCtrl.text.isEmpty
                                    ? 'Tempo'
                                    : _nameCtrl.text,
                                avatarPath: _pickedImagePath,
                                size: 76,
                                showBorder: false,
                                showShadow: false,
                              ),
                              Positioned(
                                right: -2,
                                bottom: -2,
                                child: Container(
                                  width: 26,
                                  height: 26,
                                  decoration: BoxDecoration(
                                    color: c.searchBg,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Icon(
                                    Icons.photo_camera_rounded,
                                    size: 13,
                                    color: c.textPrimary,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 18),

                      // Name & Body Metrics
                      _sectionLabel('PROFILE DETAILS', c),
                      _cleanInput(
                        controller: _nameCtrl,
                        hintText: 'Your name',
                        onChanged: (_) => setState(() {}),
                        c: c,
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _fieldLabel('Height (cm)', c),
                                const SizedBox(height: 6),
                                _cleanInput(
                                  controller: _heightCtrl,
                                  keyboardType: TextInputType.number,
                                  tabular: true,
                                  c: c,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _fieldLabel('Weight (kg)', c),
                                const SizedBox(height: 6),
                                _cleanInput(
                                  controller: _weightCtrl,
                                  keyboardType:
                                      const TextInputType.numberWithOptions(
                                    decimal: true,
                                  ),
                                  tabular: true,
                                  c: c,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _fieldLabel('Age', c),
                                const SizedBox(height: 6),
                                _cleanInput(
                                  controller: _ageCtrl,
                                  keyboardType: TextInputType.number,
                                  tabular: true,
                                  c: c,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // Fitness Goal
                      _sectionLabel('FITNESS GOAL', c),
                      GestureDetector(
                        key: _goalRowKey,
                        behavior: HitTestBehavior.opaque,
                        onTap: _openGoalMenu,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 14,
                          ),
                          decoration: BoxDecoration(
                            color: c.searchBg,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: AnimatedOpacity(
                                  opacity: _goalMenuOpen ? 0.0 : 1.0,
                                  duration: const Duration(milliseconds: 140),
                                  child: Text(
                                    _goalLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                CupertinoIcons.chevron_up_chevron_down,
                                size: 14,
                                color: c.textTertiary,
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Gender
                      _sectionLabel('GENDER', c),
                      BitChordSegmentedSlider(
                        height: 40,
                        trackColor: c.searchBg,
                        labels: _genderLabels,
                        selectedIndex: genderIdx,
                        onChanged: (idx) {
                          setState(() => _gender = _genderValues[idx]);
                        },
                      ),
                      const SizedBox(height: 18),
                    ],
                  ),
                ),
              ),

              const SizedBox(height: 6),
              TempoBouncyButton(
                height: 52,
                onPressed: _saving ? null : _continueToPin,
                child: _saving
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('Set 4-Digit PIN & Create'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String text, AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(left: 6, bottom: 7),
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

  Widget _fieldLabel(String text, AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(left: 2),
      child: Text(
        text,
        style: TextStyle(
          color: c.textSecondary,
          fontSize: 12,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  Widget _cleanInput({
    required TextEditingController controller,
    required AppColors c,
    String? hintText,
    TextInputType? keyboardType,
    bool tabular = false,
    ValueChanged<String>? onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 2),
      decoration: BoxDecoration(
        color: c.searchBg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: TextField(
        controller: controller,
        keyboardType: keyboardType,
        onChanged: onChanged,
        style: TextStyle(
          color: c.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w600,
          fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
        ),
        decoration: InputDecoration(
          hintText: hintText,
          hintStyle: TextStyle(color: c.textHint),
          isDense: true,
          filled: false,
          fillColor: Colors.transparent,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          contentPadding: const EdgeInsets.symmetric(vertical: 11),
        ),
      ),
    );
  }
}
