import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import '../utils/tempo_formatters.dart';
import 'liquid_glass_surface.dart';
import 'tempo_morph_calendar.dart';

/// Clean, simple tappable Date row for all metric logging flows.
/// Defaults to `Today`, omits decorative calendar icons and preset buttons,
/// and opens [showTempoMorphCalendar] directly on tap.
class TempoMetricDateSelector extends StatefulWidget {
  final DateTime selectedDate;
  final Color accentColor;
  final ValueChanged<DateTime> onDateChanged;
  final DateTime? firstDate;
  final bool useCardSurface;

  const TempoMetricDateSelector({
    super.key,
    required this.selectedDate,
    required this.accentColor,
    required this.onDateChanged,
    this.firstDate,
    this.useCardSurface = false,
  });

  @override
  State<TempoMetricDateSelector> createState() =>
      _TempoMetricDateSelectorState();
}

class _TempoMetricDateSelectorState extends State<TempoMetricDateSelector> {
  final GlobalKey _anchorKey = GlobalKey();

  DateTime _dayOnly(DateTime dt) => DateTime(dt.year, dt.month, dt.day);

  DateTime get _today => _dayOnly(DateTime.now());
  DateTime get _firstDay => _dayOnly(widget.firstDate ?? DateTime(2020, 1, 1));
  DateTime get _selectedDay => _dayOnly(widget.selectedDate);

  String _displayDate() {
    final diff = _today.difference(_selectedDay).inDays;
    if (diff == 0) return 'Today';
    if (diff == 1) return 'Yesterday';
    return TempoFormatters.fullMonthDayYear.format(_selectedDay);
  }

  Future<void> _openCalendar() async {
    HapticFeedback.selectionClick();
    final now = DateTime.now();
    final picked = await showTempoMorphCalendar(
      context: context,
      anchorKey: _anchorKey,
      initialDate: _selectedDay.isAfter(_today) ? now : _selectedDay,
      firstDate: _firstDay,
      lastDate: now,
      accentColor: widget.accentColor,
      sourceBorderRadius: 18,
    );
    if (picked != null && mounted) {
      widget.onDateChanged(_dayOnly(picked));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final rowContent = Row(
      children: [
        Text(
          'Date',
          style: TextStyle(
            color: c.textSecondary,
            fontSize: 14.5,
            fontWeight: FontWeight.w600,
          ),
        ),
        const Spacer(),
        Text(
          _displayDate(),
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 14.5,
            fontWeight: FontWeight.w700,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(width: 4),
        Icon(
          Icons.chevron_right_rounded,
          size: 18,
          color: c.textTertiary,
        ),
      ],
    );

    final container = widget.useCardSurface
        ? AppleCard(
            key: _anchorKey,
            borderRadius: 20,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            onTap: _openCalendar,
            child: rowContent,
          )
        : GestureDetector(
            key: _anchorKey,
            behavior: HitTestBehavior.opaque,
            onTap: _openCalendar,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: c.searchBg,
                borderRadius: BorderRadius.circular(18),
              ),
              child: rowContent,
            ),
          );

    return ValueListenableBuilder<Key?>(
      valueListenable: activeTempoCalendarAnchorKey,
      builder: (_, activeKey, child) {
        final hidden = identical(activeKey, _anchorKey);
        return Visibility(
          visible: !hidden,
          maintainSize: true,
          maintainAnimation: true,
          maintainState: true,
          child: child!,
        );
      },
      child: container,
    );
  }
}
