import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/app_colors.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';

/// User response from [showStepAccuracyWarningSheet].
class StepAccuracyWarningResult {
  final bool proceed;
  final bool suppressForToday;

  const StepAccuracyWarningResult({
    required this.proceed,
    this.suppressForToday = false,
  });
}

/// Bottom sheet explaining step counter accuracy in plain language.
Future<StepAccuracyWarningResult?> showStepAccuracyWarningSheet(
  BuildContext context,
) {
  final c = AppColors.of(context, listen: false);
  return showTempoSheet<StepAccuracyWarningResult>(
    context: context,
    backgroundColor: c.card,
    borderRadius: 28,
    showDragHandle: true,
    useRootNavigator: true,
    builder: (_) => const _StepAccuracyWarningModal(),
  );
}

class _StepAccuracyWarningModal extends StatefulWidget {
  const _StepAccuracyWarningModal();

  @override
  State<_StepAccuracyWarningModal> createState() =>
      _StepAccuracyWarningModalState();
}

class _StepAccuracyWarningModalState extends State<_StepAccuracyWarningModal> {
  bool _dontShowAgainToday = false;

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 6, 20, safeBottom + 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Step counter accuracy',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 20,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.35,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Step counts are an estimate and may vary depending on how you carry your phone. Driving or bumpy rides can add extra steps, and you can adjust your total manually anytime.',
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              height: 1.48,
            ),
          ),
          const SizedBox(height: 14),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() => _dontShowAgainToday = !_dontShowAgainToday);
            },
            child: SizedBox(
              height: 44,
              child: Row(
                children: [
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    curve: Curves.easeOutCubic,
                    width: 21,
                    height: 21,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color:
                          _dontShowAgainToday ? c.accent : Colors.transparent,
                      border: _dontShowAgainToday
                          ? null
                          : Border.all(
                              color: c.inputBorder,
                              width: 1.2,
                            ),
                    ),
                    child: _dontShowAgainToday
                        ? const Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: Colors.white,
                          )
                        : null,
                  ),
                  const SizedBox(width: 10),
                  Text(
                    "Don't show again today",
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TempoLiquidButton(
                  primary: false,
                  height: 48,
                  borderRadius: 999,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop(null);
                  },
                  child: Text(
                    'Cancel',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TempoBouncyButton(
                  height: 48,
                  onPressed: () {
                    HapticFeedback.selectionClick();
                    Navigator.of(context).pop(
                      StepAccuracyWarningResult(
                        proceed: true,
                        suppressForToday: _dontShowAgainToday,
                      ),
                    );
                  },
                  child: const Text('Enable'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
