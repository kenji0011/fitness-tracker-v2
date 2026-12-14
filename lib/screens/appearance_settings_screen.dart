import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:jiggicons/jiggicons.dart';
import 'package:provider/provider.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';
import '../theme/theme_provider.dart';
import '../widgets/bitchord_segmented_slider.dart';
import '../widgets/hyperos_dropdown_menu.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_jigg_icon.dart';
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
  final JiggIconController _animSpeedJiggController = JiggIconController();
  bool _animSpeedMenuOpen = false;

  @override
  void dispose() {
    _animSpeedJiggController.dispose();
    super.dispose();
  }

  Future<void> _openAnimationSpeedMenu() async {
    final speedService = TempoAnimationSpeedService.instance;
    HapticFeedback.selectionClick();
    _animSpeedJiggController.play();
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
                padding: const EdgeInsets.fromLTRB(18, 6, 18, 48),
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
                              _badge(
                                CupertinoIcons.circle_lefthalf_fill,
                                const Color(0xFF7A6FF0),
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
                              _badge(
                                CupertinoIcons.gauge,
                                c.accent,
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
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 9,
                                    vertical: 3.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: c.searchBg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    'Custom',
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                    ),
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

                    // 3. Clean Single-Line Feature Controls (Zero Subheadings)
                    _groupedCard(
                      c: c,
                      children: [
                        _animationSpeedRow(
                          c: c,
                          enabled: !settings.reduceAnimation,
                        ),
                        _toggleRow(
                          c: c,
                          icon: CupertinoIcons.bolt_slash_fill,
                          badgeColor: const Color(0xFFFF9F0A),
                          title: 'Reduce animation',
                          value: settings.reduceAnimation,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setReduceAnimation(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: CupertinoIcons.drop_triangle,
                          badgeColor: const Color(0xFF56B7FF),
                          title: 'Reduce Dynamic Blur',
                          value: settings.reduceDynamicBlur,
                          onChanged: (v) {
                            HapticFeedback.selectionClick();
                            svc.setReduceDynamicBlur(v);
                          },
                        ),
                        _toggleRow(
                          c: c,
                          icon: CupertinoIcons.sparkles,
                          badgeColor: c.accent,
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
                          icon: CupertinoIcons.speedometer,
                          badgeColor: const Color(0xFF34C759),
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
                          icon: CupertinoIcons.layers_alt_fill,
                          badgeColor: const Color(0xFF6B63F6),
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
                          icon: CupertinoIcons.wand_stars,
                          badgeColor: const Color(0xFF28D7FF),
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
    return Container(
      height: 40,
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
                  color: selected ? c.accent : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  preset.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: selected ? Colors.white : c.textSecondary,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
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
                  vertical: 13,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: c.accent,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: TempoJiggIcon(
                          'flash',
                          variant: JiggIconVariant.solid,
                          color: Colors.white,
                          size: 16,
                          controller: _animSpeedJiggController,
                          trigger: JiggIconTrigger.none,
                          fallbackIcon: CupertinoIcons.speedometer,
                        ),
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        'Animation speed',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15.5,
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
                              fontSize: 14.5,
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

  Widget _badge(IconData icon, Color color) {
    return Container(
      width: 32,
      height: 32,
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      child: Icon(icon, color: Colors.white, size: 16),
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
            indent: 62,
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
    required Color badgeColor,
    required String title,
    required bool value,
    required ValueChanged<bool> onChanged,
    bool enabled = true,
  }) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: InkWell(
        onTap: enabled ? () => onChanged(!value) : null,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10.5),
          child: Row(
            children: [
              _badge(icon, badgeColor),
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
                onChanged: enabled ? onChanged : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
