// lib/screens/food_detail_screen.dart
//
// How much of a food, in which meal, and what that comes to. Used both to add
// a food and to edit one already in the diary.
//
// EDITING KEEPS HISTORY HONEST. An entry is a record of what was eaten, so
// changing its amount scales the numbers it was logged with. It never picks up
// newer catalogue values.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../food/catalog_food.dart';
import '../food/food_source.dart';
import '../food/portion.dart';
import '../models/meal_entry.dart';
import '../providers/food_library.dart';
import '../providers/meal_log_provider.dart';
import '../theme/app_theme.dart';
import '../utils/formatting.dart';
import '../widgets/feedback.dart';
import '../widgets/meal_category_ui.dart';
import '../widgets/nutrient_list.dart';
import 'custom_food_screen.dart';
import 'diary_screen.dart';

/// The amount [entry] was logged as, in one of [food]'s units.
Portion portionOf(MealEntry entry, CatalogFood food) {
  final quantity = entry.servingQuantity;
  if (quantity != null) {
    for (final unit in PortionUnit.forFood(food)) {
      if (unit.label == entry.servingUnit) return Portion(quantity, unit);
    }
  }
  return Portion.grams(entry.grams);
}

class FoodDetailScreen extends StatefulWidget {
  /// The food to add, or null when editing.
  final CatalogFood? food;
  final String category;
  final Portion? initialPortion;

  /// The entry being edited, or null when adding.
  final MealEntry? entry;

  const FoodDetailScreen.add({
    super.key,
    required CatalogFood this.food,
    required this.category,
    this.initialPortion,
  }) : entry = null;

  FoodDetailScreen.edit(MealEntry this.entry, {super.key})
    : food = null,
      category = entry.category ?? MealCategory.snack,
      initialPortion = null;

  @override
  State<FoodDetailScreen> createState() => _FoodDetailScreenState();
}

class _FoodDetailScreenState extends State<FoodDetailScreen> {
  late CatalogFood _food;
  late List<PortionUnit> _units;
  late PortionUnit _unit;
  late final TextEditingController _quantity;
  late String _category = widget.category;
  bool _saving = false;

  bool get _editing => widget.entry != null;

  @override
  void initState() {
    super.initState();
    final entry = widget.entry;
    _food = widget.food ?? entry!.toFood()!;
    _units = PortionUnit.forFood(_food);
    final portion = entry != null
        ? portionOf(entry, _food)
        : widget.initialPortion ?? Portion.defaultFor(_food);
    _unit = _units.firstWhere(
      (u) => u.label == portion.unit.label,
      orElse: () => PortionUnit.gram,
    );
    _quantity = TextEditingController(
      text: Portion.formatNumber(portion.quantity),
    );
    if (entry != null) _addServingsFromFood(entry);
  }

  /// Offers the food's other servings when editing, while keeping the numbers
  /// the entry was logged with.
  Future<void> _addServingsFromFood(MealEntry entry) async {
    final current = await context.read<FoodLibrary>().foodForEntry(entry);
    if (current == null || !mounted) return;
    setState(() {
      _food = _food.copyWith(servings: current.servings);
      _units = PortionUnit.forFood(_food);
      _unit = _units.firstWhere(
        (u) => u.label == _unit.label,
        orElse: () => PortionUnit.gram,
      );
    });
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Portion? get _portion {
    final quantity = parseNumber(_quantity.text);
    if (quantity == null || quantity == 0) return null;
    final portion = Portion(quantity, _unit);
    return portion.grams > 20000 ? null : portion; // 20 kg: a typing slip.
  }

  void _changeUnit(PortionUnit? unit) {
    if (unit == null || unit == _unit) return;
    final grams = _portion?.grams;
    setState(() {
      // "150 g" becomes "5.29 oz", but "150 g" to "cup" starts at one cup.
      final massToMass =
          (_unit.isGram || _unit.label == 'oz') &&
          (unit.isGram || unit.label == 'oz');
      if (massToMass && grams != null) {
        _quantity.text = Portion.formatNumber(grams / unit.gramsEach);
      } else {
        _quantity.text = unit.isGram ? '100' : '1';
      }
      _unit = unit;
    });
  }

  Future<void> _submit() async {
    final portion = _portion;
    if (portion == null || _saving) return;
    setState(() => _saving = true);

    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final log = context.read<MealLogProvider>();
    final entry = widget.entry;

    final saved = await tryWrite(messenger, () async {
      if (entry == null) {
        await log.logFood(_food, portion, category: _category);
        return;
      }
      final original = portionOf(entry, _food);
      final sameAmount =
          portion.unit.label == original.unit.label &&
          _quantity.text == Portion.formatNumber(original.quantity);
      await log.updateMeal(
        sameAmount
            ? entry.copyWith(category: _category)
            : _scaled(entry, portion).copyWith(category: _category),
      );
    });
    if (!saved) {
      if (mounted) setState(() => _saving = false);
      return;
    }
    navigator.popUntil((route) => route.isFirst);
    showMessage(
      messenger,
      entry == null
          ? 'Added to ${MealCategory.labelFor(_category).toLowerCase()}'
          : 'Saved',
    );
  }

  static MealEntry _scaled(MealEntry entry, Portion portion) {
    final factor = portion.grams / entry.grams;
    return entry.copyWith(
      grams: portion.grams,
      calories: entry.calories * factor,
      protein: entry.protein * factor,
      carbs: entry.carbs * factor,
      fats: entry.fats * factor,
      nutrients: entry.nutrients?.map((k, v) => MapEntry(k, v * factor)),
      servingQuantity: portion.quantity,
      servingUnit: portion.unit.label,
    );
  }

  Future<void> _delete() async {
    final navigator = Navigator.of(context);
    if (await deleteWithUndo(context, widget.entry!)) navigator.pop();
  }

  Future<void> _editFood() async {
    final updated = await Navigator.of(context).push(
      MaterialPageRoute<CatalogFood>(
        builder: (_) => CustomFoodScreen(existing: _food),
      ),
    );
    if (!mounted) return;
    if (updated == null) {
      // Deleted from the edit screen: there is nothing left to add.
      final library = context.read<FoodLibrary>();
      if (!library.customFoods.any((f) => f.id == _food.id)) {
        Navigator.of(context).pop();
      }
      return;
    }
    setState(() {
      _food = updated;
      _units = PortionUnit.forFood(updated);
      final portion = Portion.defaultFor(updated);
      _unit = portion.unit;
      _quantity.text = Portion.formatNumber(portion.quantity);
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final library = context.watch<FoodLibrary>();
    final log = context.watch<MealLogProvider>();
    final portion = _portion;
    final amounts = _food.nutrientsForGrams(portion?.grams ?? 0);
    final factor = (portion?.grams ?? 0) / 100;
    final isMine = _food.source == FoodSource.custom;
    final favorite = library.isFavorite(_food.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing ? 'Edit' : 'Add food'),
        actions: [
          if (_editing)
            IconButton(
              tooltip: 'Delete',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            )
          else ...[
            if (isMine)
              IconButton(
                tooltip: 'Edit this food',
                onPressed: _editFood,
                icon: const Icon(Icons.edit_outlined),
              ),
            IconButton(
              tooltip: favorite ? 'Remove from favorites' : 'Add to favorites',
              isSelected: favorite,
              onPressed: () => tryWrite(
                ScaffoldMessenger.of(context),
                () => library.toggleFavorite(_food),
              ),
              icon: const Icon(Icons.star_outline_rounded),
              selectedIcon: Icon(
                Icons.star_rounded,
                color: theme.colorScheme.primary,
              ),
            ),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Padding(
          // Stays above the keyboard: the amount is usually being typed.
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: FilledButton(
            onPressed: portion == null || _saving ? null : _submit,
            child: Text(
              _editing
                  ? 'Save'
                  : 'Add to ${MealCategory.labelFor(_category).toLowerCase()}'
                        '${log.isViewingToday ? '' : ', ${formatDay(log.activeDay, log.today)}'}',
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(_food.name, style: theme.textTheme.headlineSmall),
          if (_food.brand != null || isMine)
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(
                _food.brand ?? 'My food',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 20),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 2,
                child: TextField(
                  controller: _quantity,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  // Replaces the suggestion when the field is tapped.
                  onTap: () => _quantity.selection = TextSelection(
                    baseOffset: 0,
                    extentOffset: _quantity.text.length,
                  ),
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Amount',
                    errorText: portion == null ? 'Enter an amount' : null,
                    errorMaxLines: 2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<PortionUnit>(
                  key: ValueKey('${_unit.label}|${_units.length}'),
                  initialValue: _unit,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: [
                    for (final unit in _units)
                      DropdownMenuItem(
                        value: unit,
                        child: Text(
                          unit.label,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                  onChanged: _changeUnit,
                ),
              ),
            ],
          ),
          if (portion != null && !_unit.isGram)
            Padding(
              padding: const EdgeInsets.only(top: 6, left: 4),
              child: Text(
                '= ${Portion.formatNumber(double.parse(portion.grams.toStringAsFixed(1)))} g',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          const SizedBox(height: 16),
          MealPicker(
            value: _category,
            onChanged: (value) => setState(() => _category = value),
          ),
          const SizedBox(height: 16),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  _Headline(
                    calories: (_food.kcalPer100 ?? 0) * factor,
                    protein: (_food.proteinPer100 ?? 0) * factor,
                    carbs: (_food.carbPer100 ?? 0) * factor,
                    fat: (_food.fatPer100 ?? 0) * factor,
                  ),
                  const SizedBox(height: 8),
                  Theme(
                    // ExpansionTile draws its own borders otherwise.
                    data: theme.copyWith(dividerColor: Colors.transparent),
                    child: ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('More nutrients'),
                      children: [
                        NutrientList(items: [amounts]),
                      ],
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
}

class _Headline extends StatelessWidget {
  final double calories;
  final double protein;
  final double carbs;
  final double fat;

  const _Headline({
    required this.calories,
    required this.protein,
    required this.carbs,
    required this.fat,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = MacroColors.of(context);
    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 12,
        children: [
          MergeSemantics(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  formatWhole(calories),
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Text('kcal'),
              ],
            ),
          ),
          for (final (label, grams, color) in [
            ('Protein', protein, colors.protein),
            ('Carbs', carbs, colors.carbs),
            ('Fat', fat, colors.fat),
          ])
            MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${formatAmount(grams)} g',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: color,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Text(label),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
