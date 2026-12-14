import 'dart:convert';
import 'dart:math' as math;

import 'package:intl/intl.dart';

import 'tempo_rust_db.dart';

enum MealSlot {
  breakfast('Breakfast'),
  lunch('Lunch'),
  dinner('Dinner'),
  snack('Snack');

  final String label;
  const MealSlot(this.label);

  static MealSlot fromKey(String? raw) {
    for (final slot in MealSlot.values) {
      if (slot.name == raw) return slot;
    }
    return MealSlot.lunch;
  }
}

class NutritionEntry {
  final String id;
  final String dateKey; // yyyy-MM-dd
  final String name;
  final String servingLabel;
  final double servings;
  final int calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final MealSlot slot;
  final DateTime loggedAt;

  const NutritionEntry({
    required this.id,
    required this.dateKey,
    required this.name,
    required this.servingLabel,
    required this.servings,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.slot,
    required this.loggedAt,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'dateKey': dateKey,
        'name': name,
        'servingLabel': servingLabel,
        'servings': servings,
        'calories': calories,
        'proteinG': proteinG,
        'carbsG': carbsG,
        'fatG': fatG,
        'slot': slot.name,
        'loggedAt': loggedAt.toIso8601String(),
      };

  factory NutritionEntry.fromJson(Map<String, dynamic> json) {
    return NutritionEntry(
      id: (json['id'] as String?) ?? '',
      dateKey: (json['dateKey'] as String?) ?? TempoRustDb.todayKey(),
      name: (json['name'] as String?) ?? 'Meal',
      servingLabel: (json['servingLabel'] as String?) ?? '1 serving',
      servings: ((json['servings'] as num?) ?? 1.0).toDouble(),
      calories: ((json['calories'] as num?) ?? 0).round(),
      proteinG: ((json['proteinG'] as num?) ?? 0.0).toDouble(),
      carbsG: ((json['carbsG'] as num?) ?? 0.0).toDouble(),
      fatG: ((json['fatG'] as num?) ?? 0.0).toDouble(),
      slot: MealSlot.fromKey(json['slot'] as String?),
      loggedAt: DateTime.tryParse((json['loggedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}

class SavedCustomMeal {
  final String id;
  final String name;
  final String servingLabel;
  final int calories;
  final double proteinG;
  final double carbsG;
  final double fatG;

  const SavedCustomMeal({
    required this.id,
    required this.name,
    required this.servingLabel,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'servingLabel': servingLabel,
        'calories': calories,
        'proteinG': proteinG,
        'carbsG': carbsG,
        'fatG': fatG,
      };

  factory SavedCustomMeal.fromJson(Map<String, dynamic> json) {
    return SavedCustomMeal(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Saved Meal',
      servingLabel: (json['servingLabel'] as String?) ?? '1 serving',
      calories: ((json['calories'] as num?) ?? 0).round(),
      proteinG: ((json['proteinG'] as num?) ?? 0.0).toDouble(),
      carbsG: ((json['carbsG'] as num?) ?? 0.0).toDouble(),
      fatG: ((json['fatG'] as num?) ?? 0.0).toDouble(),
    );
  }
}

class NutritionTargets {
  final int calories;
  final int proteinG;
  final int carbsG;
  final int fatG;

  const NutritionTargets({
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
  });

  static const NutritionTargets defaults = NutritionTargets(
    calories: 2200,
    proteinG: 140,
    carbsG: 245,
    fatG: 70,
  );

  /// Derives sensible starting targets when a user hasn't customized theirs yet.
  factory NutritionTargets.recommendedForWeightKg(double weightKg) {
    if (weightKg <= 30 || weightKg > 250) return defaults;
    final cal = (weightKg * 31.0).round().clamp(1400, 4200);
    final protein = (weightKg * 1.9).round().clamp(75, 260);
    final fat = ((cal * 0.27) / 9.0).round().clamp(40, 140);
    final carbs = (((cal - protein * 4 - fat * 9)) / 4.0).round().clamp(90, 520);
    return NutritionTargets(
      calories: cal,
      proteinG: protein,
      carbsG: carbs,
      fatG: fat,
    );
  }

  Map<String, dynamic> toJson() => {
        'calories': calories,
        'proteinG': proteinG,
        'carbsG': carbsG,
        'fatG': fatG,
      };

  factory NutritionTargets.fromJson(Map<String, dynamic> json) {
    return NutritionTargets(
      calories: ((json['calories'] as num?) ?? defaults.calories)
          .round()
          .clamp(800, 7000),
      proteinG: ((json['proteinG'] as num?) ?? defaults.proteinG)
          .round()
          .clamp(30, 450),
      carbsG: ((json['carbsG'] as num?) ?? defaults.carbsG)
          .round()
          .clamp(20, 900),
      fatG: ((json['fatG'] as num?) ?? defaults.fatG).round().clamp(15, 300),
    );
  }
}

class FastingState {
  final bool isActive;
  final DateTime? startedAt;
  final int targetHours;
  final int completedFasts;
  final int lastCompletedMinutes;

  const FastingState({
    required this.isActive,
    required this.startedAt,
    required this.targetHours,
    required this.completedFasts,
    required this.lastCompletedMinutes,
  });

  static const FastingState initial = FastingState(
    isActive: false,
    startedAt: null,
    targetHours: 16,
    completedFasts: 0,
    lastCompletedMinutes: 0,
  );

  String get protocolLabel {
    final eating = (24 - targetHours).clamp(0, 24);
    if (eating > 0 && targetHours <= 23) {
      return '$targetHours:$eating';
    }
    return '${targetHours}h';
  }

  Duration elapsed([DateTime? now]) {
    if (!isActive || startedAt == null) return Duration.zero;
    final diff = (now ?? DateTime.now()).difference(startedAt!);
    return diff.isNegative ? Duration.zero : diff;
  }

  double progress([DateTime? now]) {
    if (!isActive || startedAt == null || targetHours <= 0) return 0.0;
    final targetSec = targetHours * 3600.0;
    return (elapsed(now).inSeconds / targetSec).clamp(0.0, 1.0);
  }

  DateTime? get targetEndAt =>
      startedAt?.add(Duration(hours: targetHours));

  String stageLabel([DateTime? now]) {
    if (!isActive || startedAt == null) return 'Ready to fast';
    final hrs = elapsed(now).inMinutes / 60.0;
    if (hrs >= targetHours) return 'Goal reached';
    if (hrs >= 16) return 'Deep fat burn';
    if (hrs >= 12) return 'Fat burning';
    if (hrs >= 4) return 'Blood sugar steady';
    return 'Digesting';
  }

  Map<String, dynamic> toJson() => {
        'isActive': isActive,
        'startedAt': startedAt?.toIso8601String(),
        'targetHours': targetHours,
        'completedFasts': completedFasts,
        'lastCompletedMinutes': lastCompletedMinutes,
      };

  factory FastingState.fromJson(Map<String, dynamic> json) {
    return FastingState(
      isActive: (json['isActive'] as bool?) ?? false,
      startedAt: DateTime.tryParse((json['startedAt'] as String?) ?? ''),
      targetHours: ((json['targetHours'] as num?) ?? 16).round().clamp(8, 48),
      completedFasts: ((json['completedFasts'] as num?) ?? 0).round().clamp(0, 99999),
      lastCompletedMinutes:
          ((json['lastCompletedMinutes'] as num?) ?? 0).round().clamp(0, 99999),
    );
  }
}

class DailyNutritionSummary {
  final String dateKey;
  final int calories;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final List<NutritionEntry> entries;
  final int nutritionScore;

  const DailyNutritionSummary({
    required this.dateKey,
    required this.calories,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.entries,
    required this.nutritionScore,
  });

  String get scoreLabel {
    if (entries.isEmpty) return 'No meals yet';
    if (nutritionScore >= 85) return 'Dialed in';
    if (nutritionScore >= 65) return 'On track';
    if (nutritionScore >= 40) return 'Building';
    return 'Getting started';
  }
}

/// 100% offline per-profile Nutrition, Macros, Saved Meals & Intermittent
/// Fasting store backed by [TempoRustDb.getSetting] / [TempoRustDb.setSetting]
/// so all nutrition data travels seamlessly with local profile backups.
class NutritionStoreService {
  NutritionStoreService._();

  static final NutritionStoreService instance = NutritionStoreService._();

  static const int _maxStoredEntries = 1200;

  static String dateKeyFor(DateTime date) =>
      DateFormat('yyyy-MM-dd').format(date);

  String _logsKey(String profileId) => 'nutrition_logs_v1_$profileId';
  String _targetsKey(String profileId) => 'nutrition_targets_v1_$profileId';
  String _savedMealsKey(String profileId) =>
      'nutrition_saved_meals_v1_$profileId';
  String _fastingKey(String profileId) => 'nutrition_fasting_v1_$profileId';

  /// Pure 0–100 adherence score balancing calorie accuracy, protein hit rate,
  /// and carb/fat balance.
  static int computeNutritionScore({
    required int calories,
    required double proteinG,
    required double carbsG,
    required double fatG,
    required NutritionTargets targets,
    required int entryCount,
  }) {
    if (entryCount <= 0 || calories <= 0) return 0;

    // 1. Calorie adherence (40 pts): full credit within +-10% of goal, gentle taper outside
    final calRatio = calories / math.max(1, targets.calories);
    final double calScore;
    if (calRatio <= 1.10) {
      calScore = (calRatio.clamp(0.0, 1.0)) * 40.0;
    } else {
      final over = calRatio - 1.10;
      calScore = (40.0 * (1.0 - over * 1.45)).clamp(8.0, 40.0);
    }

    // 2. Protein hit rate (35 pts): strongest fitness nutrition signal
    final proRatio = (proteinG / math.max(1, targets.proteinG)).clamp(0.0, 1.15);
    final proScore = (math.min(1.0, proRatio) * 35.0);

    // 3. Carbs & Fat balance (25 pts combined)
    final carbRatio = carbsG / math.max(1, targets.carbsG);
    final fatRatio = fatG / math.max(1, targets.fatG);
    final carbPart = carbRatio <= 1.15
        ? math.min(1.0, carbRatio) * 12.5
        : (12.5 * (1.0 - (carbRatio - 1.15) * 1.3)).clamp(2.0, 12.5);
    final fatPart = fatRatio <= 1.15
        ? math.min(1.0, fatRatio) * 12.5
        : (12.5 * (1.0 - (fatRatio - 1.15) * 1.3)).clamp(2.0, 12.5);

    return (calScore + proScore + carbPart + fatPart).round().clamp(1, 100);
  }

  static DailyNutritionSummary summarizeDay({
    required String dateKey,
    required List<NutritionEntry> allEntries,
    required NutritionTargets targets,
  }) {
    final dayEntries = allEntries
        .where((e) => e.dateKey == dateKey)
        .toList()
      ..sort((a, b) => b.loggedAt.compareTo(a.loggedAt));

    var cal = 0;
    var pro = 0.0;
    var carb = 0.0;
    var fat = 0.0;
    for (final e in dayEntries) {
      cal += e.calories;
      pro += e.proteinG;
      carb += e.carbsG;
      fat += e.fatG;
    }

    final score = computeNutritionScore(
      calories: cal,
      proteinG: pro,
      carbsG: carb,
      fatG: fat,
      targets: targets,
      entryCount: dayEntries.length,
    );

    return DailyNutritionSummary(
      dateKey: dateKey,
      calories: cal,
      proteinG: pro,
      carbsG: carb,
      fatG: fat,
      entries: dayEntries,
      nutritionScore: score,
    );
  }

  Future<List<NutritionEntry>> loadAllEntries(String profileId) async {
    final raw = await TempoRustDb.instance.getSetting(_logsKey(profileId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => NutritionEntry.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> _saveAllEntries(
    String profileId,
    List<NutritionEntry> entries,
  ) async {
    final trimmed = entries.length > _maxStoredEntries
        ? entries.sublist(entries.length - _maxStoredEntries)
        : entries;
    await TempoRustDb.instance.setSetting(
      _logsKey(profileId),
      jsonEncode(trimmed.map((e) => e.toJson()).toList()),
    );
  }

  Future<NutritionEntry> addEntry(
    String profileId,
    NutritionEntry entry,
  ) async {
    final existing = List<NutritionEntry>.from(await loadAllEntries(profileId));
    existing.add(entry);
    await _saveAllEntries(profileId, existing);
    return entry;
  }

  Future<void> deleteEntry(String profileId, String entryId) async {
    final existing = List<NutritionEntry>.from(await loadAllEntries(profileId));
    existing.removeWhere((e) => e.id == entryId);
    await _saveAllEntries(profileId, existing);
  }

  Future<NutritionTargets> loadTargets(
    String profileId, {
    double fallbackWeightKg = 0,
  }) async {
    final raw = await TempoRustDb.instance.getSetting(_targetsKey(profileId));
    if (raw != null && raw.isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return NutritionTargets.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return NutritionTargets.recommendedForWeightKg(fallbackWeightKg);
  }

  Future<void> saveTargets(String profileId, NutritionTargets targets) async {
    await TempoRustDb.instance.setSetting(
      _targetsKey(profileId),
      jsonEncode(targets.toJson()),
    );
  }

  Future<List<SavedCustomMeal>> loadSavedMeals(String profileId) async {
    final raw =
        await TempoRustDb.instance.getSetting(_savedMealsKey(profileId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      return decoded
          .whereType<Map>()
          .map((m) => SavedCustomMeal.fromJson(Map<String, dynamic>.from(m)))
          .toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> saveCustomMeal(String profileId, SavedCustomMeal meal) async {
    final existing =
        List<SavedCustomMeal>.from(await loadSavedMeals(profileId));
    existing.removeWhere((m) => m.id == meal.id);
    existing.insert(0, meal);
    await TempoRustDb.instance.setSetting(
      _savedMealsKey(profileId),
      jsonEncode(existing.map((m) => m.toJson()).toList()),
    );
  }

  Future<void> deleteSavedMeal(String profileId, String mealId) async {
    final existing =
        List<SavedCustomMeal>.from(await loadSavedMeals(profileId));
    existing.removeWhere((m) => m.id == mealId);
    await TempoRustDb.instance.setSetting(
      _savedMealsKey(profileId),
      jsonEncode(existing.map((m) => m.toJson()).toList()),
    );
  }

  Future<FastingState> loadFasting(String profileId) async {
    final raw = await TempoRustDb.instance.getSetting(_fastingKey(profileId));
    if (raw == null || raw.isEmpty) return FastingState.initial;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return FastingState.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return FastingState.initial;
  }

  Future<FastingState> startFast(
    String profileId, {
    required int targetHours,
    DateTime? startedAt,
  }) async {
    final prev = await loadFasting(profileId);
    final next = FastingState(
      isActive: true,
      startedAt: startedAt ?? DateTime.now(),
      targetHours: targetHours.clamp(8, 48),
      completedFasts: prev.completedFasts,
      lastCompletedMinutes: prev.lastCompletedMinutes,
    );
    await TempoRustDb.instance.setSetting(
      _fastingKey(profileId),
      jsonEncode(next.toJson()),
    );
    return next;
  }

  Future<FastingState> updateFastingTarget(
    String profileId,
    int targetHours,
  ) async {
    final prev = await loadFasting(profileId);
    final next = FastingState(
      isActive: prev.isActive,
      startedAt: prev.startedAt,
      targetHours: targetHours.clamp(8, 48),
      completedFasts: prev.completedFasts,
      lastCompletedMinutes: prev.lastCompletedMinutes,
    );
    await TempoRustDb.instance.setSetting(
      _fastingKey(profileId),
      jsonEncode(next.toJson()),
    );
    return next;
  }

  Future<FastingState> endFast(String profileId, {DateTime? endedAt}) async {
    final prev = await loadFasting(profileId);
    final elapsedMins = prev.elapsed(endedAt).inMinutes;
    final countsAsCompleted =
        prev.isActive && elapsedMins >= (prev.targetHours * 60 * 0.75).round();
    final next = FastingState(
      isActive: false,
      startedAt: null,
      targetHours: prev.targetHours,
      completedFasts: prev.completedFasts + (countsAsCompleted ? 1 : 0),
      lastCompletedMinutes:
          elapsedMins > 0 ? elapsedMins : prev.lastCompletedMinutes,
    );
    await TempoRustDb.instance.setSetting(
      _fastingKey(profileId),
      jsonEncode(next.toJson()),
    );
    return next;
  }

  Future<DailyNutritionSummary> loadDaySummary(
    String profileId,
    String dateKey, {
    double fallbackWeightKg = 0,
  }) async {
    final results = await Future.wait([
      loadAllEntries(profileId),
      loadTargets(profileId, fallbackWeightKg: fallbackWeightKg),
    ]);
    return summarizeDay(
      dateKey: dateKey,
      allEntries: results[0] as List<NutritionEntry>,
      targets: results[1] as NutritionTargets,
    );
  }
}
