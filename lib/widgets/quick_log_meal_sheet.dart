import 'dart:math' as math;

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/offline_food_catalog.dart';
import '../services/animation_speed_service.dart';
import '../services/appearance_service.dart';
import '../services/nutrition_store_service.dart';
import '../theme/app_colors.dart';
import 'bitchord_segmented_slider.dart';
import 'hyperos_dropdown_menu.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'nutrition_visuals.dart';
import 'tempo_food_thumbnail.dart';
import 'tempo_spring_physics.dart';
import 'tempo_toast.dart';

/// Opens Tempo's fast offline Quick Log Meal bottom sheet via [showTempoSheet].
/// Returns the logged [NutritionEntry] if saved, or `null` if dismissed.
Future<NutritionEntry?> showQuickLogMealSheet({
  required BuildContext context,
  required String profileId,
  required String dateKey,
  MealSlot? initialSlot,
}) {
  final c = AppColors.of(context, listen: false);
  return showTempoSheet<NutritionEntry>(
    context: context,
    backgroundColor: c.card,
    borderRadius: 28,
    showDragHandle: true,
    builder: (ctx) => _QuickLogMealSheetBody(
      profileId: profileId,
      dateKey: dateKey,
      initialSlot: initialSlot ?? _defaultSlotForNow(),
    ),
  );
}

MealSlot _defaultSlotForNow() {
  final h = DateTime.now().hour;
  if (h < 10) return MealSlot.breakfast;
  if (h < 15) return MealSlot.lunch;
  if (h < 21) return MealSlot.dinner;
  return MealSlot.snack;
}

class _QuickLogMealSheetBody extends StatefulWidget {
  final String profileId;
  final String dateKey;
  final MealSlot initialSlot;

  const _QuickLogMealSheetBody({
    required this.profileId,
    required this.dateKey,
    required this.initialSlot,
  });

  @override
  State<_QuickLogMealSheetBody> createState() => _QuickLogMealSheetBodyState();
}

class _QuickLogMealSheetBodyState extends State<_QuickLogMealSheetBody> {
  final NutritionStoreService _store = NutritionStoreService.instance;
  final GlobalKey _slotAnchorKey = GlobalKey();
  final FocusNode _searchFocus = FocusNode();

  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _calCtrl = TextEditingController();
  final TextEditingController _proCtrl = TextEditingController();
  final TextEditingController _carbCtrl = TextEditingController();
  final TextEditingController _fatCtrl = TextEditingController();

  int _tabIndex = 0; // 0 = Foods, 1 = Saved, 2 = Custom
  int _prevTabIndex = 0;
  String _selectedCategory = 'All';
  late MealSlot _slot;
  OfflineFoodItem? _selectedFood;
  double _servings = 1.0;
  bool _saveAsCustom = false;
  bool _saving = false;
  bool _searchFocused = false;
  List<SavedCustomMeal> _savedMeals = const [];

  static const List<double> _servingSteps = [0.5, 1.0, 1.5, 2.0];

  @override
  void initState() {
    super.initState();
    _slot = widget.initialSlot;
    _searchFocus.addListener(_onSearchFocusChanged);
    _loadSavedMeals();
  }

  void _onSearchFocusChanged() {
    if (mounted) {
      setState(() => _searchFocused = _searchFocus.hasFocus);
    }
  }

  @override
  void dispose() {
    _searchFocus.removeListener(_onSearchFocusChanged);
    _searchFocus.dispose();
    _searchCtrl.dispose();
    _nameCtrl.dispose();
    _calCtrl.dispose();
    _proCtrl.dispose();
    _carbCtrl.dispose();
    _fatCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadSavedMeals() async {
    final meals = await _store.loadSavedMeals(widget.profileId);
    if (mounted) {
      setState(() => _savedMeals = meals);
    }
  }

  Future<void> _pickMealSlot() async {
    HapticFeedback.selectionClick();
    final picked = await showHyperOsDropdownMenu<MealSlot>(
      context: context,
      rowKey: _slotAnchorKey,
      selectedValue: _slot,
      width: 164,
      options: MealSlot.values
          .map((s) => HyperOsDropdownOption<MealSlot>(value: s, label: s.label))
          .toList(),
    );
    if (picked != null && mounted) {
      setState(() => _slot = picked);
    }
  }

  Future<void> _logFoodItem(
    OfflineFoodItem food, {
    double? servingsOverride,
  }) async {
    if (_saving) return;
    setState(() => _saving = true);
    HapticFeedback.lightImpact();

    final mult = servingsOverride ?? _servings;
    final servingText = mult == 1.0
        ? food.servingLabel
        : '${mult == mult.roundToDouble() ? mult.toInt() : mult}× ${food.servingLabel}';
    final entry = NutritionEntry(
      id: 'nut_${DateTime.now().microsecondsSinceEpoch}',
      dateKey: widget.dateKey,
      name: food.name,
      servingLabel: servingText,
      servings: mult,
      calories: (food.calories * mult).round(),
      proteinG: double.parse((food.proteinG * mult).toStringAsFixed(1)),
      carbsG: double.parse((food.carbsG * mult).toStringAsFixed(1)),
      fatG: double.parse((food.fatG * mult).toStringAsFixed(1)),
      slot: _slot,
      loggedAt: DateTime.now(),
    );

    await _store.addEntry(widget.profileId, entry);
    if (mounted) {
      Navigator.of(context).pop(entry);
    }
  }

  Future<void> _logSavedMeal(SavedCustomMeal meal) async {
    if (_saving) return;
    setState(() => _saving = true);
    HapticFeedback.lightImpact();

    final entry = NutritionEntry(
      id: 'nut_${DateTime.now().microsecondsSinceEpoch}',
      dateKey: widget.dateKey,
      name: meal.name,
      servingLabel: meal.servingLabel,
      servings: 1.0,
      calories: meal.calories,
      proteinG: meal.proteinG,
      carbsG: meal.carbsG,
      fatG: meal.fatG,
      slot: _slot,
      loggedAt: DateTime.now(),
    );

    await _store.addEntry(widget.profileId, entry);
    if (mounted) {
      Navigator.of(context).pop(entry);
    }
  }

  Future<void> _deleteSavedMeal(SavedCustomMeal meal) async {
    HapticFeedback.selectionClick();
    await _store.deleteSavedMeal(widget.profileId, meal.id);
    await _loadSavedMeals();
  }

  Future<void> _submitCustomMeal() async {
    if (_saving) return;
    final name = _nameCtrl.text.trim();
    final pro = double.tryParse(_proCtrl.text.trim()) ?? 0.0;
    final carb = double.tryParse(_carbCtrl.text.trim()) ?? 0.0;
    final fat = double.tryParse(_fatCtrl.text.trim()) ?? 0.0;
    final enteredCal = int.tryParse(_calCtrl.text.trim());
    final computedCal = (pro * 4 + carb * 4 + fat * 9).round();
    final cal = (enteredCal != null && enteredCal > 0) ? enteredCal : computedCal;

    if (name.isEmpty) {
      showTempoToast(context, 'Enter a meal name', isError: true);
      return;
    }
    if (cal <= 0) {
      showTempoToast(context, 'Enter calories or macros', isError: true);
      return;
    }

    setState(() => _saving = true);
    HapticFeedback.lightImpact();

    final now = DateTime.now();
    if (_saveAsCustom) {
      await _store.saveCustomMeal(
        widget.profileId,
        SavedCustomMeal(
          id: 'meal_${now.microsecondsSinceEpoch}',
          name: name,
          servingLabel: '1 serving',
          calories: cal,
          proteinG: pro,
          carbsG: carb,
          fatG: fat,
        ),
      );
    }

    final entry = NutritionEntry(
      id: 'nut_${now.microsecondsSinceEpoch}',
      dateKey: widget.dateKey,
      name: name,
      servingLabel: '1 serving',
      servings: 1.0,
      calories: cal,
      proteinG: pro,
      carbsG: carb,
      fatG: fat,
      slot: _slot,
      loggedAt: now,
    );
    await _store.addEntry(widget.profileId, entry);
    if (mounted) {
      Navigator.of(context).pop(entry);
    }
  }

  bool get _reduceMotion =>
      TempoAppearanceService.instance.reduceAnimation ||
      MediaQuery.disableAnimationsOf(context);

  void _switchTab(int nextIndex) {
    if (nextIndex == _tabIndex) return;
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _prevTabIndex = _tabIndex;
      _tabIndex = nextIndex;
      _selectedFood = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final screenH = MediaQuery.sizeOf(context).height;
    final maxH = screenH * 0.88;
    final bottomPad = (bottomInset > 0 ? bottomInset : safeBottom) + 16;
    // Available vertical viewport strictly below the sheet header + segmented bar
    final availableContentH = (maxH - bottomPad - 126.0).clamp(180.0, 560.0);
    final reduced = _reduceMotion;
    final tabDir = _tabIndex >= _prevTabIndex ? 1.0 : -1.0;
    final switchDur = reduced
        ? const Duration(milliseconds: 140)
        : TempoAnimationSpeedService.instance.scale(
            const Duration(milliseconds: 320),
          );

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          bottomPad,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Unified Editorial Header: Title + Borderless Meal Slot Pill + Close
            Row(
              children: [
                Text(
                  'Log Meal',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.4,
                  ),
                ),
                const Spacer(),
                GestureDetector(
                  key: _slotAnchorKey,
                  behavior: HitTestBehavior.opaque,
                  onTap: _pickMealSlot,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 160),
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 13),
                    decoration: BoxDecoration(
                      color: c.searchBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          _slot.label,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 16,
                          color: c.textSecondary,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                GestureDetector(
                  onTap: () => Navigator.of(context).pop(),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: c.searchBg,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.close_rounded,
                      size: 17,
                      color: c.textSecondary,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),

            // Segmented Switcher: Foods | Saved | Custom
            BitChordSegmentedSlider(
              labels: const ['Foods', 'Saved', 'Custom'],
              selectedIndex: _tabIndex,
              height: 40,
              fontSize: 13,
              onChanged: _switchTab,
            ),
            const SizedBox(height: 12),

            // 120Hz Spring Sheet Height Morph + Zero-Ghosting Directional Tab Transition
            Flexible(
              child: ClipRect(
                child: AnimatedSize(
                  duration: switchDur,
                  curve: reduced ? Curves.easeOut : TempoSpringCurves.morphOpen,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: switchDur,
                    reverseDuration: switchDur,
                    switchInCurve: Curves.linear,
                    switchOutCurve: Curves.linear,
                    layoutBuilder: (currentChild, previousChildren) {
                      return Stack(
                        clipBehavior: Clip.none,
                        alignment: Alignment.topCenter,
                        children: [
                          // Outgoing tabs are Positioned so they never inflate
                          // the Stack height; AnimatedSize immediately springs
                          // the sheet to currentChild's exact target height.
                          for (final prev in previousChildren)
                            Positioned(
                              top: 0,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(child: prev),
                            ),
                          if (currentChild != null) currentChild,
                        ],
                      );
                    },
                    transitionBuilder: (child, animation) {
                      if (reduced) {
                        return FadeTransition(opacity: animation, child: child);
                      }
                      final isIncoming =
                          child.key == ValueKey<int>(_tabIndex);
                      if (isIncoming) {
                        // Incoming tab: crisp spring glide + subtle scale settle
                        // fading in right as the exiting tab finishes clearing.
                        final glide = CurvedAnimation(
                          parent: animation,
                          curve: TempoSpringCurves.morphOpen,
                        );
                        final fade = CurvedAnimation(
                          parent: animation,
                          curve: const Interval(
                            0.14,
                            0.70,
                            curve: Curves.easeOut,
                          ),
                        );
                        return FadeTransition(
                          opacity: fade,
                          child: SlideTransition(
                            position: Tween<Offset>(
                              begin: Offset(0.14 * tabDir, 0),
                              end: Offset.zero,
                            ).animate(glide),
                            child: ScaleTransition(
                              alignment: Alignment.topCenter,
                              scale: Tween<double>(
                                begin: 0.985,
                                end: 1.0,
                              ).animate(glide),
                              child: child,
                            ),
                          ),
                        );
                      }

                      // Outgoing tab: animation runs 1.0 -> 0.0, so Interval(0.62, 1.0)
                      // clears opacity cleanly in the first ~120ms (zero ghosting!)
                      // while gliding away in the opposite horizontal direction.
                      final exitFade = CurvedAnimation(
                        parent: animation,
                        curve: const Interval(
                          0.62,
                          1.0,
                          curve: Curves.easeOut,
                        ),
                      );
                      final exitSlide = CurvedAnimation(
                        parent: animation,
                        curve: const Interval(
                          0.35,
                          1.0,
                          curve: Curves.easeOutCubic,
                        ),
                      );
                      return FadeTransition(
                        opacity: exitFade,
                        child: SlideTransition(
                          position: Tween<Offset>(
                            begin: Offset(-0.12 * tabDir, 0),
                            end: Offset.zero,
                          ).animate(exitSlide),
                          child: child,
                        ),
                      );
                    },
                    child: KeyedSubtree(
                      key: ValueKey<int>(_tabIndex),
                      child: _tabIndex == 0
                          ? _buildFoodsTab(c, availableContentH)
                          : (_tabIndex == 1
                              ? _buildSavedTab(c, availableContentH)
                              : _buildCustomTab(c, availableContentH)),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFoodsTab(AppColors c, double maxContentHeight) {
    final results = OfflineFoodCatalog.search(
      query: _searchCtrl.text,
      category: _selectedCategory,
    );
    // Search bar (44) + gap (10) + pills (32) + gap (10) = 96
    final listHeight = (maxContentHeight - 96.0).clamp(160.0, 460.0);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Borderless Recessed Capsule Search Bar (zero outline)
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          curve: Curves.easeOutCubic,
          height: 44,
          decoration: BoxDecoration(
            color: _searchFocused
                ? (c.isDark
                    ? const Color(0xFF343438)
                    : const Color(0xFFE3E3EA))
                : c.searchBg,
            borderRadius: BorderRadius.circular(999),
          ),
          child: TextField(
            key: const ValueKey('log_meal_search_input'),
            controller: _searchCtrl,
            focusNode: _searchFocus,
            onChanged: (_) => setState(() {}),
            textAlignVertical: TextAlignVertical.center,
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 15,
              fontWeight: FontWeight.w400,
            ),
            decoration: InputDecoration(
              filled: false,
              isDense: true,
              hintText: 'Search adobo, rice, chicken, egg...',
              hintStyle: TextStyle(
                color: c.textHint,
                fontSize: 14.5,
                fontWeight: FontWeight.w400,
              ),
              prefixIcon: Icon(
                Icons.search_rounded,
                size: 19,
                color: _searchFocused ? c.accent : c.textTertiary,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 42,
                minHeight: 44,
              ),
              suffixIcon: _searchCtrl.text.isNotEmpty
                  ? GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () {
                        _searchCtrl.clear();
                        setState(() {});
                      },
                      child: SizedBox(
                        width: 40,
                        height: 44,
                        child: Icon(
                          Icons.cancel_rounded,
                          size: 17,
                          color: c.textTertiary,
                        ),
                      ),
                    )
                  : null,
              suffixIconConstraints: const BoxConstraints(
                minWidth: 40,
                minHeight: 44,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 14,
                vertical: 11,
              ),
            ),
          ),
        ),
        const SizedBox(height: 10),

        // Inverted Minimal Category Pills with spring scale feedback
        SizedBox(
          height: 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            itemCount: OfflineFoodCatalog.categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 7),
            itemBuilder: (_, idx) {
              final cat = OfflineFoodCatalog.categories[idx];
              final active = cat == _selectedCategory;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() {
                    _selectedCategory = cat;
                    _selectedFood = null;
                  });
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: TempoSpringCurves.morphOpen,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: active ? c.textPrimary : c.searchBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    cat,
                    style: TextStyle(
                      color: active ? c.card : c.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 10),

        // Visual Food Catalog List with WebP Thumbnails (lazy bounded ListView,
        // zero O(N) shrinkWrap layout hitch during 120Hz tab switches)
        if (results.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  'No matching foods',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Switch to Custom to log any meal and save it',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          )
        else
          SizedBox(
            height: listHeight,
            child: ListView.separated(
              key: ValueKey('food_list_$_selectedCategory'),
              physics: const BouncingScrollPhysics(),
              padding: const EdgeInsets.only(bottom: 4),
              itemCount: results.length,
              separatorBuilder: (_, __) => Divider(
                height: 1,
                thickness: 0.5,
                indent: 64,
                color: c.divider,
              ),
              itemBuilder: (_, idx) {
                final item = results[idx];
                final isSelected = _selectedFood?.id == item.id;
                return _StaggeredFoodRow(
                  index: idx,
                  reduced: _reduceMotion,
                  child: _buildVisualFoodRow(item, isSelected, c),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildVisualFoodRow(
    OfflineFoodItem item,
    bool isSelected,
    AppColors c,
  ) {
    final mult = isSelected ? _servings : 1.0;
    final cal = (item.calories * mult).round();
    final pro = (item.proteinG * mult).round();
    final carb = (item.carbsG * mult).round();
    final fat = (item.fatG * mult).round();
    final reduced = _reduceMotion;

    return AnimatedSize(
      duration: reduced
          ? Duration.zero
          : TempoAnimationSpeedService.instance.scale(
              const Duration(milliseconds: 250),
            ),
      curve: TempoSpringCurves.morphOpen,
      alignment: Alignment.topCenter,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () {
              HapticFeedback.selectionClick();
              setState(() {
                if (isSelected) {
                  _selectedFood = null;
                } else {
                  _selectedFood = item;
                  _servings = 1.0;
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                children: [
                  // Food Photograph Thumbnail
                  TempoFoodThumbnail(
                    assetPath: item.imageAsset,
                    category: item.category,
                    size: 52,
                    borderRadius: 14,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 14.8,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          item.servingLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: c.textTertiary,
                            fontSize: 11.6,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            _macroMicroPill(
                              'P ${pro}g',
                              NutritionColors.protein,
                              c,
                            ),
                            _macroMicroPill(
                              'C ${carb}g',
                              NutritionColors.carbs,
                              c,
                            ),
                            _macroMicroPill(
                              'F ${fat}g',
                              NutritionColors.fat,
                              c,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      TweenAnimationBuilder<int>(
                        tween: IntTween(begin: cal, end: cal),
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 180),
                        builder: (_, val, __) => Text(
                          '$val',
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                            height: 1.05,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      Text(
                        'kcal',
                        style: TextStyle(
                          color: c.textTertiary,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 10),
                  // 1-Tap Quick-Add '+' button
                  GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: _saving
                        ? null
                        : () => _logFoodItem(
                              item,
                              servingsOverride: isSelected ? _servings : 1.0,
                            ),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      curve: TempoSpringCurves.morphOpen,
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: isSelected ? c.accent : c.searchBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.add_rounded,
                        size: 18,
                        color: isSelected ? Colors.white : c.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          // Smooth inline portion expansion when tapped
          if (isSelected)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(11),
                decoration: BoxDecoration(
                  color: c.searchBg,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        for (final step in _servingSteps) ...[
                          Expanded(
                            child: GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                HapticFeedback.selectionClick();
                                setState(() => _servings = step);
                              },
                              child: AnimatedContainer(
                                duration: const Duration(milliseconds: 160),
                                curve: TempoSpringCurves.morphOpen,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _servings == step
                                      ? c.textPrimary
                                      : c.card,
                                  borderRadius: BorderRadius.circular(11),
                                ),
                                child: Text(
                                  step == step.roundToDouble()
                                      ? '${step.toInt()}×'
                                      : '$step×',
                                  style: TextStyle(
                                    color: _servings == step
                                        ? c.card
                                        : c.textPrimary,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w700,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                          if (step != _servingSteps.last)
                            const SizedBox(width: 6),
                        ],
                      ],
                    ),
                    const SizedBox(height: 10),
                    TempoBouncyButton(
                      height: 44,
                      backgroundColor: c.accent,
                      foregroundColor: Colors.white,
                      onPressed: _saving ? null : () => _logFoodItem(item),
                      child: Text(
                        'Log $cal kcal to ${_slot.label}',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _macroMicroPill(String text, Color color, AppColors c) {
    final fg = c.isDark
        ? color
        : (color == NutritionColors.protein
            ? const Color(0xFFD64B08)
            : (color == NutritionColors.carbs
                ? const Color(0xFF0379B7)
                : const Color(0xFFB86E00)));
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5.5, vertical: 1.5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: c.isDark ? 0.16 : 0.11),
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: fg,
          fontSize: 10.2,
          fontWeight: FontWeight.w700,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }

  Widget _buildSavedTab(AppColors c, double maxContentHeight) {
    if (_savedMeals.isEmpty) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: c.searchBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.bookmark_rounded,
                size: 22,
                color: c.accent,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'No saved meals yet',
              style: TextStyle(
                color: c.textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Save your go-to meals from Custom for 1-tap logging',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 16),
            TempoBouncyButton(
              height: 44,
              backgroundColor: c.accent,
              foregroundColor: Colors.white,
              onPressed: () => _switchTab(2),
              child: const Text(
                'Create Custom Meal',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
    }

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxContentHeight),
      child: ListView.separated(
        shrinkWrap: true,
        physics: const BouncingScrollPhysics(),
        itemCount: _savedMeals.length,
        separatorBuilder: (_, __) => Divider(
          height: 1,
          thickness: 0.5,
          indent: 58,
          color: c.divider,
        ),
        itemBuilder: (_, idx) {
          final meal = _savedMeals[idx];
          final matched = OfflineFoodCatalog.matchByName(meal.name);
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                TempoFoodThumbnail(
                  assetPath: matched?.imageAsset,
                  category: matched?.category,
                  size: 46,
                  borderRadius: 12,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        meal.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 14.8,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Text(
                            '${meal.calories} kcal',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          _macroMicroPill(
                            'P ${meal.proteinG.round()}g',
                            NutritionColors.protein,
                            c,
                          ),
                          const SizedBox(width: 4),
                          _macroMicroPill(
                            'C ${meal.carbsG.round()}g',
                            NutritionColors.carbs,
                            c,
                          ),
                          const SizedBox(width: 4),
                          _macroMicroPill(
                            'F ${meal.fatG.round()}g',
                            NutritionColors.fat,
                            c,
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                GestureDetector(
                  onTap: () => _deleteSavedMeal(meal),
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Icon(
                      CupertinoIcons.trash,
                      size: 16,
                      color: c.textTertiary,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                TempoBouncyButton(
                  height: 34,
                  padding: const EdgeInsets.symmetric(horizontal: 15),
                  backgroundColor: c.accent,
                  foregroundColor: Colors.white,
                  onPressed: _saving ? null : () => _logSavedMeal(meal),
                  child: const Text(
                    'Log',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildCustomTab(AppColors c, double maxContentHeight) {
    final pro = double.tryParse(_proCtrl.text.trim()) ?? 0.0;
    final carb = double.tryParse(_carbCtrl.text.trim()) ?? 0.0;
    final fat = double.tryParse(_fatCtrl.text.trim()) ?? 0.0;
    final enteredCal = int.tryParse(_calCtrl.text.trim());
    final computedCal = (pro * 4 + carb * 4 + fat * 9).round();
    final previewCal =
        (enteredCal != null && enteredCal > 0) ? enteredCal : computedCal;

    final proKcal = (pro * 4).round();
    final carbKcal = (carb * 4).round();
    final fatKcal = (fat * 9).round();
    final hasMacroSplit = proKcal + carbKcal + fatKcal > 0;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxContentHeight),
      child: SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Clean Borderless Vertical Input Boxes (zero outlines)
          _verticalInputBox(
            key: const ValueKey('log_meal_custom_name'),
            label: 'Meal name',
            hint: 'e.g. Chicken Breast + Rice',
            controller: _nameCtrl,
            keyboardType: TextInputType.text,
            c: c,
          ),
          const SizedBox(height: 10),
          _verticalInputBox(
            key: const ValueKey('log_meal_custom_cal'),
            label: 'Calories',
            hint: computedCal > 0
                ? 'Auto: $computedCal kcal'
                : 'Auto-calculated from macros',
            unit: 'kcal',
            controller: _calCtrl,
            keyboardType: TextInputType.number,
            c: c,
          ),
          const SizedBox(height: 10),
          _verticalInputBox(
            label: 'Protein',
            hint: '0',
            unit: 'g',
            dotColor: NutritionColors.protein,
            controller: _proCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            c: c,
          ),
          const SizedBox(height: 10),
          _verticalInputBox(
            label: 'Carbs',
            hint: '0',
            unit: 'g',
            dotColor: NutritionColors.carbs,
            controller: _carbCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            c: c,
          ),
          const SizedBox(height: 10),
          _verticalInputBox(
            label: 'Fat',
            hint: '0',
            unit: 'g',
            dotColor: NutritionColors.fat,
            controller: _fatCtrl,
            keyboardType:
                const TextInputType.numberWithOptions(decimal: true),
            c: c,
          ),

          if (hasMacroSplit) ...[
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: SizedBox(
                height: 6,
                child: Row(
                  children: [
                    Expanded(
                      flex: math.max(1, proKcal),
                      child: const ColoredBox(color: NutritionColors.protein),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: math.max(1, carbKcal),
                      child: const ColoredBox(color: NutritionColors.carbs),
                    ),
                    const SizedBox(width: 2),
                    Expanded(
                      flex: math.max(1, fatKcal),
                      child: const ColoredBox(color: NutritionColors.fat),
                    ),
                  ],
                ),
              ),
            ),
          ],

          if (previewCal > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: c.searchBg,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Row(
                children: [
                  Text(
                    'Total estimate',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$previewCal kcal',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: c.searchBg,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Save for 1-tap logging',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                CupertinoSwitch(
                  value: _saveAsCustom,
                  activeTrackColor: c.accent,
                  onChanged: (v) {
                    HapticFeedback.selectionClick();
                    setState(() => _saveAsCustom = v);
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          TempoBouncyButton(
            height: 50,
            backgroundColor: c.accent,
            foregroundColor: Colors.white,
            onPressed: _saving ? null : _submitCustomMeal,
            child: Text(
              previewCal > 0
                  ? 'Log $previewCal kcal to ${_slot.label}'
                  : 'Log to ${_slot.label}',
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
      ),
    );
  }

  Widget _verticalInputBox({
    Key? key,
    required String label,
    required String hint,
    required TextEditingController controller,
    required TextInputType keyboardType,
    required AppColors c,
    Color? dotColor,
    String? unit,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
      decoration: BoxDecoration(
        color: c.searchBg,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
              ],
              Text(
                label,
                style: TextStyle(
                  color: c.textSecondary,
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: key,
                  controller: controller,
                  keyboardType: keyboardType,
                  onChanged: (_) => setState(() {}),
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                  decoration: InputDecoration(
                    filled: false,
                    isDense: true,
                    hintText: hint,
                    hintStyle: TextStyle(
                      color: c.textHint,
                      fontSize: 14.5,
                      fontWeight: FontWeight.w500,
                    ),
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    disabledBorder: InputBorder.none,
                    contentPadding: EdgeInsets.zero,
                  ),
                ),
              ),
              if (unit != null) ...[
                const SizedBox(width: 8),
                Text(
                  unit,
                  style: TextStyle(
                    color: c.textTertiary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// Subtle staggered spring entrance for visible catalog rows (capped at first
/// 8 rows so long lists stay instant at 120Hz).
class _StaggeredFoodRow extends StatelessWidget {
  final int index;
  final bool reduced;
  final Widget child;

  const _StaggeredFoodRow({
    required this.index,
    required this.reduced,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    if (reduced || index >= 8) return child;
    final ms = 180 + index * 24;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: 0.0, end: 1.0),
      duration: TempoAnimationSpeedService.instance.scale(
        Duration(milliseconds: ms),
      ),
      curve: TempoSpringCurves.morphOpen,
      builder: (_, t, inner) {
        final alpha = t.clamp(0.0, 1.0);
        return Opacity(
          opacity: alpha,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * 8.0),
            child: inner,
          ),
        );
      },
      child: child,
    );
  }
}
