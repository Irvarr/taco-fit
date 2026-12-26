// tool/build_catalog.dart
//
// Builds the bundled food catalogue from USDA FoodData Central downloads.
//
//   dart run tool/build_catalog.dart --source <dir> [--out assets/catalog]
//
// <dir> holds the three JSON files named in [_inputs], unzipped from
// https://fdc.nal.usda.gov/download-datasets. They are ~280 MB and are never
// committed; the output is a few MB and is.
//
// WHY JSON AND NOT CSV: the October 2026 Foundation CSV was published without
// its food, nutrient and portion tables, and the survey CSV refers to nutrients
// by their pre-2019 numbers (208) rather than ids (1008). The JSON has neither
// problem.
//
// Every decision about what is kept, dropped or renamed is in this file, and
// the counts are written to `catalog_report.json` so a rebuild can be compared
// with the last one. It uses the app's own schema, registry and text
// normalisation, so the two cannot drift.
//
// The data is public domain, published under CC0 1.0. USDA asks to be credited;
// see the Sources screen.

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:macro_taco/database/catalog_metadata.dart';
import 'package:macro_taco/database/catalog_schema.dart';
import 'package:macro_taco/food/food_id.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/nutrient_registry.dart';
import 'package:macro_taco/food/serving.dart';
import 'package:sqlite3/sqlite3.dart';

class _Input {
  final String file;
  final String rootKey;
  final String source;
  const _Input(this.file, this.rootKey, this.source);
}

/// Order matters: Foundation first, so SR Legacy can see what replaces it.
const List<_Input> _inputs = <_Input>[
  _Input(
    'foundation_2026-10-29.json',
    'FoundationFoods',
    FoodSource.usdaFoundation,
  ),
  _Input('sr_legacy_2018-04.json', 'SRLegacyFoods', FoodSource.usdaSrLegacy),
  _Input('fndds_2024-10-31.json', 'SurveyFoods', FoodSource.usdaFndds),
];

const String _fdcRelease =
    'Foundation 2026-10-29, SR Legacy 2018-04, FNDDS 2024-10-31';

/// Left out: this is an adult diary, and infant foods crowd real results.
/// "Babyfood, banana" would otherwise compete with "Bananas, raw".
const Set<String> _excludedCategories = <String>{
  'Baby Foods',
  'Formula, ready-to-feed',
  'Formula, prepared from powder',
  'Formula, prepared from concentrate',
  'Human milk',
};
final RegExp _excludedNames = RegExp(
  r'\b(baby ?food|infant formula|toddler formula|human milk|milk, human)\b',
  caseSensitive: false,
);

class _Food {
  final String id;
  final String source;
  final String sourceRef;
  String name;
  final String? category;
  final String? ndbNumber;
  final Map<String, double> nutrients;
  List<Serving> servings;
  String? supersededBy;

  _Food({
    required this.id,
    required this.source,
    required this.sourceRef,
    required this.name,
    required this.category,
    required this.ndbNumber,
    required this.nutrients,
    required this.servings,
  });
}

void main(List<String> args) {
  final sourceDir = _option(args, '--source');
  if (sourceDir == null) {
    stderr.writeln('usage: dart run tool/build_catalog.dart --source <dir>');
    exitCode = 64;
    return;
  }
  final outDir = _option(args, '--out') ?? 'assets/catalog';

  final dropped = <String, int>{};
  void drop(String source, String reason) =>
      dropped.update('$source: $reason', (n) => n + 1, ifAbsent: () => 1);

  final foods = <_Food>[];
  for (final input in _inputs) {
    final json = jsonDecode(
      File('$sourceDir/${input.file}').readAsStringSync(),
    ) as Map<String, dynamic>;
    for (final record in json[input.rootKey] as List<dynamic>) {
      if (record is! Map<String, dynamic>) continue;
      final food = _parse(record, input.source, drop);
      if (food != null) foods.add(food);
    }
  }

  _simplifyNames(foods);
  _linkSuperseded(foods);

  Directory(outDir).createSync(recursive: true);
  final dbPath = '$outDir/food_catalog.db';
  final version = _write(foods, dbPath);
  // Lets the app know what it is carrying without reading the whole asset.
  File('$outDir/catalog_version.txt').writeAsStringSync('$version\n');

  final report = _report(foods, dropped, version, File(dbPath).lengthSync());
  File('tool/catalog_report.json').writeAsStringSync(
    '${const JsonEncoder.withIndent('  ').convert(report)}\n',
  );
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(report));
}

String? _option(List<String> args, String name) {
  final i = args.indexOf(name);
  return i >= 0 && i + 1 < args.length ? args[i + 1] : null;
}

// ─── Parsing ────────────────────────────────────────────────────────────────

_Food? _parse(
  Map<String, dynamic> record,
  String source,
  void Function(String source, String reason) drop,
) {
  final rawName = '${record['description'] ?? ''}'.trim();
  final category = _categoryOf(record);
  if (rawName.isEmpty) {
    drop(source, 'no name');
    return null;
  }
  if (_excludedCategories.contains(category) ||
      _excludedNames.hasMatch(rawName)) {
    drop(source, 'infant food');
    return null;
  }

  final nutrients = _nutrientsOf(record);
  if (NutrientRegistry.core.any((n) => nutrients[n.id] == null)) {
    // A diary entry needs all four. Showing a blank as 0 would be a lie, and
    // a food that cannot be logged only wastes a search result.
    drop(source, 'missing calories, protein, carbs or fat');
    return null;
  }

  // The most stable reference each dataset offers. Survey fdcIds change with
  // every release while food codes do not; SR Legacy is frozen, so its fdcId
  // is permanent.
  final ref = source == FoodSource.usdaFndds
      ? '${record['foodCode']}'
      : '${record['fdcId']}';

  return _Food(
    id: FoodId.forSource(source, ref),
    source: source,
    sourceRef: ref,
    name: _cleanName(rawName),
    category: category,
    ndbNumber: record['ndbNumber']?.toString(),
    nutrients: nutrients,
    servings: _servingsOf(record, source),
  );
}

String? _categoryOf(Map<String, dynamic> record) {
  final category = record['foodCategory'];
  if (category is Map) return category['description'] as String?;
  final survey = record['wweiaFoodCategory'];
  if (survey is Map) return survey['wweiaFoodCategoryDescription'] as String?;
  return null;
}

/// Amounts per 100 g in the registry's canonical units.
///
/// A nutrient FDC does not report stays absent. Units are checked rather than
/// assumed: an unexpected one is an error, not a number to store anyway.
Map<String, double> _nutrientsOf(Map<String, dynamic> record) {
  final byFdcId = <int, (double, String)>{};
  for (final entry in record['foodNutrients'] as List<dynamic>) {
    final amount = (entry as Map<String, dynamic>)['amount'];
    if (amount is! num) continue;
    final nutrient = entry['nutrient'] as Map<String, dynamic>;
    byFdcId[nutrient['id'] as int] = (
      amount.toDouble(),
      '${nutrient['unitName']}'.toLowerCase().replaceAll('µg', 'ug'),
    );
  }

  final out = <String, double>{};
  for (final definition in NutrientRegistry.all) {
    for (final fdcId in definition.fdcNutrientIds) {
      final found = byFdcId[fdcId];
      if (found == null) continue;
      final (amount, unit) = found;
      if (unit != definition.unit) {
        throw StateError(
          '${definition.id} ($fdcId) in $unit, '
          'expected ${definition.unit}: ${record['description']}',
        );
      }
      // Carbohydrate "by difference" can come out slightly below zero.
      out[definition.id] = amount < 0 ? 0 : amount;
      break;
    }
  }
  return out;
}

/// "Milk, NFS" means "not further specified", which helps nobody.
String _cleanName(String raw) => raw
    .replaceAll(RegExp(r',?\s*\bNFS\b'), '')
    .replaceAll(RegExp(r'\s*\(Includes foods for USDA.*?\)'), '')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

/// Survey names carry coding notes: "Rice, white, cooked, NS as to fat" ("not
/// specified"). Drop the note, unless that would give two foods one name.
void _simplifyNames(List<_Food> foods) {
  final note = RegExp(r',?\s*\bNS as to [^,()]+', caseSensitive: false);
  final taken = <String>{for (final f in foods) '${f.source}|${f.name}'};
  for (final food in foods) {
    final simple = food.name.replaceAll(note, '').trim();
    if (simple.isEmpty || simple == food.name) continue;
    if (taken.add('${food.source}|$simple')) food.name = simple;
  }
}

// ─── Servings ───────────────────────────────────────────────────────────────

/// Portions that are not something a person would pick.
final RegExp _uselessPortion = RegExp(
  r'quantity not specified|guideline amount|yield from|yields|undetermined',
  caseSensitive: false,
);

/// The app always offers grams and ounces itself.
final RegExp _pureMass = RegExp(
  r'^(g|gram|grams|kg|oz|ounce|lb|pound)$',
  caseSensitive: false,
);

final RegExp _leadingAmount = RegExp(r'^(\d+(?:\.\d+)?)\s+(.+)$');

List<Serving> _servingsOf(Map<String, dynamic> record, String source) {
  final portions =
      <Map<String, dynamic>>[
        for (final p in record['foodPortions'] as List<dynamic>? ?? const [])
          p as Map<String, dynamic>,
      ]..sort(
        (a, b) => ((a['sequenceNumber'] as num?) ?? 0).compareTo(
          (b['sequenceNumber'] as num?) ?? 0,
        ),
      );

  final out = <Serving>[];
  final seen = <String>{};
  double? usualGrams;

  for (final portion in portions) {
    final grams = (portion['gramWeight'] as num?)?.toDouble();
    if (grams == null || grams <= 0) continue;

    var amount = (portion['amount'] as num?)?.toDouble() ?? 1.0;
    final unit = (portion['measureUnit'] as Map?)?['name'] as String?;
    final modifier = '${portion['modifier'] ?? ''}'.trim();
    final described = '${portion['portionDescription'] ?? ''}'.trim();

    String description;
    if (source == FoodSource.usdaFndds) {
      if (described.toLowerCase() == 'quantity not specified') {
        // What the survey assumes when someone does not say how much: the
        // best available answer to "a normal amount of this".
        usualGrams = grams;
        continue;
      }
      final match = _leadingAmount.firstMatch(described);
      amount = match == null ? 1.0 : double.parse(match.group(1)!);
      description = match == null ? described : match.group(2)!;
    } else if (unit == 'RACC') {
      description = 'serving';
    } else if (unit == null || unit == 'undetermined') {
      description = modifier;
    } else {
      description = modifier.isEmpty ? unit : '$unit, $modifier';
    }

    description = description
        .replaceAll(RegExp(r',?\s*\bNFS\b'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (description.isEmpty || description.length > 60 || amount <= 0) continue;
    if (_uselessPortion.hasMatch(description)) continue;
    if (_pureMass.hasMatch(description) && amount == 1) continue;
    if (RegExp(r'^(lb|pound)').hasMatch(description)) continue;
    if (!seen.add('$amount|${description.toLowerCase()}')) continue;

    out.add(
      Serving(
        amount: amount,
        description: description,
        grams: grams,
        source: ServingSource.fdcPortion,
      ),
    );
  }
  if (out.isEmpty) return out;

  // Default to the portion nearest the usual amount, else the first listed.
  var defaultIndex = 0;
  final usual = usualGrams;
  if (usual != null) {
    double distance(Serving s) => (math.log(s.grams! / usual)).abs();
    for (var i = 1; i < out.length; i++) {
      if (distance(out[i]) < distance(out[defaultIndex]) - 1e-6) {
        defaultIndex = i;
      }
    }
  }
  return <Serving>[
    for (var i = 0; i < out.length; i++)
      Serving(
        amount: out[i].amount,
        description: out[i].description,
        grams: out[i].grams,
        isDefault: i == defaultIndex,
        source: out[i].source,
      ),
  ];
}

// ─── Linking ────────────────────────────────────────────────────────────────

/// Foundation re-analyses foods SR Legacy already had, under the same NDB
/// number. Keep one searchable: the newer analysis, unless that would lose the
/// household servings, which it then inherits.
void _linkSuperseded(List<_Food> foods) {
  final foundation = <String, _Food>{
    for (final f in foods)
      if (f.source == FoodSource.usdaFoundation && f.ndbNumber != null)
        f.ndbNumber!: f,
  };
  for (final food in foods) {
    if (food.source != FoodSource.usdaSrLegacy) continue;
    final newer = foundation[food.ndbNumber];
    if (newer == null) continue;
    food.supersededBy = newer.id;
    final onlyGeneric = newer.servings.every((s) => s.description == 'serving');
    if (onlyGeneric && food.servings.isNotEmpty) newer.servings = food.servings;
  }
}

// ─── Writing ────────────────────────────────────────────────────────────────

String _write(List<_Food> foods, String path) {
  final file = File(path);
  if (file.existsSync()) file.deleteSync();

  // Content-derived, so the same input always gives the same version and a
  // no-op rebuild does not make every phone reinstall the catalogue.
  final version = 'fdc-2026.10-${_fingerprint(foods)}';

  final db = sqlite3.open(path);
  try {
    db.execute('PRAGMA journal_mode = OFF');
    db.execute('PRAGMA synchronous = OFF');
    CatalogSchema.createStatements.forEach(db.execute);
    db.execute('BEGIN');

    final nutrientKeys = <String, int>{};
    final insertNutrient = db.prepare(
      'INSERT INTO nutrient VALUES (?,?,?,?,?,?,?,?)',
    );
    for (final n in NutrientRegistry.all) {
      nutrientKeys[n.id] = nutrientKeys.length + 1;
      insertNutrient.execute(<Object?>[
        nutrientKeys[n.id],
        n.id,
        n.displayName,
        n.unit,
        n.category,
        n.displayOrder,
        n.defaultShown ? 1 : 0,
        jsonEncode(n.fdcNutrientIds),
      ]);
    }

    final insertFood = db.prepare(
      'INSERT INTO food (${CatalogSchema.foodColumns.join(', ')}) '
      'VALUES (${List.filled(CatalogSchema.foodColumns.length, '?').join(',')})',
    );
    final insertServing = db.prepare(
      'INSERT INTO serving (food_key, description, amount, grams, is_default, '
      'source) VALUES (?,?,?,?,?,?)',
    );
    final insertAmount = db.prepare('INSERT INTO food_nutrient VALUES (?,?,?)');

    var key = 0;
    for (final food in foods) {
      key++;
      insertFood.execute(<Object?>[
        key,
        food.id,
        food.source,
        food.sourceRef,
        food.name,
        CatalogSchema.normalizeSearchText(food.name),
        null, // brand
        food.category,
        null, // barcode
        'g',
        food.nutrients[NutrientId.energyKcal],
        food.nutrients[NutrientId.protein],
        food.nutrients[NutrientId.carbohydrate],
        food.nutrients[NutrientId.fat],
        null, // processing level: USDA does not classify, so neither do we
        FoodSource.rankingPriorFor(food.source),
        0,
        food.supersededBy,
        version,
      ]);
      for (final s in food.servings) {
        insertServing.execute(<Object?>[
          key,
          s.description,
          s.amount,
          s.grams,
          s.isDefault ? 1 : 0,
          s.source,
        ]);
      }
      for (final n in NutrientRegistry.extended) {
        final amount = food.nutrients[n.id];
        if (amount != null) {
          insertAmount.execute(<Object?>[key, nutrientKeys[n.id], amount]);
        }
      }
    }

    final metadata = CatalogMetadata(
      schemaVersion: CatalogSchema.schemaVersion,
      catalogVersion: version,
      fdcRelease: _fdcRelease,
      // Fixed so a rebuild from the same input is byte-identical.
      builtAt: DateTime.utc(2026, 10, 29),
      ftsTokenizer: CatalogSchema.ftsTokenizer,
      foodCount: foods.length,
    );
    final insertMeta = db.prepare('INSERT INTO catalog_meta VALUES (?,?)');
    metadata.toMap().forEach((k, v) => insertMeta.execute(<Object?>[k, v]));

    db.execute(CatalogSchema.populateFts);
    db.execute('COMMIT');
    db.execute("INSERT INTO food_fts(food_fts) VALUES ('optimize')");
    db.execute('ANALYZE');
    // Opened read-only on device, where WAL side files could not be created.
    db.execute('PRAGMA journal_mode = DELETE');
    db.execute('VACUUM');
  } finally {
    db.close();
  }
  return version;
}

/// FNV-1a over everything that ends up in the file.
String _fingerprint(List<_Food> foods) {
  var hash = 0x811c9dc5;
  void add(String value) {
    for (final unit in value.codeUnits) {
      hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
    }
  }

  for (final f in foods) {
    add('${f.id}|${f.name}|${f.category}|${f.supersededBy}');
    f.nutrients.forEach((k, v) => add('$k=$v'));
    for (final s in f.servings) {
      add('${s.amount}|${s.description}|${s.grams}|${s.isDefault}');
    }
  }
  return hash.toRadixString(16).padLeft(8, '0');
}

Map<String, Object> _report(
  List<_Food> foods,
  Map<String, int> dropped,
  String version,
  int bytes,
) {
  int count(bool Function(_Food) test) => foods.where(test).length;
  return <String, Object>{
    'catalogVersion': version,
    'fdcRelease': _fdcRelease,
    'bytes': bytes,
    'foods': foods.length,
    'searchable': count((f) => f.supersededBy == null),
    'bySource': <String, int>{
      for (final i in _inputs) i.source: count((f) => f.source == i.source),
    },
    'withServings': count((f) => f.servings.isNotEmpty),
    'servings': foods.fold<int>(0, (n, f) => n + f.servings.length),
    'dropped': dropped,
    'nutrientCoverage': <String, int>{
      for (final n in NutrientRegistry.extended)
        n.id: count((f) => f.nutrients.containsKey(n.id)),
    },
  };
}
