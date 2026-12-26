// lib/screens/log_meal_screen.dart
//
// Two-step flow: Search → Serve.
// Step 1: search foods. Step 2: pick serving size + category, then save.

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../models/food.dart';
import '../models/meal_entry.dart';
import '../providers/meal_log_provider.dart';
import '../services/food_data_loader.dart';
import '../utils/food_rating.dart';

enum _Step { search, serve }

class LogMealScreen extends StatefulWidget {
  final String? initialCategory;
  const LogMealScreen({super.key, this.initialCategory});

  @override
  State<LogMealScreen> createState() => _LogMealScreenState();
}

class _LogMealScreenState extends State<LogMealScreen> {
  _Step _step = _Step.search;

  final _searchController = TextEditingController();
  final _searchFocus      = FocusNode();
  List<Food> _results     = [];

  Food?  _selectedFood;
  double _grams = 100;
  final  _gramController = TextEditingController(text: '100');
  final  _gramFocus      = FocusNode();
  late String _category;

  double get _previewCalories => _selectedFood?.caloriesForGrams(_grams) ?? 0;
  double get _previewProtein  => _selectedFood?.proteinForGrams(_grams) ?? 0;
  double get _previewCarbs    => _selectedFood?.carbsForGrams(_grams) ?? 0;
  double get _previewFats     => _selectedFood?.fatsForGrams(_grams) ?? 0;
  bool   get _canSave         => _selectedFood != null && _grams > 0;

  @override
  void initState() {
    super.initState();
    _category = widget.initialCategory ?? MealCategory.defaultForNow();
    _results = FoodDataLoader.all();
    _gramController.addListener(_onGramFieldChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocus.requestFocus();
    });
  }

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocus.dispose();
    _gramController
      ..removeListener(_onGramFieldChanged)
      ..dispose();
    _gramFocus.dispose();
    super.dispose();
  }

  void _onSearchChanged(String query) {
    setState(() => _results = FoodDataLoader.search(query));
  }

  void _onFoodSelected(Food food) {
    _searchFocus.unfocus();
    setState(() {
      _selectedFood = food;
      _step  = _Step.serve;
      _grams = 100;
      _gramController.text = '100';
    });
  }

  void _onGramFieldChanged() {
    final parsed = double.tryParse(_gramController.text) ?? 0;
    if (parsed != _grams) setState(() => _grams = parsed);
  }

  void _selectPreset(double grams) {
    _gramFocus.unfocus();
    setState(() => _grams = grams);
    _gramController.text = grams % 1 == 0
        ? grams.toInt().toString()
        : grams.toString();
  }

  void _goBackToSearch() {
    setState(() {
      _step = _Step.search;
      _selectedFood = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _searchFocus.requestFocus();
    });
  }

  Future<void> _saveLog() async {
    if (!_canSave) return;
    await context.read<MealLogProvider>().logMeal(
      _selectedFood!,
      _grams,
      category: _category,
    );
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      appBar: _buildAppBar(),
      body: AnimatedSwitcher(
        duration: const Duration(milliseconds: 220),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        transitionBuilder: (child, animation) => FadeTransition(
          opacity: animation,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: _step == _Step.serve
                  ? const Offset(0.04, 0)
                  : const Offset(-0.04, 0),
              end: Offset.zero,
            ).animate(animation),
            child: child,
          ),
        ),
        child: _step == _Step.search
            ? _buildSearchStep()
            : _buildServeStep(),
      ),
    );
  }

  AppBar _buildAppBar() {
    return AppBar(
      backgroundColor: const Color(0xFFF2F2F7),
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: true,
      leading: _step == _Step.serve
          ? IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 18),
              onPressed: _goBackToSearch,
              tooltip: 'Back to search',
            )
          : IconButton(
              icon: const Icon(Icons.close_rounded),
              onPressed: () => Navigator.of(context).pop(),
              tooltip: 'Close',
            ),
      title: Text(
        _step == _Step.search
            ? 'Log Food'
            : (_selectedFood?.name ?? 'Log Food'),
        style: const TextStyle(
          fontWeight: FontWeight.bold,
          fontSize: 17,
          color: Color(0xFF1C1C1E),
        ),
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      actions: _step == _Step.serve
          ? [
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.of(context).pop(),
                tooltip: 'Cancel',
              ),
            ]
          : null,
    );
  }

  // ─── Step 1: Search ───────────────────────────────────────────────────────

  Widget _buildSearchStep() {
    return Column(
      key: const ValueKey('search'),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: TextField(
            controller: _searchController,
            focusNode: _searchFocus,
            onChanged: _onSearchChanged,
            textInputAction: TextInputAction.search,
            style: const TextStyle(fontSize: 16, color: Color(0xFF1C1C1E)),
            decoration: InputDecoration(
              hintText: 'Search foods…',
              hintStyle: const TextStyle(color: Color(0xFFAEAEB2)),
              prefixIcon: const Icon(
                Icons.search_rounded,
                color: Color(0xFFAEAEB2),
                size: 22,
              ),
              suffixIcon: ValueListenableBuilder<TextEditingValue>(
                valueListenable: _searchController,
                builder: (_, value, _) => value.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.cancel_rounded,
                            color: Color(0xFFAEAEB2), size: 20),
                        onPressed: () {
                          _searchController.clear();
                          _onSearchChanged('');
                        },
                      )
                    : const SizedBox.shrink(),
              ),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            ),
          ),
        ),
        if (FoodDataLoader.isLoaded)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                '${_results.length} food${_results.length == 1 ? '' : 's'}',
                style: const TextStyle(
                  fontSize: 12,
                  color: Color(0xFFAEAEB2),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        Expanded(
          child: !FoodDataLoader.isLoaded
              ? _buildFoodDataUnavailable()
              : _results.isEmpty
                  ? _buildNoResults()
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: _results.length,
                      itemBuilder: (context, index) => _FoodResultTile(
                        food: _results[index],
                        onTap: () => _onFoodSelected(_results[index]),
                      ),
                    ),
        ),
      ],
    );
  }

  /// Shown when the bundled food database failed to load at startup. This is a
  /// degraded state, not an empty search: the rest of the app still works, so
  /// say what actually happened rather than implying the search found nothing.
  Widget _buildFoodDataUnavailable() {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(horizontal: 32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.cloud_off_rounded, size: 40, color: Color(0xFFAEAEB2)),
            SizedBox(height: 12),
            Text(
              'Food database unavailable',
              style: TextStyle(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1C1C1E),
              ),
              textAlign: TextAlign.center,
            ),
            SizedBox(height: 6),
            Text(
              'Food data could not be loaded, so searching is unavailable. '
              'Your existing log and goals are unaffected. Restarting the app '
              'may fix this.',
              style: TextStyle(fontSize: 13, color: Color(0xFF8A8A8E)),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNoResults() {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Text('🔍', style: TextStyle(fontSize: 40)),
          const SizedBox(height: 12),
          const Text(
            'No foods found',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: Color(0xFF1C1C1E),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Try a different search term',
            style: TextStyle(fontSize: 13, color: Colors.grey[400]),
          ),
        ],
      ),
    );
  }

  // ─── Step 2: Serve ────────────────────────────────────────────────────────

  Widget _buildServeStep() {
    final food = _selectedFood!;
    final levelColor = FoodRating.colorFor(food.processingLevel);

    return SingleChildScrollView(
      key: const ValueKey('serve'),
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _FoodInfoCard(food: food, levelColor: levelColor),

          const SizedBox(height: 20),

          // ── Category picker ─────────────────────────────────────────────
          const Text(
            'Category',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1C1C1E),
            ),
          ),
          const SizedBox(height: 12),
          _CategoryPicker(
            selected: _category,
            onSelect: (c) => setState(() => _category = c),
          ),

          const SizedBox(height: 20),

          // ── Serving size ────────────────────────────────────────────────
          const Text(
            'Serving Size',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1C1C1E),
            ),
          ),
          const SizedBox(height: 12),
          _PresetChips(
            selectedGrams: _grams,
            onSelect: _selectPreset,
          ),
          const SizedBox(height: 14),
          _GramInputField(
            controller: _gramController,
            focusNode: _gramFocus,
          ),

          const SizedBox(height: 20),

          // ── Live macro preview ──────────────────────────────────────────
          const Text(
            'Nutrition Preview',
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.bold,
              color: Color(0xFF1C1C1E),
            ),
          ),
          const SizedBox(height: 12),
          _MacroPreviewCard(
            grams: _grams,
            calories: _previewCalories,
            protein: _previewProtein,
            carbs: _previewCarbs,
            fats: _previewFats,
          ),

          const SizedBox(height: 28),

          SizedBox(
            width: double.infinity,
            height: 54,
            child: FilledButton(
              onPressed: _canSave ? _saveLog : null,
              style: FilledButton.styleFrom(
                backgroundColor: const Color(0xFFE8622A),
                disabledBackgroundColor: const Color(0xFFD0D0D8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              child: Text(
                _canSave
                    ? 'Log ${_grams > 0 ? _grams.toStringAsFixed(0) : '–'}g of ${food.name}'
                    : 'Enter a serving size',
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Category picker ──────────────────────────────────────────────────────────

class _CategoryPicker extends StatelessWidget {
  final String selected;
  final void Function(String) onSelect;

  const _CategoryPicker({required this.selected, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: MealCategory.all.map((cat) {
        final isSelected = cat == selected;
        return Expanded(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: GestureDetector(
              onTap: () => onSelect(cat),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(vertical: 10),
                decoration: BoxDecoration(
                  color: isSelected
                      ? const Color(0xFFE8622A)
                      : Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: isSelected
                        ? const Color(0xFFE8622A)
                        : const Color(0xFFE5E5EA),
                    width: 1.5,
                  ),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      MealCategory.iconFor(cat),
                      size: 18,
                      color: isSelected ? Colors.white : const Color(0xFF636366),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      MealCategory.labelFor(cat),
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: isSelected
                            ? Colors.white
                            : const Color(0xFF636366),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

// ─── Food result tile (search list) ──────────────────────────────────────────

class _FoodResultTile extends StatelessWidget {
  final Food food;
  final VoidCallback onTap;

  const _FoodResultTile({required this.food, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final levelColor = FoodRating.colorFor(food.processingLevel);
    final levelLabel = FoodRating.shortLabelFor(food.processingLevel);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border(left: BorderSide(color: levelColor, width: 4)),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      food.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF1C1C1E),
                      ),
                    ),
                    const SizedBox(height: 5),
                    Row(
                      children: [
                        Text(
                          '${food.caloriesPer100g.toStringAsFixed(0)} kcal',
                          style: const TextStyle(
                            fontSize: 13,
                            color: Color(0xFF636366),
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const Text(
                          ' / 100g',
                          style: TextStyle(
                            fontSize: 12,
                            color: Color(0xFFAEAEB2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: levelColor.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            levelLabel,
                            style: TextStyle(
                              color: levelColor,
                              fontSize: 10,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  _MacroHint('P', food.proteinPer100g),
                  const SizedBox(height: 2),
                  _MacroHint('C', food.carbsPer100g),
                  const SizedBox(height: 2),
                  _MacroHint('F', food.fatsPer100g),
                ],
              ),
              const SizedBox(width: 6),
              const Icon(
                Icons.chevron_right_rounded,
                color: Color(0xFFD1D1D6),
                size: 20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MacroHint extends StatelessWidget {
  final String label;
  final double value;
  const _MacroHint(this.label, this.value);

  @override
  Widget build(BuildContext context) {
    return Text(
      '$label ${value.toStringAsFixed(0)}g',
      style: const TextStyle(
        fontSize: 11,
        color: Color(0xFFAEAEB2),
        fontWeight: FontWeight.w500,
      ),
    );
  }
}

// ─── Food info card (serve step header) ──────────────────────────────────────

class _FoodInfoCard extends StatelessWidget {
  final Food food;
  final Color levelColor;

  const _FoodInfoCard({required this.food, required this.levelColor});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border(left: BorderSide(color: levelColor, width: 4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: levelColor.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              FoodRating.labelFor(food.processingLevel),
              style: TextStyle(
                color: levelColor,
                fontSize: 11,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Per 100g',
            style: TextStyle(
              fontSize: 12,
              color: Color(0xFFAEAEB2),
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _InfoPill(
                label: 'Cal',
                value: food.caloriesPer100g.toStringAsFixed(0),
                unit: 'kcal',
                color: const Color(0xFF1C1C1E),
              ),
              const SizedBox(width: 8),
              _InfoPill(
                label: 'P',
                value: food.proteinPer100g.toStringAsFixed(1),
                unit: 'g',
                color: const Color(0xFF5C6BC0),
              ),
              const SizedBox(width: 8),
              _InfoPill(
                label: 'C',
                value: food.carbsPer100g.toStringAsFixed(1),
                unit: 'g',
                color: const Color(0xFFFF8A65),
              ),
              const SizedBox(width: 8),
              _InfoPill(
                label: 'F',
                value: food.fatsPer100g.toStringAsFixed(1),
                unit: 'g',
                color: const Color(0xFF26A69A),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _InfoPill extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final Color color;

  const _InfoPill({
    required this.label,
    required this.value,
    required this.unit,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFFF2F2F7),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 10,
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          RichText(
            text: TextSpan(
              children: [
                TextSpan(
                  text: value,
                  style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1C1C1E),
                  ),
                ),
                TextSpan(
                  text: unit,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFFAEAEB2),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ─── Preset chips ─────────────────────────────────────────────────────────────

class _PresetChips extends StatelessWidget {
  final double selectedGrams;
  final void Function(double) onSelect;

  static const List<double> _presets = [50, 100, 150, 200, 300];

  const _PresetChips({required this.selectedGrams, required this.onSelect});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: _presets
          .map((g) => Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: _PresetChip(
                    grams: g,
                    isSelected: selectedGrams == g,
                    onTap: () => onSelect(g),
                  ),
                ),
              ))
          .toList(),
    );
  }
}

class _PresetChip extends StatelessWidget {
  final double grams;
  final bool isSelected;
  final VoidCallback onTap;

  const _PresetChip({
    required this.grams,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFFE8622A) : Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected
                ? const Color(0xFFE8622A)
                : const Color(0xFFE5E5EA),
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${grams.toInt()}',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.bold,
                color: isSelected ? Colors.white : const Color(0xFF1C1C1E),
              ),
            ),
            Text(
              'g',
              style: TextStyle(
                fontSize: 10,
                color: isSelected ? Colors.white70 : const Color(0xFFAEAEB2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ─── Custom gram input ────────────────────────────────────────────────────────

class _GramInputField extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;

  const _GramInputField({required this.controller, required this.focusNode});

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d*')),
      ],
      textAlign: TextAlign.center,
      style: const TextStyle(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        color: Color(0xFF1C1C1E),
      ),
      decoration: InputDecoration(
        filled: true,
        fillColor: Colors.white,
        hintText: 'Custom grams…',
        hintStyle: const TextStyle(
          color: Color(0xFFAEAEB2),
          fontSize: 16,
          fontWeight: FontWeight.w400,
        ),
        suffixText: 'g',
        suffixStyle: const TextStyle(
          color: Color(0xFFAEAEB2),
          fontSize: 16,
          fontWeight: FontWeight.w500,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(14),
          borderSide: const BorderSide(
            color: Color(0xFFE8622A),
            width: 2,
          ),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      ),
    );
  }
}

// ─── Live macro preview card ──────────────────────────────────────────────────

class _MacroPreviewCard extends StatelessWidget {
  final double grams;
  final double calories;
  final double protein;
  final double carbs;
  final double fats;

  const _MacroPreviewCard({
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  @override
  Widget build(BuildContext context) {
    final hasValidInput = grams > 0;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 150),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: hasValidInput
            ? const Color(0xFF1C1C1E)
            : const Color(0xFFF2F2F7),
        borderRadius: BorderRadius.circular(18),
      ),
      child: hasValidInput
          ? _ActivePreview(
              grams: grams,
              calories: calories,
              protein: protein,
              carbs: carbs,
              fats: fats,
            )
          : const _EmptyPreview(),
    );
  }
}

class _ActivePreview extends StatelessWidget {
  final double grams;
  final double calories;
  final double protein;
  final double carbs;
  final double fats;

  const _ActivePreview({
    required this.grams,
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fats,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'For ${grams.toStringAsFixed(0)}g',
          style: const TextStyle(
            color: Color(0xFF8A8A8E),
            fontSize: 12,
            fontWeight: FontWeight.w500,
          ),
        ),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(
              calories.toStringAsFixed(0),
              style: const TextStyle(
                color: Colors.white,
                fontSize: 42,
                fontWeight: FontWeight.bold,
                height: 1.0,
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(left: 6, bottom: 6),
              child: Text(
                'kcal',
                style: TextStyle(
                  color: Color(0xFF636366),
                  fontSize: 15,
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Container(height: 1, color: const Color(0xFF3A3A3C)),
        const SizedBox(height: 14),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            _PreviewMacro(
              label: 'Protein',
              value: protein,
              color: const Color(0xFF9FA8DA),
            ),
            _PreviewMacro(
              label: 'Carbs',
              value: carbs,
              color: const Color(0xFFFFAB91),
            ),
            _PreviewMacro(
              label: 'Fat',
              value: fats,
              color: const Color(0xFF80CBC4),
            ),
          ],
        ),
      ],
    );
  }
}

class _PreviewMacro extends StatelessWidget {
  final String label;
  final double value;
  final Color color;

  const _PreviewMacro({
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Text(
          '${value.toStringAsFixed(1)}g',
          style: TextStyle(
            color: color,
            fontSize: 18,
            fontWeight: FontWeight.bold,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(
            color: Color(0xFF636366),
            fontSize: 11,
            fontWeight: FontWeight.w500,
          ),
        ),
      ],
    );
  }
}

class _EmptyPreview extends StatelessWidget {
  const _EmptyPreview();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: Text(
          'Enter a serving size to see nutrition',
          style: TextStyle(
            color: Color(0xFFAEAEB2),
            fontSize: 13,
          ),
        ),
      ),
    );
  }
}
