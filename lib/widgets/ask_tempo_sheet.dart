import 'dart:async';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:jiggicons/jiggicons.dart';
import 'package:provider/provider.dart';

import '../screens/workout_detail_screen.dart';
import '../services/active_profile_provider.dart';
import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/coach_chat_history_service.dart';
import '../services/nutrition_store_service.dart';
import '../services/tempo_coach_engine.dart';
import '../theme/app_colors.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'quick_log_meal_sheet.dart';
import 'tempo_jigg_icon.dart';
import 'tempo_morph_route.dart';
import 'tempo_sliver_header.dart';
import 'tempo_spring_physics.dart';
import 'tempo_toast.dart';

/// Presents Tempo's 100% offline data-aware coach ("Ask Tempo") via a smooth
/// HyperOS/iOS circular-orb morph from [sourceKey] into a full-screen
/// chat canvas, and cleanly morphs back into the orb on close.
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

/// Interactive Ask Tempo chat surface with structured replies, contextual
/// follow-up pills, and persistent per-profile chat history.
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
  final CoachConversationContext _coachContext = CoachConversationContext();

  TempoCoachSnapshot? _snapshot;
  TempoCoachReply? _welcomeBrief;
  bool _loading = true;
  bool _hasInputText = false;
  bool _inputFocused = false;

  String _activeSessionId = '';
  DateTime _activeSessionCreatedAt = DateTime.now();
  final List<CoachChatMessage> _thread = [];
  List<CoachChatSession> _history = const [];
  int _nextId = 1;

  @override
  void initState() {
    super.initState();
    _startFreshSessionMeta();
    _inputCtrl.addListener(_onInputChanged);
    _inputFocus.addListener(_onFocusChanged);
    if (widget.initialSnapshot != null) {
      _seedSnapshot(widget.initialSnapshot!);
      unawaited(_loadHistoryOnly());
    } else {
      _loadSnapshotAndHistory();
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

  void _startFreshSessionMeta() {
    final now = DateTime.now();
    _activeSessionId = 'chat_${now.microsecondsSinceEpoch}';
    _activeSessionCreatedAt = now;
    _coachContext.reset();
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
  }

  Future<void> _loadHistoryOnly() async {
    if (widget.profileId.isEmpty) return;
    final sessions =
        await CoachChatHistoryService.instance.loadSessions(widget.profileId);
    if (!mounted) return;
    setState(() => _history = sessions);
  }

  Future<void> _loadSnapshotAndHistory() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final results = await Future.wait([
        TempoCoachEngine.loadSnapshot(widget.profileId),
        CoachChatHistoryService.instance.loadSessions(widget.profileId),
      ]);
      if (!mounted) return;
      final snap = results[0] as TempoCoachSnapshot;
      final sessions = results[1] as List<CoachChatSession>;
      setState(() {
        _seedSnapshot(snap);
        _history = sessions;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
    }
  }

  Future<void> _persistActiveSession() async {
    if (widget.profileId.isEmpty || _thread.isEmpty) return;
    final firstUserText = _thread
        .firstWhere(
          (m) => m.isUser && (m.userText?.trim().isNotEmpty ?? false),
          orElse: () => _thread.first,
        )
        .userText;
    final rawTitle = (firstUserText ?? 'Ask Tempo Chat').trim();
    final title =
        rawTitle.length > 48 ? '${rawTitle.substring(0, 48)}...' : rawTitle;

    final session = CoachChatSession(
      id: _activeSessionId,
      title: title,
      createdAt: _activeSessionCreatedAt,
      updatedAt: DateTime.now(),
      messages: List<CoachChatMessage>.from(_thread),
    );
    await CoachChatHistoryService.instance.saveSession(
      widget.profileId,
      session,
    );
    final updated =
        await CoachChatHistoryService.instance.loadSessions(widget.profileId);
    if (mounted) {
      setState(() => _history = updated);
    }
  }

  void _startNewChat() {
    HapticFeedback.selectionClick();
    setState(() {
      _thread.clear();
      _startFreshSessionMeta();
    });
  }

  void _restoreSession(CoachChatSession session) {
    HapticFeedback.selectionClick();
    setState(() {
      _activeSessionId = session.id;
      _activeSessionCreatedAt = session.createdAt;
      _thread
        ..clear()
        ..addAll(session.messages);
      _coachContext.reset();
      for (final m in _thread) {
        if (!m.isUser && m.reply != null) {
          _coachContext.recordReply(m.reply!);
        }
      }
    });
    _scrollToBottom();
  }

  Future<void> _openHistorySheet() async {
    HapticFeedback.selectionClick();
    final sessions =
        await CoachChatHistoryService.instance.loadSessions(widget.profileId);
    if (!mounted) return;
    setState(() => _history = sessions);

    final c = AppColors.of(context, listen: false);
    await showTempoSheet<void>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 28,
      showDragHandle: true,
      builder: (ctx) => _CoachHistorySheet(
        profileId: widget.profileId,
        activeSessionId: _activeSessionId,
        initialSessions: sessions,
        onSelectSession: (session) {
          Navigator.of(ctx).pop();
          _restoreSession(session);
        },
        onSessionsChanged: (next) {
          if (!mounted) return;
          setState(() {
            _history = next;
            if (!next.any((s) => s.id == _activeSessionId) &&
                _thread.isNotEmpty) {
              _thread.clear();
              _startFreshSessionMeta();
            }
          });
        },
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollCtrl.hasClients) return;
      final reduced = TempoAppearanceService.instance.reduceAnimation ||
          MediaQuery.disableAnimationsOf(context);
      final target = _scrollCtrl.position.maxScrollExtent;
      if (reduced) {
        _scrollCtrl.jumpTo(target);
      } else {
        _scrollCtrl.animateTo(
          target,
          duration: TempoAnimationSpeedService.instance.scale(
            const Duration(milliseconds: 280),
          ),
          curve: TempoSpringCurves.morphOpen,
        );
      }
    });
  }

  void _askPreset(CoachPromptPreset preset) {
    final snap = _snapshot;
    if (snap == null) return;
    HapticFeedback.selectionClick();
    final reply = TempoCoachEngine.answerPreset(
      preset,
      snap,
      context: _coachContext,
    );
    _appendTurn(preset.prompt, reply);
  }

  void _askText(String raw) {
    final snap = _snapshot;
    final trimmed = raw.trim();
    if (snap == null || trimmed.isEmpty) return;
    HapticFeedback.selectionClick();
    final reply = TempoCoachEngine.answerQuery(
      trimmed,
      snap,
      context: _coachContext,
    );
    _appendTurn(trimmed, reply);
  }

  void _submitQuery() {
    final raw = _inputCtrl.text.trim();
    if (raw.isEmpty || _snapshot == null) return;
    _inputCtrl.clear();
    _askText(raw);
  }

  void _appendTurn(String userText, TempoCoachReply reply) {
    final now = DateTime.now();
    setState(() {
      _thread.add(
        CoachChatMessage.user(
          id: 'u_${now.microsecondsSinceEpoch}_${_nextId++}',
          text: userText,
          timestamp: now,
        ),
      );
      _thread.add(
        CoachChatMessage.coach(
          id: 'c_${now.microsecondsSinceEpoch}_${_nextId++}',
          reply: reply,
          timestamp: now,
        ),
      );
    });
    _scrollToBottom();
    unawaited(_persistActiveSession());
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
                            padding: const EdgeInsets.fromLTRB(18, 10, 18, 20),
                            itemCount: _thread.length,
                            separatorBuilder: (_, __) =>
                                const SizedBox(height: 18),
                            itemBuilder: (ctx, i) {
                              final item = _thread[i];
                              final isLatest = i == _thread.length - 1;
                              return _AnimatedThreadEntry(
                                key: ValueKey('coach_item_${item.id}'),
                                child: item.isUser
                                    ? _UserPromptBubble(text: item.userText!)
                                    : _CoachReplyEditorial(
                                        reply: item.reply!,
                                        showFollowUps: isLatest,
                                        onActionTap: _dispatchAction,
                                        onFollowUpTap: _askText,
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
              Icons.close_rounded,
              size: 19,
              color: c.textPrimary,
            ),
            onPressed: () {
              HapticFeedback.selectionClick();
              Navigator.of(context).maybePop();
            },
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                TempoJiggIcon(
                  'message',
                  variant: JiggIconVariant.solid,
                  size: 18,
                  color: c.accent,
                  trigger: JiggIconTrigger.appear,
                  fallbackIcon: Icons.chat_bubble_rounded,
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
          const SizedBox(width: 8),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TempoGlassCircleButton(
                key: const ValueKey('ask_tempo_history_btn'),
                size: 40,
                tooltip: 'Chat history',
                icon: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 19,
                      color: c.textPrimary,
                    ),
                    if (_history.isNotEmpty)
                      Positioned(
                        right: -2,
                        top: -2,
                        child: Container(
                          width: 7,
                          height: 7,
                          decoration: BoxDecoration(
                            color: c.accent,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                  ],
                ),
                onPressed: _openHistorySheet,
              ),
              if (_thread.isNotEmpty) ...[
                const SizedBox(width: 8),
                TempoGlassCircleButton(
                  key: const ValueKey('ask_tempo_new_chat_btn'),
                  size: 40,
                  tooltip: 'New chat',
                  icon: Icon(
                    Icons.edit_note_rounded,
                    size: 20,
                    color: c.textPrimary,
                  ),
                  onPressed: _startNewChat,
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyGreeting(AppColors c) {
    final brief = _welcomeBrief;
    final headline = brief?.headline ?? 'Ask Tempo';

    return Center(
      child: SingleChildScrollView(
        physics: const BouncingScrollPhysics(),
        padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 18),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              headline,
              style: TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.75,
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
                height: 1.42,
                color: c.textSecondary,
              ),
            ),
            if (_history.isNotEmpty) ...[
              const SizedBox(height: 18),
              GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _restoreSession(_history.first),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    color: c.card,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: c.cardBorder, width: 0.7),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.history_rounded,
                        size: 16,
                        color: c.textSecondary,
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'RESUME LAST CHAT',
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.7,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              _history.first.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: c.textTertiary,
                      ),
                    ],
                  ),
                ),
              ),
            ],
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
                  border: Border.all(color: c.cardBorder, width: 0.7),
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
          color: _inputFocused ? c.card : c.card,
          borderRadius: BorderRadius.circular(28),
          boxShadow: [
            BoxShadow(
              color: _inputFocused
                  ? c.accent.withValues(alpha: c.isDark ? 0.16 : 0.10)
                  : c.shadow.withValues(alpha: c.isDark ? 0.22 : 0.05),
              blurRadius: _inputFocused ? 14 : 8,
              offset: const Offset(0, 2),
            ),
          ],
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
                    color: c.textHint,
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
                    Icons.arrow_upward_rounded,
                    color: _hasInputText ? Colors.white : c.textSecondary,
                    size: 19,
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
      duration: TempoAnimationSpeedService.instance.scale(
        const Duration(milliseconds: 240),
      ),
      curve: TempoSpringCurves.morphOpen,
      builder: (context, t, inner) {
        final clamped = t.clamp(0.0, 1.0);
        return Opacity(
          opacity: clamped,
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

/// Hairline-divided high-contrast metric strip used inside Ask Tempo replies
/// and the welcome brief. Uses semantic dots + `c.textPrimary` tabular values
/// so light-mode legibility stays >= 10:1.
class _CoachMetricStrip extends StatelessWidget {
  final List<CoachMetricChip> metrics;

  const _CoachMetricStrip({required this.metrics});

  Color _dotColor(AppColors c, CoachMetricTone tone) {
    return switch (tone) {
      CoachMetricTone.accent => c.accent,
      CoachMetricTone.positive => c.exerciseGreen,
      CoachMetricTone.warning => c.moveRed,
      CoachMetricTone.info => c.bodyCyan,
      CoachMetricTone.neutral => c.textTertiary,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.cardBorder, width: 0.7),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (int i = 0; i < metrics.length; i++) ...[
              if (i > 0)
                VerticalDivider(
                  width: 1,
                  thickness: 0.7,
                  indent: 10,
                  endIndent: 10,
                  color: c.divider,
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 11,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              color: _dotColor(c, metrics[i].tone),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Flexible(
                            child: Text(
                              metrics[i].label.toUpperCase(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.55,
                                color: c.textSecondary,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          metrics[i].value,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.25,
                            fontFeatures: const [FontFeature.tabularFigures()],
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Structured, scannable Ask Tempo response with topic attribution, crisp
/// headline + verdict copy, hairline metric strip, numbered takeaways, CTAs,
/// and interactive follow-up chips.
class _CoachReplyEditorial extends StatelessWidget {
  final TempoCoachReply reply;
  final bool showFollowUps;
  final ValueChanged<CoachActionCta> onActionTap;
  final ValueChanged<String> onFollowUpTap;

  const _CoachReplyEditorial({
    required this.reply,
    required this.showFollowUps,
    required this.onActionTap,
    required this.onFollowUpTap,
  });

  IconData _iconForAction(CoachActionKind kind) {
    return switch (kind) {
      CoachActionKind.openWorkout => Icons.play_arrow_rounded,
      CoachActionKind.logMeal => Icons.add_circle_outline_rounded,
      CoachActionKind.openNutrition => Icons.eco_rounded,
      CoachActionKind.openProgress => Icons.bar_chart_rounded,
      CoachActionKind.openWorkoutsTab => Icons.fitness_center_rounded,
    };
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // Attribution + Topic Eyebrow
        Row(
          children: [
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: c.accentSoft,
                borderRadius: BorderRadius.circular(8),
              ),
              alignment: Alignment.center,
              child: TempoJiggIcon(
                'message',
                variant: JiggIconVariant.solid,
                size: 13.5,
                color: c.accent,
                fallbackIcon: Icons.chat_bubble_rounded,
              ),
            ),
            const SizedBox(width: 8),
            Text(
              reply.topicLabel.toUpperCase(),
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 0.85,
                color: c.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),

        // Headline
        Text(
          reply.headline,
          style: TextStyle(
            fontSize: 17.5,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.35,
            height: 1.2,
            color: c.textPrimary,
          ),
        ),
        const SizedBox(height: 6),

        // Readable Verdict Body
        Text(
          reply.body,
          style: TextStyle(
            fontSize: 14.5,
            height: 1.5,
            fontWeight: FontWeight.w400,
            color: c.textSecondary,
          ),
        ),

        // Unified Hairline Metric Strip
        if (reply.metrics.isNotEmpty) ...[
          const SizedBox(height: 12),
          _CoachMetricStrip(metrics: reply.metrics),
        ],

        // Numbered Action Plan / Meal Recommendations Card
        if (reply.tips.isNotEmpty) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: c.card,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: c.cardBorder, width: 0.7),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  reply.intentId == 'food_picks'
                      ? 'RECOMMENDED PICKS'
                      : 'ACTION PLAN',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: c.textTertiary,
                  ),
                ),
                const SizedBox(height: 8),
                for (int i = 0; i < reply.tips.length; i++) ...[
                  if (i > 0)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Divider(
                        height: 1,
                        thickness: 0.6,
                        color: c.divider,
                      ),
                    ),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 20,
                        height: 20,
                        margin: const EdgeInsets.only(top: 1, right: 10),
                        decoration: BoxDecoration(
                          color: c.searchBg,
                          shape: BoxShape.circle,
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${i + 1}',
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: c.textPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Expanded(
                        child: Text(
                          reply.tips[i],
                          style: TextStyle(
                            fontSize: 13.8,
                            height: 1.42,
                            fontWeight: FontWeight.w500,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],

        // Primary & Secondary CTAs
        if (reply.primaryAction != null || reply.secondaryAction != null) ...[
          const SizedBox(height: 12),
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
                        size: 16,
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
                        size: 15,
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

        // Contextual Follow-up Suggestions (shown on latest message)
        if (showFollowUps && reply.followUps.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(
            spacing: 7,
            runSpacing: 7,
            children: reply.followUps.map((prompt) {
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onFollowUpTap(prompt),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: c.searchBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          prompt,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.2,
                            fontWeight: FontWeight.w600,
                            color: c.textPrimary,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(
                        Icons.north_east_rounded,
                        size: 13,
                        color: c.textSecondary,
                      ),
                    ],
                  ),
                ),
              );
            }).toList(growable: false),
          ),
        ],
      ],
    );
  }
}

/// Bottom sheet displaying persisted Ask Tempo chat history grouped by date.
class _CoachHistorySheet extends StatefulWidget {
  final String profileId;
  final String activeSessionId;
  final List<CoachChatSession> initialSessions;
  final ValueChanged<CoachChatSession> onSelectSession;
  final ValueChanged<List<CoachChatSession>> onSessionsChanged;

  const _CoachHistorySheet({
    required this.profileId,
    required this.activeSessionId,
    required this.initialSessions,
    required this.onSelectSession,
    required this.onSessionsChanged,
  });

  @override
  State<_CoachHistorySheet> createState() => _CoachHistorySheetState();
}

class _CoachHistorySheetState extends State<_CoachHistorySheet> {
  static final DateFormat _timeFmt = DateFormat('h:mm a');
  static final DateFormat _dateFmt = DateFormat('MMM d');

  late List<CoachChatSession> _sessions;

  @override
  void initState() {
    super.initState();
    _sessions = List<CoachChatSession>.from(widget.initialSessions);
  }

  String _groupLabel(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    final diff = today.difference(d).inDays;
    if (diff == 0) return 'TODAY';
    if (diff == 1) return 'YESTERDAY';
    return 'EARLIER';
  }

  String _formatStamp(DateTime dt) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final d = DateTime(dt.year, dt.month, dt.day);
    if (today.difference(d).inDays == 0) return _timeFmt.format(dt);
    return _dateFmt.format(dt);
  }

  Future<void> _deleteOne(CoachChatSession s) async {
    HapticFeedback.selectionClick();
    await CoachChatHistoryService.instance.deleteSession(
      widget.profileId,
      s.id,
    );
    if (!mounted) return;
    setState(() => _sessions.removeWhere((e) => e.id == s.id));
    widget.onSessionsChanged(List<CoachChatSession>.from(_sessions));
  }

  Future<void> _clearAll() async {
    HapticFeedback.mediumImpact();
    await CoachChatHistoryService.instance.clearAll(widget.profileId);
    if (!mounted) return;
    setState(() => _sessions.clear());
    widget.onSessionsChanged(const []);
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.72;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 4, 20, safeBottom + 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  'Chat History',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 19,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.35,
                  ),
                ),
                const Spacer(),
                if (_sessions.isNotEmpty)
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _clearAll,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 6,
                      ),
                      child: Text(
                        'Clear All',
                        style: TextStyle(
                          color: c.moveRed,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_sessions.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.history_rounded,
                      size: 30,
                      color: c.textTertiary,
                    ),
                    const SizedBox(height: 10),
                    Text(
                      'No past chats yet',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Your Ask Tempo conversations are saved automatically on this device.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: c.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  physics: const BouncingScrollPhysics(),
                  itemCount: _sessions.length,
                  itemBuilder: (ctx, i) {
                    final s = _sessions[i];
                    final grp = _groupLabel(s.updatedAt);
                    final showHeader =
                        i == 0 || _groupLabel(_sessions[i - 1].updatedAt) != grp;
                    final isCurrent = s.id == widget.activeSessionId;

                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (showHeader)
                          Padding(
                            padding: EdgeInsets.fromLTRB(
                              4,
                              i == 0 ? 0 : 12,
                              4,
                              6,
                            ),
                            child: Text(
                              grp,
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 10.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                          ),
                        GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => widget.onSelectSession(s),
                          child: Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(14, 11, 10, 11),
                            decoration: BoxDecoration(
                              color: isCurrent ? c.accentSoft : c.searchBg,
                              borderRadius: BorderRadius.circular(16),
                            ),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        s.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 3),
                                      Text(
                                        '${s.previewText}  ·  ${_formatStamp(s.updatedAt)}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: c.textSecondary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures(),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: 'Delete chat',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    CupertinoIcons.trash,
                                    size: 16,
                                    color: c.textTertiary,
                                  ),
                                  onPressed: () => _deleteOne(s),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
