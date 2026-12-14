import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../services/active_profile_provider.dart';
import '../services/appearance_service.dart';
import '../services/nutrition_store_service.dart';
import '../services/tempo_coach_engine.dart';
import '../screens/workout_detail_screen.dart';
import '../theme/app_colors.dart';
import 'liquid_glass_surface.dart';
import 'quick_log_meal_sheet.dart';
import 'tempo_morph_route.dart';
import 'tempo_sliver_header.dart';
import 'tempo_toast.dart';

/// Presents Tempo's 100% offline data-aware coach ("Ask Tempo") via a smooth
/// HyperOS/iOS circular-orb morph from [sourceKey] into a full-screen
/// Gemini-style chat canvas, and cleanly morphs back into the orb on close.
Future<void> showAskTempoSheet(
  BuildContext context, {
  GlobalKey? sourceKey,
  VoidCallback? onOpenWorkoutsTab,
  VoidCallback? onOpenNutritionTab,
  VoidCallback? onOpenProgressTab,
}) async {
  final c = AppColors.of(context, listen: false);
  final profileId =
      context.read<ActiveProfileProvider?>()?.activeProfileId ?? '';

  final selectedAction = await pushTempoMorphRoute<CoachActionCta>(
    context: context,
    sourceKey: sourceKey,
    sourceBorderRadius: 999,
    sourceColor: c.scaffold,
    builder: (_) => AskTempoScreen(profileId: profileId),
  );

  if (selectedAction == null || !context.mounted) return;

  switch (selectedAction.kind) {
    case CoachActionKind.openWorkout:
      final workout = selectedAction.workout;
      if (workout != null) {
        await pushTempoMorphRoute<void>(
          context: context,
          sourceBorderRadius: 22,
          builder: (_) => WorkoutDetailScreen(workout: workout),
        );
        if (context.mounted) {
          context.read<ActiveProfileProvider?>()?.notifyDataChanged();
        }
      } else {
        onOpenWorkoutsTab?.call();
      }
      break;
    case CoachActionKind.logMeal:
      if (profileId.isEmpty) {
        onOpenNutritionTab?.call();
        return;
      }
      final entry = await showQuickLogMealSheet(
        context: context,
        profileId: profileId,
        dateKey: NutritionStoreService.dateKeyFor(DateTime.now()),
      );
      if (entry != null && context.mounted) {
        context.read<ActiveProfileProvider?>()?.notifyDataChanged();
        showTempoToast(context, 'Logged ${entry.name}');
      }
      break;
    case CoachActionKind.openNutrition:
      onOpenNutritionTab?.call();
      break;
    case CoachActionKind.openProgress:
      onOpenProgressTab?.call();
      break;
    case CoachActionKind.openWorkoutsTab:
      onOpenWorkoutsTab?.call();
      break;
  }
}

/// Full-screen minimal chat canvas morphed from the Ask Tempo orb.
class AskTempoScreen extends StatelessWidget {
  final String profileId;
  final TempoCoachSnapshot? initialSnapshot;
  final ValueChanged<CoachActionCta>? onActionSelected;

  const AskTempoScreen({
    super.key,
    required this.profileId,
    this.initialSnapshot,
    this.onActionSelected,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Scaffold(
      backgroundColor: c.scaffold,
      resizeToAvoidBottomInset: true,
      body: AskTempoSheetBody(
        profileId: profileId,
        initialSnapshot: initialSnapshot,
        onActionSelected: onActionSelected,
        isFullScreen: true,
      ),
    );
  }
}

class _CoachThreadItem {
  final bool isUser;
  final String? userText;
  final TempoCoachReply? reply;
  final int id;

  const _CoachThreadItem.user({
    required this.id,
    required String text,
  })  : isUser = true,
        userText = text,
        reply = null;

  const _CoachThreadItem.coach({
    required this.id,
    required TempoCoachReply this.reply,
  })  : isUser = false,
        userText = null;
}

/// Interactive minimal Gemini-web-style chatbox for Ask Tempo. Accepts an
/// optional [initialSnapshot] so widget tests can render deterministic local
/// snapshots directly.
class AskTempoSheetBody extends StatefulWidget {
  final String profileId;
  final TempoCoachSnapshot? initialSnapshot;
  final ValueChanged<CoachActionCta>? onActionSelected;
  final bool isFullScreen;

  const AskTempoSheetBody({
    super.key,
    required this.profileId,
    this.initialSnapshot,
    this.onActionSelected,
    this.isFullScreen = false,
  });

  @override
  State<AskTempoSheetBody> createState() => _AskTempoSheetBodyState();
}

class _AskTempoSheetBodyState extends State<AskTempoSheetBody> {
  final TextEditingController _inputCtrl = TextEditingController();
  final ScrollController _scrollCtrl = ScrollController();
  final FocusNode _inputFocus = FocusNode();

  TempoCoachSnapshot? _snapshot;
  TempoCoachReply? _welcomeBrief;
  bool _loading = true;
  bool _hasInputText = false;
  bool _inputFocused = false;
  final List<_CoachThreadItem> _thread = [];
  int _nextId = 1;

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(_onInputChanged);
    _inputFocus.addListener(_onFocusChanged);
    if (widget.initialSnapshot != null) {
      _seedSnapshot(widget.initialSnapshot!);
    } else {
      _loadSnapshot();
    }
  }

  @override
  void dispose() {
    _inputCtrl.removeListener(_onInputChanged);
    _inputFocus.removeListener(_onFocusChanged);
    _inputCtrl.dispose();
    _scrollCtrl.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final hasText = _inputCtrl.text.trim().isNotEmpty;
    if (hasText != _hasInputText && mounted) {
      setState(() => _hasInputText = hasText);
    }
  }

  void _onFocusChanged() {
    if (_inputFocus.hasFocus != _inputFocused && mounted) {
      setState(() => _inputFocused = _inputFocus.hasFocus);
    }
  }

  void _seedSnapshot(TempoCoachSnapshot snap) {
    _snapshot = snap;
    _welcomeBrief = TempoCoachEngine.buildWelcomeBrief(snap);
    _loading = false;
    _thread.clear();
  }

  Future<void> _loadSnapshot() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final snap = await TempoCoachEngine.loadSnapshot(widget.profileId);
      if (!mounted) return;
      setState(() => _seedSnapshot(snap));
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  void _resetChat() {
    HapticFeedback.selectionClick();
    setState(() {
      _thread.clear();
    });
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final reduced = TempoAppearanceService.instance.reduceAnimation;
      final target = _scrollCtrl.position.maxScrollExtent;
      if (reduced) {
        _scrollCtrl.jumpTo(target);
      } else {
        _scrollCtrl.animateTo(
          target,
          duration: const Duration(milliseconds: 260),
          curve: Curves.easeOutCubic,
        );
      }
    });
  }

  void _askPreset(CoachPromptPreset preset) {
    final snap = _snapshot;
    if (snap == null) return;
    HapticFeedback.selectionClick();
    final reply = TempoCoachEngine.answerPreset(preset, snap);
    setState(() {
      _thread.add(_CoachThreadItem.user(id: _nextId++, text: preset.prompt));
      _thread.add(_CoachThreadItem.coach(id: _nextId++, reply: reply));
    });
    _scrollToBottom();
  }

  void _submitQuery() {
    final snap = _snapshot;
    final raw = _inputCtrl.text.trim();
    if (snap == null || raw.isEmpty) return;
    HapticFeedback.selectionClick();
    _inputCtrl.clear();
    final reply = TempoCoachEngine.answerQuery(raw, snap);
    setState(() {
      _thread.add(_CoachThreadItem.user(id: _nextId++, text: raw));
      _thread.add(_CoachThreadItem.coach(id: _nextId++, reply: reply));
    });
    _scrollToBottom();
  }

  void _dispatchAction(CoachActionCta cta) {
    HapticFeedback.selectionClick();
    if (widget.onActionSelected != null) {
      widget.onActionSelected!(cta);
      return;
    }
    Navigator.of(context).pop(cta);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final content = SafeArea(
      top: true,
      bottom: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildTopBar(c),
          Expanded(
            child: _loading
                ? Center(
                    child: SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(
                        strokeWidth: 2.4,
                        color: c.accent,
                      ),
                    ),
                  )
                : _snapshot == null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Unable to load your local training snapshot.',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 14,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      )
                    : _thread.isEmpty
                        ? _buildEmptyGreeting(c)
                        : ListView.separated(
                            controller: _scrollCtrl,
                            physics: const BouncingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                            itemCount: _thread.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 18),
                            itemBuilder: (ctx, i) {
                              final item = _thread[i];
                              return _AnimatedThreadEntry(
                                key: ValueKey('coach_item_${item.id}'),
                                child: item.isUser
                                    ? _UserPromptBubble(text: item.userText!)
                                    : _CoachReplyEditorial(
                                        reply: item.reply!,
                                        onActionTap: _dispatchAction,
                                      ),
                              );
                            },
                          ),
          ),
          if (_snapshot != null) _buildQuickPrompts(c),
          _buildComposer(c),
        ],
      ),
    );

    if (widget.isFullScreen) {
      return KeyedSubtree(
        key: const ValueKey('ask_tempo_sheet'),
        child: content,
      );
    }

    final media = MediaQuery.of(context);
    final keyboardInset = media.viewInsets.bottom;
    return KeyedSubtree(
      key: const ValueKey('ask_tempo_sheet'),
      child: ColoredBox(
        color: c.scaffold,
        child: Padding(
          padding: EdgeInsets.only(bottom: keyboardInset),
          child: content,
        ),
      ),
    );
  }

  Widget _buildTopBar(AppColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      child: Row(
        children: [
          TempoGlassCircleButton(
            size: 40,
            tooltip: 'Close',
            icon: Icon(
              CupertinoIcons.xmark,
              size: 17,
              color: c.textPrimary,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).maybePop();
            },
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  CupertinoIcons.chat_bubble_text_fill,
                  size: 16,
                  color: c.accent,
                ),
                const SizedBox(width: 7),
                Flexible(
                  child: Text(
                    'Ask Tempo',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.35,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          if (_thread.isNotEmpty)
            TempoGlassCircleButton(
              size: 40,
              tooltip: 'New chat',
              icon: Icon(
                CupertinoIcons.square_pencil,
                size: 17,
                color: c.textPrimary,
              ),
              onPressed: _resetChat,
            )
          else
            const SizedBox(width: 40, height: 40),
        ],
      ),
    );
  }

  Widget _buildEmptyGreeting(AppColors c) {
    final headline = _welcomeBrief?.headline ?? 'Ask Tempo';
    return Center(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 20),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              headline,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.8,
                height: 1.15,
                color: c.textPrimary,
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Ask anything about your workouts, recovery, or nutrition.',
              style: TextStyle(
                fontSize: 15.5,
                fontWeight: FontWeight.w400,
                height: 1.4,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickPrompts(AppColors c) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: SizedBox(
        height: 36,
        child: ListView.separated(
          key: const ValueKey('ask_tempo_quick_prompts'),
          scrollDirection: Axis.horizontal,
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.symmetric(horizontal: 16),
          itemCount: CoachPromptPreset.values.length,
          separatorBuilder: (_, __) => const SizedBox(width: 8),
          itemBuilder: (ctx, idx) {
            final preset = CoachPromptPreset.values[idx];
            return GestureDetector(
              key: ValueKey('ask_tempo_preset_${preset.name}'),
              behavior: HitTestBehavior.opaque,
              onTap: () => _askPreset(preset),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: c.cardBorder, width: 0.8),
                ),
                alignment: Alignment.center,
                child: Text(
                  preset.prompt,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: c.textPrimary,
                    letterSpacing: -0.1,
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildComposer(AppColors c) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        decoration: BoxDecoration(
          color: c.card,
          borderRadius: BorderRadius.circular(28),
          border: Border.all(
            color: _inputFocused
                ? c.accent.withValues(alpha: 0.55)
                : c.cardBorder,
            width: _inputFocused ? 1.1 : 0.9,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(18, 5, 6, 5),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('ask_tempo_input'),
                controller: _inputCtrl,
                focusNode: _inputFocus,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _submitQuery(),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w400,
                  color: c.textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Ask Tempo...',
                  hintStyle: TextStyle(
                    fontSize: 15,
                    color: c.textTertiary,
                    fontWeight: FontWeight.w400,
                  ),
                  filled: false,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  isDense: true,
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Semantics(
              label: 'Send question',
              button: true,
              child: GestureDetector(
                key: const ValueKey('ask_tempo_send_btn'),
                behavior: HitTestBehavior.opaque,
                onTap: _submitQuery,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: _hasInputText ? c.accent : c.searchBg,
                    shape: BoxShape.circle,
                  ),
                  alignment: Alignment.center,
                  child: Icon(
                    CupertinoIcons.arrow_up,
                    color: _hasInputText ? Colors.white : c.textSecondary,
                    size: 18,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnimatedThreadEntry extends StatelessWidget {
  final Widget child;

  const _AnimatedThreadEntry({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final reduced = TempoAppearanceService.instance.reduceAnimation ||
        MediaQuery.disableAnimationsOf(context);
    if (reduced) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      builder: (context, t, inner) {
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 10.0),
            child: inner,
          ),
        );
      },
      child: child,
    );
  }
}

class _UserPromptBubble extends StatelessWidget {
  final String text;

  const _UserPromptBubble({required this.text});

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Align(
      alignment: Alignment.centerRight,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.80,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            color: c.isDark ? c.searchBg : c.card,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(20),
              topRight: Radius.circular(20),
              bottomLeft: Radius.circular(20),
              bottomRight: Radius.circular(6),
            ),
            border: Border.all(color: c.cardBorder, width: 0.8),
          ),
          child: Text(
            text,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w500,
              height: 1.35,
            ),
          ),
        ),
      ),
    );
  }
}

/// Borderless, editorial Gemini-web-style response rendered directly on the
/// canvas without enclosing every reply inside a boxed card.
class _CoachReplyEditorial extends StatelessWidget {
  final TempoCoachReply reply;
  final ValueChanged<CoachActionCta> onActionTap;

  const _CoachReplyEditorial({
    required this.reply,
    required this.onActionTap,
  });

  Color _toneColor(AppColors c, CoachMetricTone tone) {
    return switch (tone) {
      CoachMetricTone.accent => c.accent,
      CoachMetricTone.positive => c.exerciseGreen,
      CoachMetricTone.warning => c.moveRed,
      CoachMetricTone.info => c.bodyCyan,
      CoachMetricTone.neutral => c.textPrimary,
    };
  }

  IconData _iconForAction(CoachActionKind kind) {
    return switch (kind) {
      CoachActionKind.openWorkout => CupertinoIcons.play_fill,
      CoachActionKind.logMeal => CupertinoIcons.plus_circle_fill,
      CoachActionKind.openNutrition => Icons.eco_rounded,
      CoachActionKind.openProgress => CupertinoIcons.chart_bar_fill,
      CoachActionKind.openWorkoutsTab => CupertinoIcons.bolt_fill,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          reply.headline,
          style: TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.3,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          reply.body,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.48,
            fontWeight: FontWeight.w400,
            color: c.textSecondary,
          ),
        ),
        if (reply.metrics.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: reply.metrics.map((chip) {
              return Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: c.card,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.cardBorder, width: 0.7),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      chip.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w500,
                        color: c.textTertiary,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      chip.value,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.15,
                        fontFeatures: const [FontFeature.tabularFigures()],
                        color: _toneColor(c, chip.tone),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
        if (reply.tips.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (int i = 0; i < reply.tips.length; i++) ...[
            if (i > 0) const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 2.5,
                  height: 16,
                  margin: const EdgeInsets.only(top: 3, right: 10),
                  decoration: BoxDecoration(
                    color: c.accent,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Expanded(
                  child: Text(
                    reply.tips[i],
                    style: TextStyle(
                      fontSize: 13.8,
                      height: 1.42,
                      fontWeight: FontWeight.w400,
                      color: c.textPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
        if (reply.primaryAction != null || reply.secondaryAction != null) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (reply.primaryAction != null)
                TempoBouncyButton(
                  height: 42,
                  backgroundColor: c.accent,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  onPressed: () => onActionTap(reply.primaryAction!),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _iconForAction(reply.primaryAction!.kind),
                        size: 15,
                        color: Colors.white,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          reply.primaryAction!.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              if (reply.secondaryAction != null)
                TempoLiquidButton(
                  primary: false,
                  height: 42,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  onPressed: () => onActionTap(reply.secondaryAction!),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _iconForAction(reply.secondaryAction!.kind),
                        size: 14,
                        color: c.textPrimary,
                      ),
                      const SizedBox(width: 7),
                      Flexible(
                        child: Text(
                          reply.secondaryAction!.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}
