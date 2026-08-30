// lib/food/serving.dart
//
// SERVINGS ARE VALUES, NOT ROWS
// =============================
//
// A Serving is compared, stored and referenced **by value**. It deliberately
// carries no database id.
//
// Phase 3 demonstrated why: catalogue `serving.id` is an INTEGER PRIMARY KEY
// assigned by insertion order, so when one food is withdrawn from a later USDA
// release every id after it shifts. A Saved Meal that had stored "serving id 1"
// would silently resolve to a different food's serving — wrong grams, wrong
// calories, no error. See docs/food_architecture_review.md §10.
//
// So durable user data stores (amount, description, grams) directly. The
// integer id stays inside the catalogue as a join key and never escapes the
// repository layer.
//
// KNOWN vs UNKNOWN GRAMS
//
//   Serving(1, 'cup', grams: 240)     convertible — scale nutrition from it
//   Serving(1, 'container')           a real serving with no known weight
//
// Never infer grams from the description text. "1 container" of yogurt could
// be 150 g or 500 g, and a guess produces confident, wrong calories.

/// Where a serving came from. Persisted as a string, never an ordinal.
class ServingSource {
  const ServingSource._();

  /// A measured portion from FDC `food_portion`.
  static const String fdcPortion = 'fdc_portion';

  /// A label serving from FDC branded data.
  static const String fdcLabel = 'fdc_label';

  /// The synthesised gram fallback every food has.
  static const String grams = 'grams';

  /// Entered by the user on a custom food.
  static const String userDefined = 'user_defined';

  static const List<String> all = <String>[
    fdcPortion,
    fdcLabel,
    grams,
    userDefined,
  ];
}

/// One way of measuring out a food.
class Serving {
  /// How many of [description]. Usually 1, but "2 tbsp" is amount 2.
  final double amount;

  /// The unit or portion, as shown: 'cup', 'container', 'slice', 'g'.
  final String description;

  /// Mass of the whole serving in grams, or null when not known.
  ///
  /// Null is a real, expected state — roughly a tenth of branded servings have
  /// no usable weight — and must never be replaced with a guess.
  final double? grams;

  /// Whether this is the food's preferred serving.
  final bool isDefault;

  /// Provenance. See [ServingSource].
  final String source;

  const Serving({
    required this.amount,
    required this.description,
    this.grams,
    this.isDefault = false,
    this.source = ServingSource.fdcPortion,
  });

  /// The gram fallback that every food supports, because catalogue nutrition
  /// is stored per 100 base units.
  const Serving.grams(double gramAmount, {this.isDefault = false})
      : amount = gramAmount,
        description = 'g',
        grams = gramAmount,
        source = ServingSource.grams;

  /// Whether this serving can be converted to a mass.
  bool get isConvertible => grams != null && grams! > 0;

  /// Grams for [quantity] of this serving, or null if not convertible.
  ///
  /// Returning null rather than throwing keeps the "unknown stays unknown"
  /// rule at every layer: the caller decides how to present it.
  double? gramsFor(double quantity) {
    final g = grams;
    if (g == null || !quantity.isFinite) return null;
    return g * quantity;
  }

  /// How the serving reads in the UI: '1 cup', '2 tbsp', '100 g'.
  String get label {
    final rounded = amount == amount.roundToDouble()
        ? amount.toStringAsFixed(0)
        : amount.toString();
    return '$rounded $description';
  }

  Serving copyWith({
    double? amount,
    String? description,
    double? grams,
    bool? isDefault,
    String? source,
  }) {
    return Serving(
      amount: amount ?? this.amount,
      description: description ?? this.description,
      grams: grams ?? this.grams,
      isDefault: isDefault ?? this.isDefault,
      source: source ?? this.source,
    );
  }

  /// Value-based serialization, for durable user references.
  ///
  /// Note what is absent: any database identifier. This map is everything a
  /// Saved Meal needs to render and scale a serving without the catalogue.
  Map<String, dynamic> toJson() => <String, dynamic>{
        'amount': amount,
        'description': description,
        if (grams != null) 'grams': grams,
        'isDefault': isDefault,
        'source': source,
      };

  /// Rebuilds from [toJson]. Returns null on malformed input rather than
  /// throwing — persisted values are untrusted.
  static Serving? fromJson(Map<String, dynamic>? json) {
    if (json == null) return null;
    final amount = _toDouble(json['amount']);
    final description = json['description'];
    if (amount == null || description is! String || description.isEmpty) {
      return null;
    }
    final source = json['source'];
    return Serving(
      amount: amount,
      description: description,
      grams: _toDouble(json['grams']),
      isDefault: json['isDefault'] == true,
      source: source is String && source.isNotEmpty
          ? source
          : ServingSource.fdcPortion,
    );
  }

  static double? _toDouble(Object? value) {
    if (value is num) {
      final result = value.toDouble();
      return result.isFinite ? result : null;
    }
    return null;
  }

  /// Equality is by value, which is what makes a serving safe to store in a
  /// durable reference and compare later against a rebuilt catalogue.
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Serving &&
          amount == other.amount &&
          description == other.description &&
          grams == other.grams &&
          isDefault == other.isDefault &&
          source == other.source;

  @override
  int get hashCode =>
      Object.hash(amount, description, grams, isDefault, source);

  @override
  String toString() =>
      'Serving($label${grams != null ? ' = ${grams}g' : ' = unknown'})';
}
