import 'package:flutter/material.dart';

import 'app_colors.dart';

/// Canonical typography scale for Tempo (iOS 27 / HyperOS 3 Liquid Glass paired
/// with restrained editorial micro-labels and mandatory tabular numerals).
///
/// Always obtain theme-aware styles via `TempoTypography.of(context)` or pass
/// an existing [AppColors] instance with `TempoTypography(c)`.
class TempoTypography {
  final AppColors c;

  const TempoTypography(this.c);

  factory TempoTypography.of(BuildContext context, {bool listen = true}) =>
      TempoTypography(AppColors.of(context, listen: listen));

  static const List<FontFeature> tabular = <FontFeature>[
    FontFeature.tabularFigures(),
  ];

  /// Expanded collapsing `TempoSliverHeader` title (`28–32pt`).
  TextStyle get largeTitle => TextStyle(
        color: c.textPrimary,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.6,
        height: 1.12,
      );

  /// Collapsed nav bar & bottom-sheet title (`17pt`).
  TextStyle get navTitle => TextStyle(
        color: c.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
      );

  /// Major screen/dashboard section heading (`18–20pt`).
  TextStyle get sectionHeader => TextStyle(
        color: c.textPrimary,
        fontSize: 18.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.3,
      );

  /// Card header & primary list row title (`15–16pt`).
  TextStyle get cardTitle => TextStyle(
        color: c.textPrimary,
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
      );

  /// Primary KPI, PR total, or live timer value (`28–34pt`, tabular).
  TextStyle get heroMetric => TextStyle(
        color: c.textPrimary,
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.55,
        height: 1.08,
        fontFeatures: tabular,
      );

  /// Compact stat value inside hairline stat strips (`16–18pt`, tabular).
  TextStyle get statValue => TextStyle(
        color: c.textPrimary,
        fontSize: 16.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.25,
        fontFeatures: tabular,
      );

  /// Baseline-aligned muted measurement unit (`kg`, `kcal`, `min`).
  TextStyle get metricUnit => TextStyle(
        color: c.textSecondary,
        fontSize: 13.5,
        fontWeight: FontWeight.w500,
        fontFeatures: tabular,
      );

  /// Primary body & list description (`15pt`).
  TextStyle get body => TextStyle(
        color: c.textPrimary,
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.42,
      );

  /// Secondary readable metadata (`13pt`, guaranteed ≥5.9:1 Light / ≥8.2:1 Dark).
  TextStyle get secondary => TextStyle(
        color: c.textSecondary,
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.38,
        fontFeatures: tabular,
      );

  /// Signature quiet technical register: uppercase tracked micro-label
  /// (`10.5pt`, `+0.9` tracking, tabular) for table columns (`SET · PREV · KG`),
  /// stat captions, and section eyebrows.
  TextStyle get microLabel => TextStyle(
        color: c.textSecondary,
        fontSize: 10.5,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.9,
        height: 1.2,
        fontFeatures: tabular,
      );

  /// High-contrast inverted monochrome badge text (ink pill background).
  TextStyle get invertedChip => TextStyle(
        color: c.card,
        fontSize: 11.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.2,
        fontFeatures: tabular,
      );
}
