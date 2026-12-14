import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../data/offline_food_catalog.dart';
import '../services/nutrition_store_service.dart';
import '../theme/app_colors.dart';
import 'bitchord_segmented_slider.dart';
import 'hyperos_dropdown_menu.dart';
import 'ios_stretch_sheet.dart';
import 'liquid_glass_surface.dart';
import 'nutrition_visuals.dart';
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

  @override
  Widget build(BuildContext context) {
    final c = AppColors.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final maxH = MediaQuery.sizeOf(context).height * 0.86;

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxH),
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          4,
          20,
          (bottomInset > 0 ? bottomInset : safeBottom) + 16,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Editorial Header: Title + Anchored Meal Slot Dropdown + Close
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
                  child: Container(
                    height: 34,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    decoration: BoxDecoration(
                      color: c.searchBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: c.cardBorder, width: 0.7),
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
                          CupertinoIcons.chevron_down,
                          size: 12,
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
                      CupertinoIcons.xmark,
                      size: 16,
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
              onChanged: (i) {
                HapticFeedback.selectionClick();
                setState(() {
                  _tabIndex = i;
                  _selectedFood = null;
                });
              },
            ),
            const SizedBox(height: 12),

            // Active Tab Content
            Flexible(
              child: _tabIndex == 0
                  ? _buildFoodsTab(c)
                  : (_tabIndex == 1
                      ? _buildSavedTab(c)
                      : _buildCustomTab(c)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFoodsTab(AppColors c) {
    final results = OfflineFoodCatalog.search(
      query: _searchCtrl.text,
      category: _selectedCategory,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Tempo Capsule Pill Search Bar (matches Workouts search bar)
        AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          height: 44,
          decoration: BoxDecoration(
            color: c.searchBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: _searchFocused
                  ? c.accent.withValues(alpha: 0.55)
                  : (c.isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06)),
              width: 1.0,
            ),
          ),
          child: TextField(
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
                color: c.textTertiary,
                fontSize: 14.5,
                fontWeight: FontWeight.w400,
              ),
              prefixIcon: Icon(
                CupertinoIcons.search,
                size: 17,
                color: _searchFocused ? c.accent : c.textTertiary,
              ),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 40,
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
                          CupertinoIcons.xmark_circle_fill,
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

        // Inverted Minimal Category Pills
        SizedBox(
          height: 32,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: OfflineFoodCatalog.categories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 7),
            itemBuilder: (_, idx) {
              final cat = OfflineFoodCatalog.categories[idx];
              final active = cat == _selectedCategory;
              return GestureDetector(
                onTap: () {
                  HapticFeedback.selectionClick();
                  setState(() => _selectedCategory = cat);
                },
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 13),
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

        // Editorial Hairline-Divided Catalog List
        Flexible(
          child: results.isEmpty
              ? Padding(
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
              : ListView.separated(
                  shrinkWrap: true,
                  padding: const EdgeInsets.only(bottom: 4),
                  itemCount: results.length,
                  separatorBuilder: (_, __) => Divider(
                    height: 1,
                    thickness: 0.5,
                    color: c.divider,
                  ),
                  itemBuilder: (_, idx) {
                    final item = results[idx];
                    final isSelected = _selectedFood?.id == item.id;
                    return _buildEditorialFoodRow(item, isSelected, c);
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildEditorialFoodRow(
    OfflineFoodItem item,
    bool isSelected,
    AppColors c,
  ) {
    final mult = isSelected ? _servings : 1.0;
    final cal = (item.calories * mult).round();
    final pro = (item.proteinG * mult).round();
    final carb = (item.carbsG * mult).round();
    final fat = (item.fatG * mult).round();

    return AnimatedSize(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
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
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSelected ? c.accent : c.textPrimary,
                            fontSize: 14.8,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.2,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                item.servingLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textTertiary,
                                  fontSize: 11.8,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            _macroMicroPill(
                              'P ${pro}g',
                              NutritionColors.protein,
                              c,
                            ),
                            const SizedBox(width: 4),
                            _macroMicroPill(
                              'C ${carb}g',
                              NutritionColors.carbs,
                              c,
                            ),
                            const SizedBox(width: 4),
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
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$cal',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          height: 1.05,
                          fontFeatures: const [FontFeature.tabularFigures()],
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
                    child: Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: isSelected ? c.accent : c.searchBg,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        CupertinoIcons.add,
                        size: 16,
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
                  borderRadius: BorderRadius.circular(16),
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
                                duration: const Duration(milliseconds: 140),
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: _servings == step
                                      ? c.textPrimary
                                      : c.card,
                                  borderRadius: BorderRadius.circular(10),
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

  Widget _buildSavedTab(AppColors c) {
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
                CupertinoIcons.bookmark_fill,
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
              onPressed: () => setState(() => _tabIndex = 2),
              child: const Text(
                'Create Custom Meal',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
    }

    return ListView.separated(
      shrinkWrap: true,
      itemCount: _savedMeals.length,
      separatorBuilder: (_, __) => Divider(
        height: 1,
        thickness: 0.5,
        color: c.divider,
      ),
      itemBuilder: (_, idx) {
        final meal = _savedMeals[idx];
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 11),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meal.name,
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
                            fontFeatures: const [FontFeature.tabularFigures()],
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
    );
  }

  Widget _buildCustomTab(AppColors c) {
    final pro = double.tryParse(_proCtrl.text.trim()) ?? 0.0;
    final carb = double.tryParse(_carbCtrl.text.trim()) ?? 0.0;
    final fat = double.tryParse(_fatCtrl.text.trim()) ?? 0.0;
    final enteredCal = int.tryParse(_calCtrl.text.trim());
    final computedCal = (pro * 4 + carb * 4 + fat * 9).round();
    final previewCal =
        (enteredCal != null && enteredCal > 0) ? enteredCal : computedCal;

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _labeledInput(
            label: 'Meal name',
            hint: 'e.g. Chicken Breast + Rice',
            controller: _nameCtrl,
            keyboardType: TextInputType.text,
            c: c,
          ),
          const SizedBox(height: 10),
          _labeledInput(
            label: 'Calories (kcal)',
            hint: computedCal > 0
                ? 'Auto: $computedCal kcal'
                : 'Auto-calculated from macros',
            controller: _calCtrl,
            keyboardType: TextInputType.number,
            c: c,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _labeledInput(
                  label: 'Protein (g)',
                  hint: '0',
                  controller: _proCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  accentDot: NutritionColors.protein,
                  c: c,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _labeledInput(
                  label: 'Carbs (g)',
                  hint: '0',
                  controller: _carbCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  accentDot: NutritionColors.carbs,
                  c: c,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _labeledInput(
                  label: 'Fat (g)',
                  hint: '0',
                  controller: _fatCtrl,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  accentDot: NutritionColors.fat,
                  c: c,
                ),
              ),
            ],
          ),
          if (previewCal > 0) ...[
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: c.searchBg,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  Text(
                    'Total estimate',
                    style: TextStyle(
                      color: c.textSecondary,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '$previewCal kcal',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 13.5,
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
            decoration: BoxDecoration(
              color: c.searchBg,
              borderRadius: BorderRadius.circular(14),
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
    );
  }

  Widget _labeledInput({
    required String label,
    required String hint,
    required TextEditingController controller,
    required TextInputType keyboardType,
    required AppColors c,
    Color? accentDot,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (accentDot != null) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: accentDot,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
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
        const SizedBox(height: 5),
        Container(
          height: 44,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            color: c.searchBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: c.divider.withValues(alpha: 0.8),
              width: 0.7,
            ),
          ),
          child: TextField(
            controller: controller,
            keyboardType: keyboardType,
            onChanged: (_) => setState(() {}),
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
            decoration: InputDecoration(
              filled: false,
              hintText: hint,
              hintStyle: TextStyle(
                color: c.textTertiary,
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
              ),
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              disabledBorder: InputBorder.none,
              isDense: true,
              contentPadding: EdgeInsets.zero,
            ),
          ),
        ),
      ],
    );
  }
}
