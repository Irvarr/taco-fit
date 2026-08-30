// lib/food/food_id.dart
//
// THE CATALOGUE FOOD ID CONTRACT
// ==============================
//
// A food id is a deterministic, namespaced string:
//
//     usda:sr_legacy:171077
//     usda:branded:2032443
//     custom:2f8a1c94-...-b7
//
// The rule that matters: for catalogue foods the id is a pure function of
// (source, sourceRef). The same USDA record produces the same id on every
// machine, in every catalogue build, forever. Regenerating the catalogue
// cannot renumber anything, so a Saved Meal or Favourite that points at a food
// keeps pointing at it.
//
// This is deliberately NOT:
//   * a per-build UUID          — every rebuild would orphan every reference
//   * a SQLite row id           — assigned by insertion order, unstable
//   * a display name            — names change between USDA releases
//   * a barcode                 — see below
//
// A BARCODE IS NOT AN ID. Several USDA records legitimately share one GTIN as
// manufacturers resubmit labels over time, generic foods have no barcode at
// all, and a barcode can be corrected upstream. Catalogue record identity and
// commercial product identity are different concepts; see Gtin and
// CatalogFood.supersededBy.
//
// Custom and quick-add foods have no upstream reference, so they carry a UUID
// from lib/core/ids.dart inside their own namespace.

import '../core/ids.dart';
import 'food_source.dart';

/// Builds and parses stable catalogue food ids.
class FoodId {
  const FoodId._();

  /// Separator between namespace segments.
  static const String separator = ':';

  /// Prefix shared by every USDA-derived source.
  static const String usdaNamespace = 'usda';

  /// The deterministic id for a catalogue record.
  ///
  /// Throws [ArgumentError] on an empty [sourceRef] or one containing the
  /// separator, because either would produce an id that cannot be parsed back.
  static String forSource(String source, String sourceRef) {
    if (sourceRef.isEmpty) {
      throw ArgumentError.value(sourceRef, 'sourceRef', 'must not be empty');
    }
    if (sourceRef.contains(separator)) {
      throw ArgumentError.value(
        sourceRef,
        'sourceRef',
        'must not contain "$separator"',
      );
    }
    return '${_namespaceFor(source)}$separator$sourceRef';
  }

  /// A new id for a user-created food.
  static String forCustom([IdGenerator? idGenerator]) =>
      '${FoodSource.custom}$separator${(idGenerator ?? Ids.newId)()}';

  /// The source a well-formed id belongs to, or null if it cannot be parsed.
  ///
  /// Never throws: ids arrive from persisted user data and are untrusted.
  static String? sourceOf(String? foodId) => _parse(foodId)?.source;

  /// The upstream reference inside a well-formed id, or null.
  static String? sourceRefOf(String? foodId) => _parse(foodId)?.sourceRef;

  /// Whether [foodId] parses into a source this build recognises.
  static bool isValid(String? foodId) {
    final parsed = _parse(foodId);
    return parsed != null && FoodSource.isKnown(parsed.source);
  }

  /// Whether [foodId] refers to the shipped, replaceable catalogue.
  static bool isCatalogue(String? foodId) {
    final source = sourceOf(foodId);
    return source != null && FoodSource.isCatalogue(source);
  }

  // ─── Private ──────────────────────────────────────────────────────────────

  /// Id prefix per source. Explicit rather than derived from the source string,
  /// so adding a source is a deliberate entry here and never an accident of
  /// how the constant happens to be spelled.
  ///
  /// USDA sources share the `usda` namespace with the dataset as a second
  /// segment, which keeps the originating dataset visible in the id itself.
  static const Map<String, String> _namespaces = <String, String>{
    FoodSource.usdaFoundation: 'usda${separator}foundation',
    FoodSource.usdaSrLegacy: 'usda${separator}sr_legacy',
    FoodSource.usdaFndds: 'usda${separator}fndds',
    FoodSource.usdaBranded: 'usda${separator}branded',
    FoodSource.custom: FoodSource.custom,
    FoodSource.remoteCache: FoodSource.remoteCache,
  };

  static String _namespaceFor(String source) {
    final namespace = _namespaces[source];
    if (namespace == null) {
      throw ArgumentError.value(source, 'source', 'unknown food source');
    }
    return namespace;
  }

  static _ParsedFoodId? _parse(String? foodId) {
    if (foodId == null || foodId.isEmpty) return null;
    final parts = foodId.split(separator);

    if (parts.length == 3 && parts[0] == usdaNamespace) {
      if (parts[1].isEmpty || parts[2].isEmpty) return null;
      return _ParsedFoodId('usda_${parts[1]}', parts[2]);
    }
    if (parts.length == 2) {
      if (parts[0].isEmpty || parts[1].isEmpty) return null;
      return _ParsedFoodId(parts[0], parts[1]);
    }
    return null;
  }
}

class _ParsedFoodId {
  final String source;
  final String sourceRef;

  const _ParsedFoodId(this.source, this.sourceRef);
}
