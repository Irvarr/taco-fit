// lib/screens/custom_food_screen.dart
//
// A food copied from a label or a recipe. Asked for per serving, because that
// is how labels are written, and stored per 100 g like every other food.
//
// Pops with the saved food, or with null when cancelled or deleted.

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../food/catalog_food.dart';
import '../food/food_id.dart';
import '../food/food_source.dart';
import '../food/nutrient_amounts.dart';
import '../food/nutrient_registry.dart';
import '../food/portion.dart';
import '../food/serving.dart';
import '../providers/food_library.dart';
import '../utils/formatting.dart';
import '../widgets/feedback.dart';
import '../widgets/number_field.dart';

class CustomFoodScreen extends StatefulWidget {
  final CatalogFood? existing;
  final String initialName;

  const CustomFoodScreen({super.key, this.existing, this.initialName = ''});

  @override
  State<CustomFoodScreen> createState() => _CustomFoodScreenState();
}

class _CustomFoodScreenState extends State<CustomFoodScreen> {
  static const List<String> _optional = <String>[
    NutrientId.fiber,
    NutrientId.sugar,
    NutrientId.saturatedFat,
    NutrientId.sodium,
  ];

  final GlobalKey<FormState> _form = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _brand;
  late final TextEditingController _serving;
  late final TextEditingController _grams;
  late final Map<String, TextEditingController> _nutrients;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final food = widget.existing;
    final serving = food?.defaultServing;
    final grams = serving?.grams ?? 100;
    _name = TextEditingController(text: food?.name ?? widget.initialName);
    _brand = TextEditingController(text: food?.brand ?? '');
    _serving = TextEditingController(text: serving?.description ?? 'serving');
    _grams = TextEditingController(
      text: food == null ? '' : Portion.formatNumber(grams),
    );
    _nutrients = <String, TextEditingController>{
      for (final id in <String>[
        NutrientId.energyKcal,
        NutrientId.protein,
        NutrientId.carbohydrate,
        NutrientId.fat,
        ..._optional,
      ])
        id: TextEditingController(
          text: switch (food?.nutrientPer100(id)) {
            null => '',
            final per100 => Portion.formatNumber(
              // Undoes the per-100 g conversion without its rounding noise.
              double.parse((per100 * grams / 100).toStringAsFixed(2)),
            ),
          },
        ),
    };
  }

  @override
  void dispose() {
    for (final c in [_name, _brand, _serving, _grams, ..._nutrients.values]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() => _saving = true);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final library = context.read<FoodLibrary>();

    final grams = parseNumber(_grams.text)!;
    double? per100(String id) {
      final value = parseNumber(_nutrients[id]!.text);
      return value == null ? null : value * 100 / grams;
    }

    final id = widget.existing?.id ?? FoodId.forCustom();
    final brand = _brand.text.trim();
    final food = CatalogFood(
      id: id,
      source: FoodSource.custom,
      sourceRef: FoodId.sourceRefOf(id)!,
      name: _name.text.trim(),
      brand: brand.isEmpty ? null : brand,
      kcalPer100: per100(NutrientId.energyKcal),
      proteinPer100: per100(NutrientId.protein),
      carbPer100: per100(NutrientId.carbohydrate),
      fatPer100: per100(NutrientId.fat),
      extendedNutrients: NutrientAmounts.from(<String, double>{
        for (final id in _optional)
          if (per100(id) != null) id: per100(id)!,
      }),
      servings: <Serving>[
        Serving(
          amount: 1,
          description: _serving.text.trim().isEmpty
              ? 'serving'
              : _serving.text.trim(),
          grams: grams,
          isDefault: true,
          source: ServingSource.userDefined,
        ),
      ],
    );
    if (await tryWrite(messenger, () => library.saveCustomFood(food))) {
      navigator.pop(food);
    } else if (mounted) {
      setState(() => _saving = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this food?'),
        content: const Text(
          'Meals you already logged with it stay as they are.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final library = context.read<FoodLibrary>();
    if (await tryWrite(
      messenger,
      () => library.deleteCustomFood(widget.existing!.id),
      failure: 'Could not delete. Please try again.',
    )) {
      navigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final editing = widget.existing != null;

    Widget nutrient(String id, {bool required = false}) {
      final definition = NutrientRegistry.byId(id)!;
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: NumberField(
          controller: _nutrients[id]!,
          label: definition.displayName,
          unit: definition.unitSymbol,
          required: required && id == NutrientId.energyKcal,
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit food' : 'Create a food'),
        actions: [
          if (editing)
            IconButton(
              tooltip: 'Delete',
              onPressed: _delete,
              icon: const Icon(Icons.delete_outline_rounded),
            ),
        ],
      ),
      body: Form(
        key: _form,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _name,
              maxLength: 80,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Name',
                counterText: '',
              ),
              validator: (text) =>
                  text == null || text.trim().isEmpty ? 'Needed' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _brand,
              maxLength: 60,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                labelText: 'Brand (optional)',
                counterText: '',
              ),
            ),
            const SizedBox(height: 12),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: TextFormField(
                    controller: _serving,
                    maxLength: 30,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                      labelText: 'Serving',
                      helperText: 'Such as bar, slice, bowl',
                      counterText: '',
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: NumberField(
                    controller: _grams,
                    label: 'Weight',
                    unit: 'g',
                    helper: 'Of one serving',
                    required: true,
                  ),
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 20, 4, 12),
              child: Text(
                'Nutrition per serving',
                style: theme.textTheme.titleMedium,
              ),
            ),
            nutrient(NutrientId.energyKcal, required: true),
            nutrient(NutrientId.protein),
            nutrient(NutrientId.carbohydrate),
            nutrient(NutrientId.fat),
            for (final id in _optional) nutrient(id),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: const Text('Save food'),
            ),
          ],
        ),
      ),
    );
  }
}
