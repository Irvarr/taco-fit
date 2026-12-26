// lib/screens/add_food_screen.dart
//
// Finding something to log. Before typing it offers what this person actually
// eats: recent foods, favourites and their own foods. The + on a row logs it
// straight away and stays here, so a whole meal can go in without leaving;
// tapping the row opens it to change the amount first.

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../food/catalog_food.dart';
import '../food/food_source.dart';
import '../food/portion.dart';
import '../models/meal_entry.dart';
import '../providers/food_library.dart';
import '../providers/meal_log_provider.dart';
import '../utils/formatting.dart';
import '../widgets/feedback.dart';
import 'custom_food_screen.dart';
import 'food_detail_screen.dart';
import 'quick_add_screen.dart';

class AddFoodScreen extends StatefulWidget {
  final String category;

  const AddFoodScreen({super.key, required this.category});

  @override
  State<AddFoodScreen> createState() => _AddFoodScreenState();
}

class _AddFoodScreenState extends State<AddFoodScreen> {
  final TextEditingController _query = TextEditingController();
  Timer? _debounce;
  late String _category = widget.category;
  bool _saving = false;

  /// Null while showing recents and favourites.
  List<CatalogFood>? _results;

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    super.dispose();
  }

  void _onQueryChanged(String text) {
    _debounce?.cancel();
    // One letter matches thousands of foods and helps nobody.
    if (text.trim().length < 2) {
      setState(() => _results = null);
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 150), _search);
    setState(() {}); // The clear button.
  }

  Future<void> _search() async {
    final query = _query.text;
    if (query.trim().length < 2) return;
    final results = await context.read<FoodLibrary>().search(query);
    // Ignore an answer to something no longer typed.
    if (mounted && query == _query.text) setState(() => _results = results);
  }

  @override
  Widget build(BuildContext context) {
    final log = context.watch<MealLogProvider>();
    final library = context.watch<FoodLibrary>();
    final day = log.isViewingToday
        ? ''
        : ' · ${formatDay(log.activeDay, log.today)}';

    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: PopupMenuButton<String>(
            tooltip: 'Change meal',
            initialValue: _category,
            onSelected: (value) => setState(() => _category = value),
            itemBuilder: (_) => [
              for (final c in MealCategory.all)
                PopupMenuItem(value: c, child: Text(MealCategory.labelFor(c))),
            ],
            child: SizedBox(
              height: kToolbarHeight,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '${MealCategory.labelFor(_category)}$day',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(Icons.arrow_drop_down_rounded),
                ],
              ),
            ),
          ),
        ),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: TextField(
                controller: _query,
                onChanged: _onQueryChanged,
                onSubmitted: (_) => _search(),
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  hintText: 'Search foods',
                  prefixIcon: const Icon(Icons.search_rounded),
                  suffixIcon: _query.text.isEmpty
                      ? null
                      : IconButton(
                          tooltip: 'Clear search',
                          onPressed: () {
                            _query.clear();
                            _onQueryChanged('');
                          },
                          icon: const Icon(Icons.close_rounded),
                        ),
                ),
              ),
            ),
            if (_results == null) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: SizedBox(
                  width: double.infinity,
                  child: Wrap(
                    spacing: 8,
                    children: [
                      ActionChip(
                        avatar: const Icon(Icons.bolt_rounded),
                        label: const Text('Quick add'),
                        onPressed: _openQuickAdd,
                      ),
                      ActionChip(
                        avatar: const Icon(Icons.edit_note_rounded),
                        label: const Text('Create a food'),
                        onPressed: _createFood,
                      ),
                    ],
                  ),
                ),
              ),
              const TabBar(
                tabs: [
                  Tab(text: 'Recent'),
                  Tab(text: 'Favorites'),
                  Tab(text: 'My foods'),
                ],
              ),
              Expanded(
                child: TabBarView(
                  children: [
                    _recents(log.recents),
                    FutureBuilder<List<CatalogFood>>(
                      future: library.favorites(),
                      builder: (_, snapshot) => !snapshot.hasData
                          ? const SizedBox.shrink()
                          : _foods(
                              snapshot.data!,
                              empty: 'Tap the star on a food to keep it here.',
                            ),
                    ),
                    _foods(
                      library.customFoods,
                      empty:
                          'Foods you create from a label or a recipe '
                          'appear here.',
                    ),
                  ],
                ),
              ),
            ] else
              Expanded(child: _searchResults(library, _results!)),
          ],
        ),
      ),
    );
  }

  // ─── Lists ────────────────────────────────────────────────────────────────

  Widget _recents(List<MealEntry> recents) {
    if (recents.isEmpty) {
      return const _Empty('Foods you log appear here, ready to log again.');
    }
    return ListView.builder(
      itemCount: recents.length,
      itemBuilder: (_, i) {
        final entry = recents[i];
        final amount = entry.amountLabel;
        return _FoodRow(
          title: entry.foodName,
          subtitle: [
            if (amount.isNotEmpty) amount,
            '${formatWhole(entry.calories)} kcal',
          ].join(' · '),
          onTap: () => _openRecent(entry),
          onAdd: () => _logAgain(entry),
        );
      },
    );
  }

  Widget _foods(List<CatalogFood> foods, {required String empty}) {
    if (foods.isEmpty) return _Empty(empty);
    return ListView.builder(
      itemCount: foods.length,
      itemBuilder: (_, i) => _foodRow(foods[i]),
    );
  }

  Widget _searchResults(FoodLibrary library, List<CatalogFood> results) {
    final query = _query.text.trim();
    final message = !library.catalog.isAvailable
        ? 'The food database could not be loaded, so only your own foods can '
              'be searched. Restarting the app may fix it.'
        : results.isEmpty
        ? 'Nothing found for “$query”.'
        : 'Not what you ate?';
    return ListView.builder(
      itemCount: results.length + 1,
      itemBuilder: (context, i) {
        if (i < results.length) return _foodRow(results[i]);
        return Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Wrap(
                alignment: WrapAlignment.center,
                spacing: 8,
                children: [
                  OutlinedButton(
                    onPressed: _openQuickAdd,
                    child: const Text('Quick add calories'),
                  ),
                  OutlinedButton(
                    onPressed: _createFood,
                    child: const Text('Create this food'),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _foodRow(CatalogFood food) {
    final portion = Portion.defaultFor(food);
    final kcal = (food.kcalPer100 ?? 0) * portion.grams / 100;
    return _FoodRow(
      title: food.name,
      subtitle: [
        if (food.brand != null) food.brand!,
        if (food.source == FoodSource.custom) 'My food',
        Portion.describe(
          grams: portion.grams,
          quantity: portion.quantity,
          unit: portion.unit.label,
        ),
        '${formatWhole(kcal)} kcal',
      ].join(' · '),
      onTap: () => _openFood(food),
      onAdd: () => _log(food, portion),
    );
  }

  // ─── Actions ──────────────────────────────────────────────────────────────

  void _openFood(CatalogFood food, {Portion? portion}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => FoodDetailScreen.add(
          food: food,
          category: _category,
          initialPortion: portion,
        ),
      ),
    );
  }

  Future<void> _openRecent(MealEntry entry) async {
    final food = await context.read<FoodLibrary>().foodForEntry(entry);
    if (!mounted) return;
    if (food == null) {
      _openQuickAdd(from: entry);
    } else {
      _openFood(food, portion: portionOf(entry, food));
    }
  }

  void _openQuickAdd({MealEntry? from}) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => QuickAddScreen.add(category: _category, template: from),
      ),
    );
  }

  Future<void> _createFood() async {
    final created = await Navigator.of(context).push(
      MaterialPageRoute<CatalogFood>(
        builder: (_) => CustomFoodScreen(initialName: _query.text.trim()),
      ),
    );
    if (created != null && mounted) _openFood(created);
  }

  Future<void> _log(CatalogFood food, Portion portion) => _save(
    (log) async => [await log.logFood(food, portion, category: _category)],
  );

  Future<void> _logAgain(MealEntry entry) => _save(
    (log) => log.copyEntries([entry], to: log.activeDay, category: _category),
  );

  Future<void> _save(
    Future<List<MealEntry>> Function(MealLogProvider) write,
  ) async {
    if (_saving) return; // A double tap must not log twice.
    _saving = true;
    final messenger = ScaffoldMessenger.of(context);
    final log = context.read<MealLogProvider>();
    var added = const <MealEntry>[];
    final saved = await tryWrite(
      messenger,
      () async => added = await write(log),
    );
    if (saved) {
      final entry = added.single;
      showMessage(
        messenger,
        'Added ${entry.foodName}, ${formatWhole(entry.calories)} kcal',
        onUndo: () => tryWrite(messenger, () => log.deleteMeal(entry.id)),
      );
    }
    // Long enough to swallow the second half of a double tap.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _saving = false;
  }
}

class _FoodRow extends StatelessWidget {
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final VoidCallback onAdd;

  const _FoodRow({
    required this.title,
    required this.subtitle,
    required this.onTap,
    required this.onAdd,
  });

  @override
  Widget build(BuildContext context) => ListTile(
    onTap: onTap,
    title: Text(title, maxLines: 2, overflow: TextOverflow.ellipsis),
    subtitle: Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
    contentPadding: const EdgeInsetsDirectional.only(start: 16, end: 4),
    trailing: IconButton(
      tooltip: 'Add $title',
      onPressed: onAdd,
      icon: Icon(
        Icons.add_circle_outline_rounded,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class _Empty extends StatelessWidget {
  final String message;

  const _Empty(this.message);

  @override
  Widget build(BuildContext context) => Align(
    alignment: const Alignment(0, -0.6),
    child: Padding(
      padding: const EdgeInsets.all(32),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodyLarge
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ),
  );
}
