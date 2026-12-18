import 'package:flutter/material.dart';

import '../theme/app_colors.dart';

/// Crisp rounded-square food thumbnail with bounded Android decode resolution
/// (`cacheWidth`/`cacheHeight`) and a calm category-tinted fallback for custom
/// meals or missing assets.
class TempoFoodThumbnail extends StatelessWidget {
  final String? assetPath;
  final String? category;
  final double size;
  final double borderRadius;

  const TempoFoodThumbnail({
    super.key,
    this.assetPath,
    this.category,
    this.size = 52,
    this.borderRadius = 14,
  });

  ({Color tint, IconData icon}) _fallbackStyle(AppColors c) {
    return switch (category) {
      'Protein' => (tint: const Color(0xFFFF6A24), icon: Icons.set_meal_rounded),
      'Carbs' => (tint: const Color(0xFFFF9500), icon: Icons.bakery_dining_rounded),
      'Fruits & Veg' => (tint: const Color(0xFF34C759), icon: Icons.eco_rounded),
      'Snacks' => (tint: const Color(0xFF32ADE6), icon: Icons.local_cafe_rounded),
      'Filipino' => (tint: const Color(0xFFF36432), icon: Icons.ramen_dining_rounded),
      _ => (tint: c.accent, icon: Icons.restaurant_rounded),
    };
  }

  Widget _buildFallback(AppColors c) {
    final style = _fallbackStyle(c);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: style.tint.withValues(alpha: c.isDark ? 0.18 : 0.12),
        borderRadius: BorderRadius.circular(borderRadius),
      ),
      alignment: Alignment.center,
      child: Icon(
        style.icon,
        size: (size * 0.44).clamp(18.0, 26.0),
        color: c.isDark ? style.tint : c.textSecondary,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final path = assetPath;
    if (path == null || path.isEmpty) {
      return _buildFallback(c);
    }

    final decodePx = (size * MediaQuery.devicePixelRatioOf(context))
        .round()
        .clamp(96, 200);

    return ClipRRect(
      borderRadius: BorderRadius.circular(borderRadius),
      child: SizedBox(
        width: size,
        height: size,
        child: Image.asset(
          path,
          width: size,
          height: size,
          fit: BoxFit.cover,
          cacheWidth: decodePx,
          cacheHeight: decodePx,
          gaplessPlayback: true,
          filterQuality: FilterQuality.medium,
          errorBuilder: (_, __, ___) => _buildFallback(c),
        ),
      ),
    );
  }
}
