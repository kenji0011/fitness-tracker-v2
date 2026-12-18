import 'dart:convert';

import 'tempo_coach_engine.dart';
import 'tempo_rust_db.dart';

/// A single persisted user or coach turn inside an Ask Tempo session.
class CoachChatMessage {
  final String id;
  final bool isUser;
  final String? userText;
  final TempoCoachReply? reply;
  final DateTime timestamp;

  const CoachChatMessage._({
    required this.id,
    required this.isUser,
    required this.timestamp,
    this.userText,
    this.reply,
  });

  factory CoachChatMessage.user({
    required String id,
    required String text,
    DateTime? timestamp,
  }) {
    return CoachChatMessage._(
      id: id,
      isUser: true,
      userText: text,
      timestamp: timestamp ?? DateTime.now(),
    );
  }

  factory CoachChatMessage.coach({
    required String id,
    required TempoCoachReply reply,
    DateTime? timestamp,
  }) {
    return CoachChatMessage._(
      id: id,
      isUser: false,
      reply: reply,
      timestamp: timestamp ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'isUser': isUser,
        if (userText != null) 'userText': userText,
        if (reply != null) 'reply': reply!.toJson(),
        'timestamp': timestamp.toIso8601String(),
      };

  factory CoachChatMessage.fromJson(Map<String, dynamic> json) {
    final isUser = json['isUser'] == true;
    final id = (json['id'] as String?) ?? '';
    final ts = DateTime.tryParse((json['timestamp'] as String?) ?? '') ??
        DateTime.now();
    if (isUser) {
      return CoachChatMessage.user(
        id: id,
        text: (json['userText'] as String?) ?? '',
        timestamp: ts,
      );
    }
    final rawReply = json['reply'] as Map<String, dynamic>?;
    return CoachChatMessage.coach(
      id: id,
      reply: rawReply != null
          ? TempoCoachReply.fromJson(rawReply)
          : const TempoCoachReply(headline: 'Tempo Coach', body: ''),
      timestamp: ts,
    );
  }
}

/// A persisted Ask Tempo conversation session for a local profile.
class CoachChatSession {
  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final List<CoachChatMessage> messages;

  const CoachChatSession({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    required this.messages,
  });

  String get previewText {
    for (int i = messages.length - 1; i >= 0; i--) {
      final m = messages[i];
      if (!m.isUser && m.reply != null && m.reply!.headline.isNotEmpty) {
        return m.reply!.headline;
      }
      if (m.isUser && (m.userText?.isNotEmpty ?? false)) {
        return m.userText!;
      }
    }
    return 'Empty conversation';
  }

  int get turnCount => messages.where((m) => m.isUser).length;

  CoachChatSession copyWith({
    String? title,
    DateTime? updatedAt,
    List<CoachChatMessage>? messages,
  }) {
    return CoachChatSession(
      id: id,
      title: title ?? this.title,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      messages: messages ?? this.messages,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((m) => m.toJson()).toList(growable: false),
      };

  factory CoachChatSession.fromJson(Map<String, dynamic> json) {
    final rawMessages = json['messages'] as List<dynamic>? ?? const [];
    return CoachChatSession(
      id: (json['id'] as String?) ?? '',
      title: (json['title'] as String?) ?? 'Ask Tempo Chat',
      createdAt: DateTime.tryParse((json['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse((json['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
      messages: rawMessages
          .whereType<Map<String, dynamic>>()
          .map(CoachChatMessage.fromJson)
          .toList(growable: false),
    );
  }
}

/// 100% offline persistent storage for Ask Tempo conversations per profile,
/// stored inside Tempo's local Rust SQLite settings table.
class CoachChatHistoryService {
  CoachChatHistoryService._();
  static final CoachChatHistoryService instance = CoachChatHistoryService._();

  static const int maxSessions = 25;
  static const int maxMessagesPerSession = 40;

  static String storageKey(String profileId) =>
      'coach_chat_history_v1_$profileId';

  Future<List<CoachChatSession>> loadSessions(String profileId) async {
    if (profileId.isEmpty) return const [];
    final raw = await TempoRustDb.instance.getSetting(storageKey(profileId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      final sessions = decoded
          .whereType<Map<String, dynamic>>()
          .map(CoachChatSession.fromJson)
          .where((s) => s.id.isNotEmpty && s.messages.isNotEmpty)
          .toList();
      sessions.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
      return sessions;
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveSession(String profileId, CoachChatSession session) async {
    if (profileId.isEmpty || session.messages.isEmpty) return;
    final trimmedMessages = session.messages.length > maxMessagesPerSession
        ? session.messages.sublist(
            session.messages.length - maxMessagesPerSession,
          )
        : session.messages;
    final normalized = session.copyWith(messages: trimmedMessages);

    final existing = (await loadSessions(profileId)).toList();
    existing.removeWhere((s) => s.id == normalized.id);
    existing.insert(0, normalized);
    if (existing.length > maxSessions) {
      existing.removeRange(maxSessions, existing.length);
    }
    await _persist(profileId, existing);
  }

  Future<void> deleteSession(String profileId, String sessionId) async {
    if (profileId.isEmpty) return;
    final existing = (await loadSessions(profileId)).toList();
    existing.removeWhere((s) => s.id == sessionId);
    await _persist(profileId, existing);
  }

  Future<void> clearAll(String profileId) async {
    if (profileId.isEmpty) return;
    await _persist(profileId, const []);
  }

  Future<void> _persist(
    String profileId,
    List<CoachChatSession> sessions,
  ) async {
    final encoded = jsonEncode(
      sessions.map((s) => s.toJson()).toList(growable: false),
    );
    await TempoRustDb.instance.setSetting(storageKey(profileId), encoded);
  }
}
