import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/bitchord_segmented_slider.dart';
import '../widgets/hyperos_dropdown_menu.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_liquid_switch.dart';
import '../widgets/tempo_sliver_header.dart';

/// Streamlined Appearance settings screen with Theme selector, fitness-named
/// Graphics presets (`Lightweight` · `Hard` · `Power`), and clean single-line
/// motion & visual toggles.
class AppearanceSettingsScreen extends StatefulWidget {
  const AppearanceSettingsScreen({super.key});

  @override
  State<AppearanceSettingsScreen> createState() =>
      _AppearanceSettingsScreenState();
}

class _AppearanceSettingsScreenState extends State<AppearanceSettingsScreen> {
  final GlobalKey _animSpeedRowKey = GlobalKey();
  bool _animSpeedMenuOpen = false;

  Future<void> _openAnimationSpeedMenu() async {
    final speedService = TempoAnimationSpeedService.instance;
    HapticFeedback.selectionClick();
    setState(() => _animSpeedMenuOpen = true);
    final picked = await showHyperOsDropdownMenu<TempoAnimationSpeed>(
      context: context,
      rowKey: _animSpeedRowKey,
      selectedValue: speedService.speed,
      options: const [
        HyperOsDropdownOption(
          value: TempoAnimationSpeed.relaxed,
          label: 'Relaxed',
        ),
        HyperOsDropdownOption(
          value: TempoAnimationSpeed.balanced,
          label: 'Balanced',
        ),
        HyperOsDropdownOption(
          value: TempoAnimationSpeed.fast,
          label: 'Fast',
        ),
      ],
    );
    if (picked != null) {
      await speedService.setSpeed(picked);
    }
    if (mounted) {
      setState(() => _animSpeedMenuOpen = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final themeProvider = context.watch<ThemeProvider>();

    return Scaffold(
      backgroundColor: c.scaffold,
      body: ValueListenableBuilder<TempoAppearanceSettings>(
        valueListenable: TempoAppearanceService.instance.notifier,
        builder: (context, settings, _) {
          final svc = TempoAppearanceService.instance;
          final activePreset = settings.activeGraphicsPreset;
          final glassSubEnabled =
              settings.liquidGlass && !settings.reduceDynamicBlur;

          return CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              const TempoSliverHeader(
                title: 'Appearance',
                showBackButton: true,
              ),
              SliverPadding(
                padding: EdgeInsets.fromLTRB(
                  18,
                  6,
                  18,
                  MediaQuery.paddingOf(context).bottom + 28,
                ),
                sliver: SliverList.list(
                  children: [
                    // 1. Theme (System | Light | Dark)
                    AppleCard(
                      borderRadius: 24,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                width: 22,
                                child: Icon(
                                  Icons.contrast_rounded,
                                  color: c.iconSecondary,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Theme',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          BitChordSegmentedSlider(
                            height: 38,
                            labels: const ['System', 'Light', 'Dark'],
                            selectedIndex: switch (themeProvider.themeMode) {
                              ThemeMode.system => 0,
                              ThemeMode.light => 1,
                              ThemeMode.dark => 2,
                            },
                            trackColor: c.searchBg,
                            onChanged: (idx) {
                              const modes = <ThemeMode>[
                                ThemeMode.system,
                                ThemeMode.light,
                                ThemeMode.dark,
                              ];
                              themeProvider.setThemeMode(modes[idx]);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 2. Fitness-Named Graphics Preset (Lightweight | Hard | Power)
                    AppleCard(
                      borderRadius: 24,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              SizedBox(
                                width: 22,
                                child: Icon(
                                  Icons.tune_rounded,
                                  color: c.iconSecondary,
                                  size: 20,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Text(
                                  'Graphics',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              if (activePreset == null)
                                Text(
                                  'Custom',
                                  style: TextStyle(
                                    color: c.textTertiary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 14),
                          _graphicsPresetSelector(
                            c: c,
                            activePreset: activePreset,
                            onSelected: (preset) {
                              HapticFeedback.selectionClick();
                              svc.applyGraphicsPreset(preset);
                            },
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),

                    // 3. Clean Single-Line Feature Controls (Calm Monochrome)
                    _groupedCard(
                      c: c,
                      children: [
                        _animationSpeedRow(
                          c: c,
                          enabled: !settings.reduceAnimation,
                        ),
                        _toggleRow(
                          c: c,
                          icon: Icons.motion_photos_off_outlined,
                          title: 'Reduce animation',
                          value: settings.reduceAnimation,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setReduceAnimation(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: Icons.blur_off_rounded,
                          title: 'Reduce Dynamic Blur',
                          value: settings.reduceDynamicBlur,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setReduceDynamicBlur(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: Icons.auto_awesome_outlined,
                          title: 'Liquid Glass',
                          value: settings.liquidGlass,
                          enabled: !settings.reduceDynamicBlur,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setLiquidGlass(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: Icons.speed_rounded,
                          title: 'Better Performance for Glass',
                          value: settings.betterGlassPerformance,
                          enabled: glassSubEnabled,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setBetterGlassPerformance(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: Icons.layers_outlined,
                          title: 'Progressive Blur',
                          value: settings.progressiveBlur,
                          enabled: glassSubEnabled,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setProgressiveBlur(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: Icons.waves_rounded,
                          title: 'Dither waves',
                          value: settings.ditherWaves,
                          enabled: !settings.reduceAnimation,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setDitherWaves(v);
                          },
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _graphicsPresetSelector({
    required AppColors c,
    required TempoGraphicsPreset? activePreset,
    required ValueChanged<TempoGraphicsPreset> onSelected,
  }) {
    final thumbColor =
        c.isDark ? Colors.white.withValues(alpha: 0.14) : Colors.white;
    return Container(
      height: 38,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: c.searchBg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: TempoGraphicsPreset.values.map((preset) {
          final selected = preset == activePreset;
          return Expanded(
            child: GestureDetector(
              key: ValueKey('graphics_preset_${preset.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => onSelected(preset),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? thumbColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                  boxShadow: selected && !c.isDark
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 6,
                            offset: const Offset(0, 1.5),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  preset.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? c.textPrimary : c.textSecondary,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _animationSpeedRow({
    required AppColors c,
    required bool enabled,
  }) {
    return ValueListenableBuilder<TempoAnimationSpeed>(
      valueListenable: TempoAnimationSpeedService.instance.notifier,
      builder: (context, currentSpeed, _) {
        return Opacity(
          opacity: enabled ? 1.0 : 0.45,
          child: AnimatedContainer(
            key: _animSpeedRowKey,
            duration: const Duration(milliseconds: 180),
            curve: Curves.easeOutCubic,
            color: _animSpeedMenuOpen
                ? (c.isDark
                    ? Colors.white.withValues(alpha: 0.08)
                    : Colors.black.withValues(alpha: 0.045))
                : Colors.transparent,
            child: InkWell(
              onTap: enabled ? _openAnimationSpeedMenu : null,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                child: Row(
                  children: [
                    SizedBox(
                      width: 22,
                      child: Icon(
                        Icons.bolt_rounded,
                        color: c.iconSecondary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Animation speed',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    AnimatedOpacity(
                      opacity: _animSpeedMenuOpen ? 0.0 : 1.0,
                      duration: const Duration(milliseconds: 150),
                      curve: Curves.easeOutCubic,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            currentSpeed.label,
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Icon(
                            CupertinoIcons.chevron_up_chevron_down,
                            color: c.textTertiary,
                            size: 13.5,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _groupedCard({
    required AppColors c,
    required List<Widget> children,
  }) {
    final items = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      if (i > 0) {
        items.add(
          Divider(
            height: 0.6,
            thickness: 0.6,
            indent: 52,
            endIndent: 16,
            color: c.divider,
          ),
        );
      }
      items.add(children[i]);
    }
    return AppleCard(
      borderRadius: 24,
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(22),
        child: Material(
          type: MaterialType.transparency,
          child: Column(mainAxisSize: MainAxisSize.min, children: items),
        ),
      ),
    );
  }

  Widget _toggleRow({
    required AppColors c,
    required IconData icon,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
  }) {
    final dim = enabled ? 1.0 : 0.45;
    return InkWell(
      onTap: enabled ? () => onChanged(!value) : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6.5),
        child: Row(
          children: [
            SizedBox(
              width: 22,
              child: Icon(
                icon,
                color: c.iconSecondary.withValues(alpha: dim),
                size: 20,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                title,
                style: TextStyle(
                  color: c.textPrimary.withValues(alpha: dim),
                  fontSize: 15,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
            const SizedBox(width: 10),
            TempoLiquidSwitch(
              activeTrackColor: c.accent,
              value: value,
              onChanged: enabled ? onChanged : null,
              semanticsLabel: title,
            ),
          ],
        ),
      ),
    );
  }
}
