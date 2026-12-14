import 'dart:convert';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../data/exercise_data2.dart';
import '../models/workout_guide_entry.dart';
import '../models/workout_model.dart';
import '../services/active_profile_provider.dart';
import '../services/tempo_rust_db.dart';
import '../services/workout_guide_service.dart';
import '../theme/app_colors.dart';
import '../widgets/hyperos_dropdown_menu.dart';
import '../widgets/ios_stretch_sheet.dart';
import '../widgets/liquid_glass_surface.dart';
import '../widgets/tempo_sliver_header.dart';
import '../widgets/tempo_toast.dart';
import '../widgets/workout_guide_pose_player.dart';

/// Persistence helper for user-created Custom Workouts (stored per profile in
/// local SQLite settings with zero schema migration required).
class CustomWorkoutsStore {
  static String _key(String profileId) => 'custom_workouts_v1_$profileId';

  static const List<String> presetFolders = [
    'Push / Pull / Legs',
    'Upper / Lower',
    'Full Body',
    'Cardio & Core',
  ];

  static String? normalizeFolder(String? raw) {
    final trimmed = raw?.trim() ?? '';
    return trimmed.isEmpty ? null : trimmed;
  }

  static List<String> collectFolders(List<Workout> workouts) {
    final seen = <String>{};
    final result = <String>[];
    for (final w in workouts) {
      final f = normalizeFolder(w.folder);
      if (f != null && seen.add(f.toLowerCase())) {
        result.add(f);
      }
    }
    return result;
  }

  static Future<List<Workout>> load(String profileId) async {
    final raw = await TempoRustDb.instance.getSetting(_key(profileId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return const [];
      final catalog = _allCatalogExercises();
      final results = <Workout>[];
      for (final item in decoded) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final exNames = (map['exerciseNames'] as List? ?? const [])
            .map((e) => e.toString())
            .toList();
        final exList = <Exercise>[];
        for (final name in exNames) {
          final match = catalog[name.toLowerCase()] ??
              WorkoutGuideService.matchByName(name)?.toExercise();
          if (match != null) {
            exList.add(match);
          } else {
            exList.add(
              Exercise(
                name: name,
                baseCaloriesPerMinute: 7,
                duration: 45,
                description: 'Custom workout exercise.',
              ),
            );
          }
        }
        if (exList.isEmpty) continue;
        final mins = (exList.fold<int>(0, (s, e) => s + e.duration) / 60)
            .ceil()
            .clamp(5, 180);
        results.add(
          Workout(
            id: (map['id'] ?? 'custom_${results.length}').toString(),
            title: (map['title'] ?? 'Custom Routine').toString(),
            duration: '$mins min',
            exercises: '${exList.length} exercises',
            level: (map['level'] ?? 'Custom').toString(),
            bodyFocus: (map['bodyFocus'] ?? 'Full Body').toString(),
            videoAsset: '',
            thumbnailAsset: 'assets/defaultVid.jpg',
            exerciseList: exList,
            journeyName: 'Custom',
            folder: normalizeFolder(map['folder']?.toString()),
          ),
        );
      }
      return results;
    } catch (_) {
      return const [];
    }
  }

  static Future<void> save(String profileId, List<Workout> workouts) async {
    final encoded = jsonEncode(
      workouts
          .map(
            (w) => {
              'id': w.id,
              'title': w.title,
              'level': w.level,
              'bodyFocus': w.bodyFocus,
              if (normalizeFolder(w.folder) != null)
                'folder': normalizeFolder(w.folder),
              'exerciseNames': w.exerciseList.map((e) => e.name).toList(),
            },
          )
          .toList(),
    );
    await TempoRustDb.instance.setSetting(_key(profileId), encoded);
  }

  static Map<String, Exercise> _allCatalogExercises() {
    final map = <String, Exercise>{};
    for (final entry in WorkoutGuideService.all) {
      map[entry.name.toLowerCase()] = entry.toExercise();
    }
    for (final w in exerciseWorkouts) {
      for (final ex in w.exerciseList) {
        map.putIfAbsent(ex.name.toLowerCase(), () => ex);
      }
    }
    return map;
  }
}

class _BuilderCatalogItem {
  final Exercise exercise;
  final WorkoutGuideEntry? guideEntry;

  const _BuilderCatalogItem({
    required this.exercise,
    required this.guideEntry,
  });

  String get key => guideEntry?.slug ?? exercise.name.toLowerCase();
}

/// Minimal, streamlined Custom Workout builder:
/// - Compact routine card (Name + Focus & Folder sheet pickers — zero stacked chip walls)
/// - Live removable selected-exercises strip whenever exercises are picked
/// - Single search + equipment filter button + 1 clean muscle strip
/// - Pinned bottom Save bar (always 1 tap away)
class CustomWorkoutBuilderScreen extends StatefulWidget {
  final Workout? existing;

  const CustomWorkoutBuilderScreen({super.key, this.existing});

  @override
  State<CustomWorkoutBuilderScreen> createState() =>
      _CustomWorkoutBuilderScreenState();
}

class _CustomWorkoutBuilderScreenState
    extends State<CustomWorkoutBuilderScreen> {
  static const List<String> _focusOptions = [
    'Full Body',
    'Chest',
    'Back',
    'Shoulders',
    'Arms',
    'Abs',
    'Legs',
  ];

  final _titleCtrl = TextEditingController();
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _focusAnchorKey = GlobalKey();
  final _folderAnchorKey = GlobalKey();
  final _equipmentAnchorKey = GlobalKey();
  bool _searchFocused = false;
  String _bodyFocus = 'Full Body';
  String? _selectedFolder;
  String _query = '';
  String _selectedMuscleBucket = 'All';
  String _selectedEquipment = 'All';
  String? _expandedPreviewKey;
  final List<Exercise> _selected = [];
  late final List<_BuilderCatalogItem> _catalog;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final uniqueByKey = <String, _BuilderCatalogItem>{};
    final seenSlugs = <String>{};

    for (final entry in WorkoutGuideService.all) {
      seenSlugs.add(entry.slug);
      uniqueByKey[entry.name.toLowerCase()] = _BuilderCatalogItem(
        exercise: entry.toExercise(),
        guideEntry: entry,
      );
    }

    for (final w in exerciseWorkouts) {
      for (final ex in w.exerciseList) {
        final matched = ex.guideEntry;
        if (matched != null && seenSlugs.contains(matched.slug)) continue;
        uniqueByKey.putIfAbsent(
          ex.name.toLowerCase(),
          () => _BuilderCatalogItem(exercise: ex, guideEntry: matched),
        );
      }
    }

    _catalog = uniqueByKey.values.toList()
      ..sort((a, b) => a.exercise.name.compareTo(b.exercise.name));

    if (widget.existing != null) {
      _titleCtrl.text = widget.existing!.title;
      _bodyFocus = _focusOptions.contains(widget.existing!.bodyFocus)
          ? widget.existing!.bodyFocus
          : 'Full Body';
      _selectedFolder =
          CustomWorkoutsStore.normalizeFolder(widget.existing!.folder);
      _selected.addAll(widget.existing!.exerciseList);
    }
    _searchFocus.addListener(_onSearchFocusChanged);
  }

  void _onSearchFocusChanged() {
    if (_searchFocus.hasFocus != _searchFocused && mounted) {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    }
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchFocus.dispose();
    _titleCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  int get _estimatedMinutes => _selected.isEmpty
      ? 0
      : (_selected.fold<int>(0, (s, e) => s + e.duration) / 60)
          .ceil()
          .clamp(5, 180);

  List<_BuilderCatalogItem> get _filteredCatalog {
    final normQuery = WorkoutGuideService.normalizeSearchText(_query);
    final tokens = normQuery.isEmpty ? const <String>[] : normQuery.split(' ');
    final normEquip = _selectedEquipment == 'All'
        ? null
        : WorkoutGuideService.normalizeSearchText(_selectedEquipment);

    return _catalog.where((item) {
      final entry = item.guideEntry;
      if (_selectedMuscleBucket != 'All') {
        if (entry != null) {
          if (!WorkoutGuideService.matchesFilterBucket(
            entry,
            _selectedMuscleBucket,
          )) {
            return false;
          }
        } else {
          final bucket = _selectedMuscleBucket.toLowerCase();
          final hay = '${item.exercise.name} ${item.exercise.description}'
              .toLowerCase();
          if (!hay.contains(bucket)) return false;
        }
      }

      if (normEquip != null) {
        if (entry == null) return false;
        if (WorkoutGuideService.normalizeSearchText(entry.equipment) !=
            normEquip) {
          return false;
        }
      }

      if (tokens.isEmpty) return true;
      final searchable = WorkoutGuideService.normalizeSearchText([
        item.exercise.name,
        item.exercise.description,
        if (entry != null) ...[
          entry.equipment,
          entry.primaryMuscle,
          ...entry.secondaryMuscles,
          if (entry.isStretch) 'stretch mobility',
        ],
      ].join(' '));
      return tokens.every(searchable.contains);
    }).toList();
  }

  bool _isPicked(Exercise ex) =>
      _selected.any((s) => s.name.toLowerCase() == ex.name.toLowerCase());

  void _toggleExercise(Exercise ex) {
    HapticFeedback.selectionClick();
    setState(() {
      final idx = _selected
          .indexWhere((s) => s.name.toLowerCase() == ex.name.toLowerCase());
      if (idx >= 0) {
        _selected.removeAt(idx);
      } else {
        _selected.add(ex);
      }
    });
  }

  void _toggleInlinePreview(String itemKey) {
    HapticFeedback.selectionClick();
    setState(() {
      _expandedPreviewKey = _expandedPreviewKey == itemKey ? null : itemKey;
    });
  }

  void _clearCatalogFilters() {
    HapticFeedback.selectionClick();
    _searchCtrl.clear();
    setState(() {
      _query = '';
      _selectedMuscleBucket = 'All';
      _selectedEquipment = 'All';
    });
  }

  static const String _newFolderSentinel = '__new_folder__';

  Future<void> _openFocusPicker() async {
    HapticFeedback.selectionClick();
    final chosen = await showHyperOsDropdownMenu<String>(
      context: context,
      rowKey: _focusAnchorKey,
      alignLeft: true,
      width: 196,
      selectedValue: _bodyFocus,
      options: _focusOptions
          .map((opt) => HyperOsDropdownOption<String>(value: opt, label: opt))
          .toList(),
    );
    if (chosen != null && mounted) {
      HapticFeedback.selectionClick();
      setState(() => _bodyFocus = chosen);
    }
  }

  Future<void> _openFolderPicker() async {
    HapticFeedback.selectionClick();
    final current = _selectedFolder ?? '';
    final options = <HyperOsDropdownOption<String>>[
      const HyperOsDropdownOption<String>(value: '', label: 'None'),
      ...CustomWorkoutsStore.presetFolders.map(
        (folder) =>
            HyperOsDropdownOption<String>(value: folder, label: folder),
      ),
      if (current.isNotEmpty &&
          !CustomWorkoutsStore.presetFolders.contains(current))
        HyperOsDropdownOption<String>(value: current, label: current),
      const HyperOsDropdownOption<String>(
        value: _newFolderSentinel,
        label: '+ New folder...',
      ),
    ];

    final chosen = await showHyperOsDropdownMenu<String>(
      context: context,
      rowKey: _folderAnchorKey,
      alignLeft: false,
      width: 224,
      selectedValue: current,
      options: options,
    );
    if (chosen == null || !mounted) return;

    if (chosen == _newFolderSentinel) {
      final created = await _promptNewFolderName();
      if (created != null && mounted) {
        HapticFeedback.selectionClick();
        setState(() {
          _selectedFolder = CustomWorkoutsStore.normalizeFolder(created);
        });
      }
      return;
    }

    HapticFeedback.selectionClick();
    setState(() {
      _selectedFolder = CustomWorkoutsStore.normalizeFolder(chosen);
    });
  }

  Future<String?> _promptNewFolderName() async {
    final c = AppColors.of(context, listen: false);
    final customCtrl = TextEditingController(
      text: (_selectedFolder != null &&
              !CustomWorkoutsStore.presetFolders.contains(_selectedFolder))
          ? _selectedFolder!
          : '',
    );
    final result = await showTempoSheet<String>(
      context: context,
      backgroundColor: c.card,
      borderRadius: 26,
      showDragHandle: true,
      builder: (ctx) {
        final mc = AppColors.of(ctx);
        final bottomPad = MediaQuery.paddingOf(ctx).bottom;
        final insetBottom = MediaQuery.viewInsetsOf(ctx).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(
            20,
            6,
            20,
            bottomPad + insetBottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'New folder',
                style: TextStyle(
                  color: mc.textPrimary,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.3,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      height: 44,
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      decoration: BoxDecoration(
                        color: mc.searchBg,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: mc.cardBorder, width: 0.9),
                      ),
                      alignment: Alignment.center,
                      child: TextField(
                        controller: customCtrl,
                        autofocus: true,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (val) =>
                            Navigator.of(ctx).pop(val.trim()),
                        style: TextStyle(
                          color: mc.textPrimary,
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                        ),
                        decoration: InputDecoration(
                          hintText: 'Folder name',
                          hintStyle: TextStyle(color: mc.textHint),
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          disabledBorder: InputBorder.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  TempoLiquidButton(
                    primary: true,
                    height: 44,
                    borderRadius: 14,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    onPressed: () =>
                        Navigator.of(ctx).pop(customCtrl.text.trim()),
                    child: const Text(
                      'Set',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
    customCtrl.dispose();
    return result;
  }

  Future<void> _openEquipmentPicker() async {
    HapticFeedback.selectionClick();
    final chosen = await showHyperOsDropdownMenu<String>(
      context: context,
      rowKey: _equipmentAnchorKey,
      alignLeft: false,
      width: 204,
      selectedValue: _selectedEquipment,
      options: WorkoutGuideService.equipmentOptions
          .map(
            (eq) => HyperOsDropdownOption<String>(
              value: eq,
              label: eq == 'All' ? 'All equipment' : eq,
            ),
          )
          .toList(),
    );
    if (chosen != null && mounted) {
      HapticFeedback.selectionClick();
      setState(() => _selectedEquipment = chosen);
    }
  }

  Future<void> _saveRoutine() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      showTempoToast(context, 'Enter a workout name', isError: true);
      return;
    }
    if (_selected.isEmpty) {
      showTempoToast(context, 'Pick at least one exercise', isError: true);
      return;
    }

    final pid = context.read<ActiveProfileProvider>().activeProfileId;
    if (pid == null) return;

    setState(() => _saving = true);
    final current = await CustomWorkoutsStore.load(pid);
    final mins = _estimatedMinutes;
    final resolvedFolder = CustomWorkoutsStore.normalizeFolder(_selectedFolder);

    final newWorkout = Workout(
      id: widget.existing?.id ??
          'custom_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      duration: '$mins min',
      exercises: '${_selected.length} exercises',
      level: 'Custom',
      bodyFocus: _bodyFocus,
      videoAsset: '',
      thumbnailAsset: 'assets/defaultVid.jpg',
      exerciseList: List<Exercise>.from(_selected),
      journeyName: 'Custom',
      folder: resolvedFolder,
    );

    final updated = List<Workout>.from(current);
    final existingIdx = updated.indexWhere((w) => w.id == newWorkout.id);
    if (existingIdx >= 0) {
      updated[existingIdx] = newWorkout;
    } else {
      updated.insert(0, newWorkout);
    }

    await CustomWorkoutsStore.save(pid, updated);
    if (mounted) {
      showTempoToast(context, 'Custom workout saved');
      Navigator.of(context).pop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final filtered = _filteredCatalog;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final hasActiveFilters = _query.trim().isNotEmpty ||
        _selectedMuscleBucket != 'All' ||
        _selectedEquipment != 'All';
    final equipFiltered = _selectedEquipment != 'All';

    return Scaffold(
      backgroundColor: c.scaffold,
      body: Stack(
        children: [
          CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(
              parent: BouncingScrollPhysics(),
            ),
            slivers: [
              TempoSliverHeader(
                title:
                    widget.existing == null ? 'Custom Workout' : 'Edit Workout',
                showBackButton: true,
                actions: [
                  TempoHeaderAction(
                    tooltip: 'Save',
                    onPressed: _saving ? () {} : _saveRoutine,
                    icon: Icon(
                      CupertinoIcons.checkmark_alt,
                      size: 22,
                      color: c.accent,
                    ),
                  ),
                ],
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                sliver: SliverList.list(
                  children: [
                    // 1. Minimal Routine Card: Name + Inline Focus & Folder Pickers
                    AppleCard(
                      borderRadius: 22,
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Routine name',
                            style: TextStyle(
                              color: c.textTertiary,
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.2,
                            ),
                          ),
                          TextField(
                            controller: _titleCtrl,
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.3,
                            ),
                            decoration: InputDecoration(
                              hintText: 'Name your routine',
                              hintStyle: TextStyle(
                                color: c.textHint,
                                fontWeight: FontWeight.w500,
                              ),
                              isDense: true,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                vertical: 8,
                              ),
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                            ),
                          ),
                          Divider(height: 12, color: c.divider),
                          const SizedBox(height: 2),
                          Row(
                            children: [
                              Expanded(
                                child: KeyedSubtree(
                                  key: _focusAnchorKey,
                                  child: _CompactMetaSelector(
                                    icon: Icons.track_changes_rounded,
                                    label: _bodyFocus,
                                    active: _bodyFocus != 'Full Body',
                                    onTap: _openFocusPicker,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: KeyedSubtree(
                                  key: _folderAnchorKey,
                                  child: _CompactMetaSelector(
                                    icon: CupertinoIcons.folder,
                                    label: _selectedFolder ?? 'Folder',
                                    active: _selectedFolder != null,
                                    onTap: _openFolderPicker,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),

                    // 2. Live Selected Exercises Strip (only when exercises are picked)
                    if (_selected.isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Row(
                        children: [
                          Text(
                            'Selected (${_selected.length}) · ~$_estimatedMinutes min',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const Spacer(),
                          GestureDetector(
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selected.clear());
                            },
                            child: Text(
                              'Clear',
                              style: TextStyle(
                                color: c.textTertiary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SizedBox(
                        height: 32,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          itemCount: _selected.length,
                          separatorBuilder: (_, __) => const SizedBox(width: 6),
                          itemBuilder: (_, idx) {
                            final ex = _selected[idx];
                            return GestureDetector(
                              onTap: () => _toggleExercise(ex),
                              child: Container(
                                padding: const EdgeInsets.only(
                                  left: 11,
                                  right: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: c.accentSoft,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: c.accent.withValues(alpha: 0.35),
                                    width: 0.8,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      ex.name,
                                      style: TextStyle(
                                        color: c.isDark
                                            ? c.accent
                                            : c.textPrimary,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    const SizedBox(width: 5),
                                    Icon(
                                      Icons.close_rounded,
                                      size: 14,
                                      color: c.textSecondary,
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],

                    const SizedBox(height: 16),

                    // 3. Streamlined Search + Equipment Filter Popup
                    Row(
                      children: [
                        Expanded(
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 160),
                            curve: Curves.easeOutCubic,
                            height: 44,
                            decoration: BoxDecoration(
                              color: c.searchBg,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(
                                color: _searchFocused
                                    ? c.accent.withValues(alpha: 0.55)
                                    : c.cardBorder,
                                width: _searchFocused ? 1.1 : 0.9,
                              ),
                            ),
                            child: TextField(
                              key: const ValueKey('builder_exercise_search'),
                              controller: _searchCtrl,
                              focusNode: _searchFocus,
                              onChanged: (v) => setState(() => _query = v),
                              textAlignVertical: TextAlignVertical.center,
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 14.5,
                              ),
                              decoration: InputDecoration(
                                isDense: true,
                                filled: false,
                                border: InputBorder.none,
                                enabledBorder: InputBorder.none,
                                focusedBorder: InputBorder.none,
                                disabledBorder: InputBorder.none,
                                prefixIcon: Icon(
                                  Icons.search_rounded,
                                  color: c.textSecondary,
                                  size: 19,
                                ),
                                suffixIcon: _query.isNotEmpty
                                    ? IconButton(
                                        tooltip: 'Clear search',
                                        onPressed: () {
                                          _searchCtrl.clear();
                                          setState(() => _query = '');
                                        },
                                        icon: Icon(
                                          Icons.close_rounded,
                                          size: 18,
                                          color: c.textSecondary,
                                        ),
                                      )
                                    : null,
                                hintText: 'Search exercises',
                                hintStyle: TextStyle(color: c.textTertiary),
                                contentPadding: const EdgeInsets.symmetric(
                                  vertical: 11,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Tooltip(
                          message: 'Filter equipment',
                          child: KeyedSubtree(
                            key: _equipmentAnchorKey,
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: _openEquipmentPicker,
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                height: 44,
                                padding: EdgeInsets.symmetric(
                                  horizontal: equipFiltered ? 12 : 13,
                                ),
                                decoration: BoxDecoration(
                                  color: equipFiltered ? c.accentSoft : c.card,
                                  borderRadius: BorderRadius.circular(999),
                                  border: Border.all(
                                    color: equipFiltered
                                        ? c.accent
                                        : c.cardBorder,
                                    width: 0.9,
                                  ),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.tune_rounded,
                                      size: 18,
                                      color: equipFiltered
                                          ? (c.isDark
                                              ? c.accent
                                              : c.textPrimary)
                                          : c.textPrimary,
                                    ),
                                    if (equipFiltered) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        _selectedEquipment,
                                        style: TextStyle(
                                          color: c.isDark
                                              ? c.accent
                                              : c.textPrimary,
                                          fontSize: 12.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),

                    // 4. Single Clean Muscle Strip
                    SizedBox(
                      height: 34,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: WorkoutGuideService.filterBuckets.length,
                        separatorBuilder: (_, __) => const SizedBox(width: 8),
                        itemBuilder: (_, i) {
                          final bucket = WorkoutGuideService.filterBuckets[i];
                          return _BuilderFilterChip(
                            label: bucket,
                            selected: _selectedMuscleBucket == bucket,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              setState(() => _selectedMuscleBucket = bucket);
                            },
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),

              // 5. Lazy 120Hz Exercise Catalog List
              if (filtered.isEmpty)
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  sliver: SliverToBoxAdapter(
                    child: AppleCard(
                      borderRadius: 22,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 28,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.search_off_rounded,
                            size: 30,
                            color: c.iconSecondary,
                          ),
                          const SizedBox(height: 10),
                          Text(
                            'No matching exercises',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          if (hasActiveFilters) ...[
                            const SizedBox(height: 12),
                            TempoLiquidButton(
                              primary: false,
                              height: 40,
                              borderRadius: 999,
                              padding:
                                  const EdgeInsets.symmetric(horizontal: 18),
                              onPressed: _clearCatalogFilters,
                              child: Text(
                                'Reset filters',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                )
              else
                SliverPadding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  sliver: SliverList.builder(
                    itemCount: filtered.length,
                    itemBuilder: (context, i) {
                      final item = filtered[i];
                      final ex = item.exercise;
                      final entry = item.guideEntry;
                      final picked = _isPicked(ex);
                      final isFirst = i == 0;
                      final isLast = i == filtered.length - 1;
                      final isExpanded = _expandedPreviewKey == item.key;

                      final radius = BorderRadius.vertical(
                        top: isFirst ? const Radius.circular(22) : Radius.zero,
                        bottom:
                            isLast ? const Radius.circular(22) : Radius.zero,
                      );

                      return Container(
                        decoration: BoxDecoration(
                          color: c.card,
                          borderRadius: radius,
                          border: Border(
                            left: BorderSide(color: c.cardBorder, width: 0.8),
                            right: BorderSide(color: c.cardBorder, width: 0.8),
                            top: isFirst
                                ? BorderSide(color: c.cardBorder, width: 0.8)
                                : BorderSide.none,
                            bottom: isLast
                                ? BorderSide(color: c.cardBorder, width: 0.8)
                                : BorderSide.none,
                          ),
                        ),
                        child: ClipRRect(
                          borderRadius: radius,
                          child: Material(
                            type: MaterialType.transparency,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  onTap: () => _toggleExercise(ex),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    child: Row(
                                      children: [
                                        if (entry != null)
                                          GestureDetector(
                                            behavior: HitTestBehavior.opaque,
                                            onTap: () =>
                                                _toggleInlinePreview(item.key),
                                            child: Tooltip(
                                              message: 'Preview form',
                                              child: WorkoutGuideThumbnail(
                                                entry: entry,
                                                size: 44,
                                                borderRadius: 13,
                                                highlighted:
                                                    picked || isExpanded,
                                              ),
                                            ),
                                          )
                                        else
                                          Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: c.searchBg,
                                              borderRadius:
                                                  BorderRadius.circular(13),
                                            ),
                                            child: Icon(
                                              Icons.fitness_center_rounded,
                                              size: 19,
                                              color: c.iconSecondary,
                                            ),
                                          ),
                                        const SizedBox(width: 12),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                ex.name,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: c.textPrimary,
                                                  fontSize: 15,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              Text(
                                                entry != null
                                                    ? '${entry.primaryMuscle} · ${entry.equipment}'
                                                    : '${ex.duration}s',
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: TextStyle(
                                                  color: c.textSecondary,
                                                  fontSize: 12.5,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                        if (entry != null)
                                          IconButton(
                                            tooltip: isExpanded
                                                ? 'Hide form preview'
                                                : 'Preview form',
                                            constraints: const BoxConstraints(
                                              minWidth: 38,
                                              minHeight: 38,
                                            ),
                                            padding: EdgeInsets.zero,
                                            onPressed: () =>
                                                _toggleInlinePreview(item.key),
                                            icon: Icon(
                                              isExpanded
                                                  ? Icons.expand_less_rounded
                                                  : Icons
                                                      .play_circle_outline_rounded,
                                              size: 20,
                                              color: isExpanded
                                                  ? c.accent
                                                  : c.iconSecondary,
                                            ),
                                          ),
                                        const SizedBox(width: 4),
                                        AnimatedContainer(
                                          duration:
                                              const Duration(milliseconds: 160),
                                          width: 24,
                                          height: 24,
                                          decoration: BoxDecoration(
                                            color: picked
                                                ? c.accent
                                                : Colors.transparent,
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: picked
                                                  ? c.accent
                                                  : c.textTertiary,
                                              width: 1.6,
                                            ),
                                          ),
                                          child: picked
                                              ? const Icon(
                                                  Icons.check_rounded,
                                                  color: Colors.white,
                                                  size: 14,
                                                )
                                              : null,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                                if (entry != null)
                                  AnimatedSize(
                                    duration:
                                        MediaQuery.disableAnimationsOf(context)
                                            ? Duration.zero
                                            : const Duration(milliseconds: 220),
                                    curve: Curves.easeOutCubic,
                                    child: isExpanded
                                        ? Padding(
                                            padding: const EdgeInsets.fromLTRB(
                                              14,
                                              0,
                                              14,
                                              12,
                                            ),
                                            child: WorkoutGuidePosePlayer(
                                              entry: entry,
                                              compact: true,
                                              borderRadius: 16,
                                              showMetaPills: false,
                                            ),
                                          )
                                        : const SizedBox.shrink(),
                                  ),
                                if (!isLast)
                                  Padding(
                                    padding: const EdgeInsets.only(
                                      left: 70,
                                      right: 16,
                                    ),
                                    child: Divider(
                                      height: 1,
                                      thickness: 0.7,
                                      color: c.divider,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ),

              // Bottom scroll clearance for the pinned Save dock
              SliverToBoxAdapter(
                child: SizedBox(height: bottomInset + 96),
              ),
            ],
          ),

          // 6. Pinned Bottom Save Bar (always 1 tap away)
          Positioned(
            left: 18,
            right: 18,
            bottom: bottomInset + 14,
            child: TempoLiquidButton(
              primary: true,
              height: 52,
              borderRadius: 999,
              onPressed: _saving ? null : _saveRoutine,
              child: Text(
                _selected.isEmpty
                    ? 'Save Routine'
                    : 'Save Routine (${_selected.length})',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CompactMetaSelector extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  const _CompactMetaSelector({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: active ? c.accentSoft : c.searchBg,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: active ? c.accent.withValues(alpha: 0.35) : c.cardBorder,
            width: 0.8,
          ),
        ),
        child: Row(
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? (c.isDark ? c.accent : c.textPrimary) : c.iconSecondary,
            ),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? (c.isDark ? c.accent : c.textPrimary) : c.textSecondary,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Icon(
              CupertinoIcons.chevron_down,
              size: 12,
              color: c.textTertiary,
            ),
          ],
        ),
      ),
    );
  }
}

class _BuilderFilterChip extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _BuilderFilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? c.accent : c.searchBg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: selected ? Colors.white : c.textPrimary,
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
