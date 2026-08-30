// lib/food/nutrient_amounts.dart
//
// MISSING IS NOT ZERO
// ===================
//
// Three states must stay distinguishable everywhere in the app:
//
//   known zero      the source measured it and found none      -> 0.0
//   known non-zero  the source measured it                     -> the value
//   unknown         the source never reported it               -> absent
//
// Why it matters: branded label data carries roughly a dozen nutrients against
// 40-90 for lab-analysed foods. Treating absent as zero would silently
// under-report the daily total for anyone logging packaged food, and the
// number would look authoritative while being wrong.
//
// So a missing nutrient is an absent entry, never a stored 0.0, and totals
// carry their own coverage so the UI can say "2 of 3 foods" instead of
// implying completeness it does not have.

import 'nutrient_registry.dart';

/// An immutable set of nutrient amounts, each in its registry canonical unit.
///
/// Absence of a key means *unknown*, not zero.
class NutrientAmounts {
  final Map<String, double> _amounts;

  const NutrientAmounts._(this._amounts);

  /// Empty — every nutrient unknown.
  static const NutrientAmounts empty = NutrientAmounts._(<String, double>{});

  /// Builds from a map of nutrient id to amount in that nutrient's canonical
  /// unit.
  ///
  /// Entries whose nutrient id this build does not recognise are dropped: a
  /// catalogue written by a newer app version may carry nutrients that do not
  /// exist here, and ignoring one value is better than failing to read a food.
  /// Non-finite values are dropped for the same reason.
  factory NutrientAmounts.from(Map<String, double> amounts) {
    final filtered = <String, double>{};
    for (final entry in amounts.entries) {
      if (!NutrientRegistry.isKnown(entry.key)) continue;
      if (!entry.value.isFinite) continue;
      filtered[entry.key] = entry.value;
    }
    return NutrientAmounts._(Map<String, double>.unmodifiable(filtered));
  }

  /// The amount for [nutrientId], or null when unknown.
  ///
  /// A returned 0.0 means "measured as none". Callers must not coalesce null
  /// to zero — that is exactly the bug this type exists to prevent.
  double? operator [](String nutrientId) => _amounts[nutrientId];

  /// Whether a value is recorded for [nutrientId] (including a known zero).
  bool has(String nutrientId) => _amounts.containsKey(nutrientId);

  /// Nutrient ids with a recorded value.
  Iterable<String> get knownIds => _amounts.keys;

  /// Number of nutrients with a recorded value.
  int get length => _amounts.length;

  bool get isEmpty => _amounts.isEmpty;

  bool get isNotEmpty => _amounts.isNotEmpty;

  /// An unmodifiable view for persistence and serialization.
  Map<String, double> asMap() => _amounts;

  /// Every amount scaled by [factor], preserving which nutrients are unknown.
  ///
  /// Scaling never invents a value: a nutrient absent before is absent after.
  NutrientAmounts scaled(double factor) {
    if (!factor.isFinite) return NutrientAmounts.empty;
    return NutrientAmounts._(
      Map<String, double>.unmodifiable(<String, double>{
        for (final entry in _amounts.entries) entry.key: entry.value * factor,
      }),
    );
  }

  /// A copy with [nutrientId] set to [amount].
  NutrientAmounts withAmount(String nutrientId, double amount) {
    if (!NutrientRegistry.isKnown(nutrientId) || !amount.isFinite) return this;
    return NutrientAmounts._(
      Map<String, double>.unmodifiable(<String, double>{
        ..._amounts,
        nutrientId: amount,
      }),
    );
  }

  /// A copy with [nutrientId] returned to the unknown state.
  ///
  /// Distinct from setting it to zero, and that distinction is the point.
  NutrientAmounts withoutAmount(String nutrientId) {
    if (!_amounts.containsKey(nutrientId)) return this;
    final next = Map<String, double>.of(_amounts)..remove(nutrientId);
    return NutrientAmounts._(Map<String, double>.unmodifiable(next));
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! NutrientAmounts) return false;
    if (other._amounts.length != _amounts.length) return false;
    for (final entry in _amounts.entries) {
      if (other._amounts[entry.key] != entry.value) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hashAllUnordered(
        _amounts.entries.map((e) => Object.hash(e.key, e.value)),
      );

  @override
  String toString() => 'NutrientAmounts(${_amounts.length} known)';
}

/// A summed nutrient with the coverage behind it.
///
/// The coverage is not decoration. "Potassium 1,200 mg" across three foods
/// where only two reported potassium is a misleading number; "1,200 mg from 2
/// of 3 foods" is an honest one.
class NutrientTotal {
  /// Which nutrient this totals.
  final String nutrientId;

  /// Sum of the known amounts, in the nutrient's canonical unit.
  ///
  /// Meaningless when [foodsWithData] is zero — check [hasData] first.
  final double amount;

  /// How many contributing items reported this nutrient.
  final int foodsWithData;

  /// How many contributing items there were in total.
  final int totalFoods;

  const NutrientTotal({
    required this.nutrientId,
    required this.amount,
    required this.foodsWithData,
    required this.totalFoods,
  });

  /// A total over nothing at all.
  factory NutrientTotal.none(String nutrientId) => NutrientTotal(
        nutrientId: nutrientId,
        amount: 0,
        foodsWithData: 0,
        totalFoods: 0,
      );

  /// Whether any item reported this nutrient. False means "no data", which the
  /// UI must not render as "0".
  bool get hasData => foodsWithData > 0;

  /// Whether every contributing item reported it.
  bool get isComplete => totalFoods > 0 && foodsWithData == totalFoods;

  /// Whether some but not all items reported it — the case needing a caveat.
  bool get isPartial => hasData && !isComplete;

  /// Fraction of items with data, 0.0 to 1.0.
  double get coverage => totalFoods == 0 ? 0 : foodsWithData / totalFoods;

  /// The canonical unit, or null if this build does not know the nutrient.
  String? get unit => NutrientRegistry.unitOf(nutrientId);

  @override
  String toString() => 'NutrientTotal($nutrientId: $amount ${unit ?? '?'}, '
      '$foodsWithData/$totalFoods)';
}

/// Sums nutrients across items while tracking how many actually reported each.
class NutrientAggregator {
  const NutrientAggregator._();

  /// Totals [nutrientId] across [items].
  ///
  /// Items without the nutrient count towards [NutrientTotal.totalFoods] but
  /// contribute nothing to the sum, which is what makes partial coverage
  /// visible instead of silently deflating the number.
  static NutrientTotal total(
    Iterable<NutrientAmounts> items,
    String nutrientId,
  ) {
    var sum = 0.0;
    var withData = 0;
    var count = 0;

    for (final item in items) {
      count++;
      final value = item[nutrientId];
      if (value != null) {
        sum += value;
        withData++;
      }
    }

    return NutrientTotal(
      nutrientId: nutrientId,
      amount: sum,
      foodsWithData: withData,
      totalFoods: count,
    );
  }

  /// Totals every nutrient in the registry across [items].
  static Map<String, NutrientTotal> totalAll(Iterable<NutrientAmounts> items) {
    final materialised = List<NutrientAmounts>.of(items);
    return <String, NutrientTotal>{
      for (final definition in NutrientRegistry.all)
        definition.id: total(materialised, definition.id),
    };
  }

  /// Totals only the nutrients at least one item reported.
  ///
  /// Useful where showing a long list of "no data" rows would be noise.
  static Map<String, NutrientTotal> totalReported(
    Iterable<NutrientAmounts> items,
  ) {
    final materialised = List<NutrientAmounts>.of(items);
    final ids = <String>{for (final item in materialised) ...item.knownIds};
    return <String, NutrientTotal>{
      for (final id in ids) id: total(materialised, id),
    };
  }
}
