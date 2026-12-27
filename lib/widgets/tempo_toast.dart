import 'dart:async';
import 'dart:ui';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../theme/app_colors.dart';

OverlayEntry? _activeTempoToast;
Timer? _activeTempoToastTimer;

/// Displays a sleek frosted floating top pill toast below the status bar so
/// feedback never collides with Tempo's floating Liquid Glass navigation bar.
void showTempoToast(
  BuildContext context,
  String message, {
  bool isError = false,
  IconData? icon,
  bool showIcon = true,
  Duration duration = const Duration(milliseconds: 2400),
}) {
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  _activeTempoToastTimer?.cancel();
  _activeTempoToast?.remove();
  _activeTempoToast = null;

  HapticFeedback.selectionClick();
  final c = AppColors.of(context, listen: false);

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) => _TempoToastOverlay(
      message: message,
      isError: isError,
      icon: icon,
      showIcon: showIcon,
      colors: c,
      duration: duration,
      onDismissed: () {
        if (_activeTempoToast == entry) {
          _activeTempoToast = null;
        }
        entry.remove();
      },
    ),
  );

  _activeTempoToast = entry;
  overlay.insert(entry);
}

class _TempoToastOverlay extends StatefulWidget {
  final String message;
  final bool isError;
  final IconData? icon;
  final bool showIcon;
  final AppColors colors;
  final Duration duration;
  final VoidCallback onDismissed;

  const _TempoToastOverlay({
    required this.message,
    required this.isError,
    required this.icon,
    required this.showIcon,
    required this.colors,
    required this.duration,
    required this.onDismissed,
  });

  @override
  State<_TempoToastOverlay> createState() => _TempoToastOverlayState();
}

class _TempoToastOverlayState extends State<_TempoToastOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  late final Animation<double> _opacity;
  late final Animation<Offset> _slide;
  Timer? _dismissTimer;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 280),
      ),
      reverseDuration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 200),
      ),
    );
    _opacity = CurvedAnimation(parent: _ctrl, curve: Curves.easeOut);
    _slide = Tween<Offset>(
      begin: const Offset(0, -0.8),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOutCubic));

    _ctrl.forward();
    _dismissTimer = Timer(widget.duration, () {
      if (!mounted) return;
      _ctrl.reverse().whenComplete(() {
        if (mounted) widget.onDismissed();
      });
    });
    _activeTempoToastTimer = _dismissTimer;
  }

  @override
  void dispose() {
    _dismissTimer?.cancel();
    if (_activeTempoToastTimer == _dismissTimer) {
      _activeTempoToastTimer = null;
    }
    _ctrl.dispose();
    super.dispose();
  }

  (IconData, Color) _resolveContextualBadge(AppColors c) {
    if (widget.icon != null) {
      return (widget.icon!, widget.isError ? c.moveRed : c.accent);
    }
    if (widget.isError) {
      return (CupertinoIcons.xmark_circle_fill, c.moveRed);
    }

    final lower = widget.message.toLowerCase();
    const disabledOrOffTokens = <String>[
      'paused',
      'disabled',
      'turned off',
      ' off',
      'stopped',
      'removed',
      'deleted',
      'cleared',
      'cancelled',
      'canceled',
      'ended early',
      'reset',
      'hidden',
    ];
    for (final token in disabledOrOffTokens) {
      if (lower.contains(token)) {
        final isDestructive = lower.contains('deleted') ||
            lower.contains('removed') ||
            lower.contains('ended early');
        return (
          CupertinoIcons.xmark_circle_fill,
          isDestructive ? c.moveRed : c.textSecondary,
        );
      }
    }

    const infoOrGuidanceTokens = <String>[
      'start ',
      'keep going',
      'wait ',
      'permission',
      'please ',
      'select ',
      'already ',
      'could not',
      'unable ',
      'no ',
    ];
    for (final token in infoOrGuidanceTokens) {
      if (lower.contains(token)) {
        return (CupertinoIcons.info_circle_fill, c.accent);
      }
    }

    return (CupertinoIcons.checkmark_circle_fill, c.accent);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.colors;
    final topPad = MediaQuery.paddingOf(context).top;
    final (iconData, badgeColor) = _resolveContextualBadge(c);
    final appearance = TempoAppearanceService.instance.value;
    final allowBlur = appearance.allowDynamicBlur;
    final reduceMotion =
        appearance.reduceAnimation || MediaQuery.disableAnimationsOf(context);

    return Positioned(
      top: topPad + 10,
      left: 20,
      right: 20,
      child: IgnorePointer(
        child: Center(
          child: AnimatedBuilder(
            animation: _ctrl,
            builder: (context, child) {
              final t = reduceMotion ? 1.0 : _opacity.value;
              final sigma = allowBlur ? (20.0 * t).clamp(0.1, 20.0) : 0.0;
              final pillContent = Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  color: (c.isDark
                          ? const Color(0xFF242428)
                          : Colors.white)
                      .withValues(alpha: (c.isDark ? 0.92 : 0.94) * t),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: (c.isDark ? Colors.white : Colors.black).withValues(
                      alpha: (c.isDark ? 0.12 : 0.07) * t,
                    ),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: (c.isDark ? 0.42 : 0.12) * t,
                      ),
                      blurRadius: 20,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Opacity(
                  opacity: t.clamp(0.0, 1.0),
                  child: child,
                ),
              );

              final surface = ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: allowBlur && t > 0.02
                    ? BackdropFilter(
                        filter: ImageFilter.blur(
                          sigmaX: sigma,
                          sigmaY: sigma,
                          tileMode: TileMode.clamp,
                        ),
                        child: pillContent,
                      )
                    : pillContent,
              );

              final widgetTree = Material(
                type: MaterialType.transparency,
                child: surface,
              );
              return reduceMotion
                  ? widgetTree
                  : SlideTransition(position: _slide, child: widgetTree);
            },
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (widget.showIcon) ...[
                  Icon(iconData, size: 18, color: badgeColor),
                  const SizedBox(width: 9),
                ],
                Flexible(
                  child: Text(
                    widget.message,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.1,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
