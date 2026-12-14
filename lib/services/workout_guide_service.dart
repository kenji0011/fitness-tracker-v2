import '../data/workout_guide_catalog_data.dart';
import '../models/workout_guide_entry.dart';
import 'muscle_recovery_service.dart';

/// Offline catalog, search, alias resolver, and muscle-mapping service backed by
/// the 302-exercise `bryllim/workout-guide` library.
class WorkoutGuideService {
  WorkoutGuideService._();

  /// All 302 curated exercises (compile-time constant list; zero startup I/O).
  static List<WorkoutGuideEntry> get all => kWorkoutGuideCatalog;

  static final Map<String, WorkoutGuideEntry> _bySlug = {
    for (final e in kWorkoutGuideCatalog) e.slug: e,
  };

  static final Map<String, WorkoutGuideEntry> _byId = {
    for (final e in kWorkoutGuideCatalog) e.id: e,
  };

  static final Map<String, WorkoutGuideEntry> _byNormalizedName = {
    for (final e in kWorkoutGuideCatalog) normalizeSearchText(e.name): e,
  };

  /// Explicit aliases bridging Tempo's legacy built-in exercise names to exact
  /// `workout-guide` slugs.
  static const Map<String, String> _nameAliases = <String, String>{
    'ab wheel rollout': 'ab-wheel',
    'ab wheel rollouts': 'ab-wheel',
    'alternating dumbbell lunges': 'forward-lunge',
    'barbell back squat': 'squat',
    'barbell bench press': 'bench-press',
    'barbell conventional deadlift': 'deadlift',
    'barbell deadlift': 'deadlift',
    'barbell deadlift glutes': 'deadlift',
    'barbell dumbbell bicep curls': 'bicep-curl',
    'barbell dumbbell shrugs': 'shrug',
    'barbell good mornings': 'good-morning',
    'barbell overhead press': 'overhead-press',
    'barbell pendlay rows': 'pendlay-row',
    'barbell romanian deadlift': 'romanian-deadlift',
    'barbell squat': 'squat',
    'box step up': 'step-up',
    'box step ups': 'step-up',
    'cable bicep curls': 'cable-curl',
    'cable crossover': 'cable-fly',
    'cable crunches': 'cable-crunch',
    'cable woodchopper': 'cable-woodchop',
    'calf press': 'leg-press-calf-raise',
    'close grip barbell bench press': 'close-grip-bench-press',
    'dumbbell bicep curls': 'bicep-curl',
    'dumbbell cable lateral raises': 'lateral-raise',
    'dumbbell flyes': 'dumbbell-fly',
    'dumbbell front raises': 'front-raise',
    'dumbbell lateral raises': 'lateral-raise',
    'dumbbell romanian deadlift': 'dumbbell-romanian-deadlift',
    'farmer s carries': 'farmer-carry',
    'farmer s walk': 'farmer-carry',
    'farmers carries': 'farmer-carry',
    'farmers walk': 'farmer-carry',
    'forearm plank': 'plank',
    'heavy dumbbell shrugs': 'dumbbell-shrug',
    'heavy kettlebell swing': 'kettlebell-swing',
    'heavy kettlebell swings': 'kettlebell-swing',
    'incline barbell press': 'incline-bench-press',
    'incline dumbbell bench press': 'incline-dumbbell-press',
    'light dumbbell romanian deadlift': 'dumbbell-romanian-deadlift',
    'light dumbbell shoulder press': 'dumbbell-shoulder-press',
    'lightweight barbell squats': 'squat',
    'lunges': 'forward-lunge',
    'machine lat pulldown': 'lat-pulldown',
    'plank holds': 'plank',
    'pull ups chin ups': 'pull-up',
    'push ups': 'push-up',
    'reverse crunches': 'reverse-crunch',
    'seated cable row': 'seated-row',
    'seated cable rows': 'seated-row',
    'single arm dumbbell rows': 'one-arm-dumbbell-row',
    'stairmaster climbing': 'stair-climber',
    'stair master climbing': 'stair-climber',
    'triceps dumbbell kickbacks': 'tricep-kickback',
    'triceps pushdowns': 'tricep-pushdown',
    'tricep pushdowns': 'tricep-pushdown',
    'weighted dips': 'weighted-dip',
    'weighted pull ups': 'weighted-pull-up',
  };

  /// Clean, Tempo-aligned muscle filter buckets for the exercise browser.
  static const List<String> filterBuckets = <String>[
    'All',
    'Chest',
    'Back',
    'Shoulders',
    'Arms',
    'Core',
    'Legs',
    'Stretches',
  ];

  /// Distinct equipment options sorted by popularity / familiarity.
  static final List<String> equipmentOptions = <String>[
    'All',
    'Barbell',
    'Dumbbell',
    'Bodyweight',
    'Cable',
    'Machine',
    'Kettlebell',
    'Resistance Band',
    'Pull-up Bar',
    'Cardio',
    'Bench',
    'Plate',
    'Stability Ball',
  ];

  /// Diacritic- and punctuation-insensitive normalizer matching
  /// `@bryllim/workout-guide`'s `normalizeSearchText`.
  static String normalizeSearchText(String value) {
    final lower = value
        .toLowerCase()
        .replaceAll('\u2019', "'")
        .replaceAll('\u2018', "'")
        .replaceAll('&', ' and ');
    return lower
        .replaceAll(RegExp(r'[^a-z0-9]+'), ' ')
        .trim()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Direct lookup by `slug` or `id` (e.g. `'bench-press'` or `'exercise-bench-press'`).
  static WorkoutGuideEntry? getBySlugOrId(String? slugOrId) {
    if (slugOrId == null || slugOrId.isEmpty) return null;
    final trimmed = slugOrId.trim();
    return _bySlug[trimmed] ?? _byId[trimmed];
  }

  /// Resolves an arbitrary exercise name (from built-in workouts, journeys,
  /// custom routines, or historical records) to a [WorkoutGuideEntry], if any.
  static WorkoutGuideEntry? matchByName(String? name, {String? guideSlug}) {
    final directSlug = getBySlugOrId(guideSlug);
    if (directSlug != null) return directSlug;
    if (name == null || name.trim().isEmpty) return null;

    final norm = normalizeSearchText(name);
    if (norm.isEmpty) return null;

    // 1. Exact normalized match
    final exact = _byNormalizedName[norm];
    if (exact != null) return exact;

    // 2. Curated alias match
    final aliasSlug = _nameAliases[norm];
    if (aliasSlug != null) {
      final aliased = _bySlug[aliasSlug];
      if (aliased != null) return aliased;
    }

    // 3. Common plural/singular adjustments (-es, -s, triceps -> tricep)
    final candidates = <String>[];
    if (norm.endsWith('es') && norm.length > 3) {
      candidates.add(norm.substring(0, norm.length - 2));
    }
    if (norm.endsWith('s') && norm.length > 2) {
      candidates.add(norm.substring(0, norm.length - 1));
    }
    if (norm.contains('triceps')) {
      candidates.add(norm.replaceAll('triceps', 'tricep'));
    }
    if (norm.contains('biceps')) {
      candidates.add(norm.replaceAll('biceps', 'bicep'));
    }
    // Try stripping leading modifier like "barbell " or "bodyweight "
    for (final prefix in const ['barbell ', 'heavy ', 'light ']) {
      if (norm.startsWith(prefix)) {
        final stripped = norm.substring(prefix.length);
        candidates.add(stripped);
        if (stripped.endsWith('s') && stripped.length > 2) {
          candidates.add(stripped.substring(0, stripped.length - 1));
        }
      }
    }

    for (final c in candidates) {
      final hit = _byNormalizedName[c] ?? _bySlug[_nameAliases[c]];
      if (hit != null) return hit;
    }

    return null;
  }

  /// Multi-token search & filter over all 302 exercises.
  static List<WorkoutGuideEntry> search({
    String query = '',
    String? muscleBucket,
    String? primaryMuscle,
    String? equipment,
    WorkoutGuideExerciseType? exerciseType,
    bool? isStretch,
  }) {
    final normQuery = normalizeSearchText(query);
    final tokens = normQuery.isEmpty ? const <String>[] : normQuery.split(' ');
    final normEquip =
        equipment != null && equipment != 'All' ? normalizeSearchText(equipment) : null;
    final normPrimary = primaryMuscle != null && primaryMuscle != 'All'
        ? normalizeSearchText(primaryMuscle)
        : null;

    return kWorkoutGuideCatalog.where((entry) {
      if (isStretch != null && entry.isStretch != isStretch) return false;
      if (exerciseType != null && entry.exerciseType != exerciseType) {
        return false;
      }
      if (normEquip != null && normalizeSearchText(entry.equipment) != normEquip) {
        return false;
      }
      if (normPrimary != null &&
          normalizeSearchText(entry.primaryMuscle) != normPrimary) {
        return false;
      }
      if (muscleBucket != null &&
          muscleBucket != 'All' &&
          !matchesFilterBucket(entry, muscleBucket)) {
        return false;
      }
      if (tokens.isEmpty) return true;
      final searchable = normalizeSearchText([
        entry.name,
        entry.equipment,
        entry.primaryMuscle,
        ...entry.secondaryMuscles,
        if (entry.isStretch) 'stretch mobility',
      ].join(' '));
      return tokens.every(searchable.contains);
    }).toList();
  }

  /// Maps Tempo's UI filter chip (`Chest`, `Back`, `Arms`, `Legs`, `Stretches`, …)
  /// against a catalog entry's primary muscle / stretch flag.
  static bool matchesFilterBucket(WorkoutGuideEntry entry, String bucket) {
    return switch (bucket) {
      'All' => true,
      'Stretches' => entry.isStretch || entry.primaryMuscle == 'Mobility',
      'Chest' => entry.primaryMuscle == 'Chest',
      'Back' => const {'Back', 'Lats', 'Upper Back', 'Lower Back', 'Posterior Chain'}
          .contains(entry.primaryMuscle),
      'Shoulders' =>
          entry.primaryMuscle == 'Shoulders' || entry.primaryMuscle == 'Rear Delts',
      'Arms' => const {'Biceps', 'Triceps', 'Forearms'}.contains(entry.primaryMuscle),
      'Core' => entry.primaryMuscle == 'Core',
      'Legs' => const {
          'Legs',
          'Quads',
          'Hamstrings',
          'Glutes',
          'Calves',
          'Adductors',
          'Hips',
          'Posterior Chain',
        }.contains(entry.primaryMuscle),
      _ => normalizeSearchText(entry.primaryMuscle) == normalizeSearchText(bucket),
    };
  }

  /// Converts a `workout-guide` muscle string into one or more Tempo
  /// [MuscleGroup] enum values for recovery heat & anatomy focus.
  static List<MuscleGroup> mapMuscleLabel(String label) {
    return switch (label.toLowerCase().trim()) {
      'chest' => const [MuscleGroup.chest],
      'shoulders' || 'rear delts' => const [MuscleGroup.shoulders],
      'biceps' => const [MuscleGroup.biceps],
      'triceps' => const [MuscleGroup.triceps],
      'forearms' || 'grip' => const [MuscleGroup.forearms],
      'core' => const [MuscleGroup.abs],
      'back' || 'lats' || 'upper back' || 'lower back' => const [MuscleGroup.back],
      'quads' => const [MuscleGroup.quads],
      'hamstrings' => const [MuscleGroup.hamstrings],
      'glutes' || 'hips' => const [MuscleGroup.glutes],
      'calves' => const [MuscleGroup.calves],
      'adductors' || 'groin' => const [MuscleGroup.quads, MuscleGroup.glutes],
      'legs' => const [MuscleGroup.quads, MuscleGroup.glutes, MuscleGroup.hamstrings],
      'posterior chain' => const [
          MuscleGroup.back,
          MuscleGroup.hamstrings,
          MuscleGroup.glutes,
        ],
      'cardio' => const [MuscleGroup.quads, MuscleGroup.calves],
      'mobility' => const [MuscleGroup.abs, MuscleGroup.back],
      _ => const [],
    };
  }

  /// Builds a rich [ExerciseMuscleProfile] from a [WorkoutGuideEntry], preserving
  /// compound primary pairings (e.g., squat/lunge quad+glute primacy).
  static ExerciseMuscleProfile muscleProfileForEntry(WorkoutGuideEntry entry) {
    final primary = <MuscleGroup>[];
    void addPrimary(MuscleGroup m) {
      if (!primary.contains(m)) primary.add(m);
    }

    for (final m in mapMuscleLabel(entry.primaryMuscle)) {
      addPrimary(m);
    }

    // Compound lower-body patterns (squat, lunge, leg press) primarily load
    // both Quads and Glutes.
    final slug = entry.slug;
    if (primary.contains(MuscleGroup.quads) &&
        entry.secondaryMuscles.any((s) => s.toLowerCase() == 'glutes') &&
        (slug.contains('squat') ||
            slug.contains('lunge') ||
            slug.contains('leg-press'))) {
      addPrimary(MuscleGroup.glutes);
    }

    final secondary = <MuscleGroup>[];
    for (final label in entry.secondaryMuscles) {
      for (final m in mapMuscleLabel(label)) {
        if (!primary.contains(m) && !secondary.contains(m)) {
          secondary.add(m);
        }
      }
    }

    if (primary.isEmpty) {
      primary.add(MuscleGroup.abs);
    }

    return ExerciseMuscleProfile(primary: primary, secondary: secondary);
  }
}
