// lib/food/catalog_build_config.dart
//
// Configuration for the Phase 5 catalogue build pipeline.
//
// This is the *contract*, not the pipeline. It exists now so that when Phase 5
// implements the deterministic branded curation described in
// docs/food_architecture_review.md §8, every threshold it needs already has a
// named, serializable home — and so nothing in this phase can quietly harden a
// synthetic-corpus guess into a production constant.
//
// Every default is provisional. The real FDC bulk data could not be downloaded
// during research, so Phase 5 must generate at several caps against real data
// and choose on measured size, latency and category coverage. `50000` below is
// a starting point, not a finding.
//
// Serializable so the offline build tooling can read one file and produce a
// catalogue whose parameters are recorded rather than implied.

/// Filters deciding whether a branded record is eligible at all.
///
/// Applied before any scoring: a record failing any of these is dropped, not
/// ranked lower.
class BrandedEligibilityConfig {
  /// Require `market_country` to be the United States.
  final bool requireUsMarket;

  /// Drop records whose discontinued date has passed.
  final bool excludeDiscontinued;

  /// Require a barcode that normalises to a valid GTIN-14.
  final bool requireValidGtin;

  /// Plausible energy range per 100 g. Outside this, the record is bad data.
  final double minKcalPer100;
  final double maxKcalPer100;

  /// Require protein, carbohydrate and fat all present.
  final bool requireAllMacros;

  /// Allowed disagreement between stated energy and Atwater-computed energy
  /// (protein*4 + carb*4 + fat*9), as a fraction.
  ///
  /// Zero-energy foods with zero macros — water, diet soda — are exempt.
  final double atwaterTolerance;

  /// Require a serving with a mass unit, or a household serving string.
  final bool requireUsableServing;

  /// Require a brand owner or brand name.
  final bool requireBrand;

  /// Minimum product-name length.
  final int minNameLength;

  /// Reject names that are mostly digits and punctuation — raw SKU noise.
  final double maxNameDigitRatio;

  /// Require a non-empty branded food category.
  final bool requireCategory;

  const BrandedEligibilityConfig({
    this.requireUsMarket = true,
    this.excludeDiscontinued = true,
    this.requireValidGtin = true,
    this.minKcalPer100 = 0,
    this.maxKcalPer100 = 900,
    this.requireAllMacros = true,
    this.atwaterTolerance = 0.30,
    this.requireUsableServing = true,
    this.requireBrand = true,
    this.minNameLength = 3,
    this.maxNameDigitRatio = 0.8,
    this.requireCategory = true,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'requireUsMarket': requireUsMarket,
        'excludeDiscontinued': excludeDiscontinued,
        'requireValidGtin': requireValidGtin,
        'minKcalPer100': minKcalPer100,
        'maxKcalPer100': maxKcalPer100,
        'requireAllMacros': requireAllMacros,
        'atwaterTolerance': atwaterTolerance,
        'requireUsableServing': requireUsableServing,
        'requireBrand': requireBrand,
        'minNameLength': minNameLength,
        'maxNameDigitRatio': maxNameDigitRatio,
        'requireCategory': requireCategory,
      };
}

/// Weights for ranking eligible branded records against each other.
class BrandedScoreWeights {
  /// Fraction of the extended registry the record populates.
  final double nutrientCompleteness;

  /// Has a serving convertible to a mass.
  final double massServing;

  /// Name reads like a product, not a SKU.
  final double nameQuality;

  /// Recently available upstream.
  final double recency;

  /// How recent counts as recent.
  final int recencyMonths;

  const BrandedScoreWeights({
    this.nutrientCompleteness = 3.0,
    this.massServing = 2.0,
    this.nameQuality = 1.0,
    this.recency = 1.0,
    this.recencyMonths = 24,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'nutrientCompleteness': nutrientCompleteness,
        'massServing': massServing,
        'nameQuality': nameQuality,
        'recency': recency,
        'recencyMonths': recencyMonths,
      };
}

/// The whole branded curation stage.
class BrandedCurationConfig {
  /// How many branded records to keep.
  ///
  /// **Provisional.** Phase 5 generates at [candidateTargets] against real data
  /// and picks on measured evidence. Do not treat this number as a finding.
  final int targetCount;

  /// Caps to generate and compare in Phase 5.
  final List<int> candidateTargets;

  final BrandedEligibilityConfig eligibility;
  final BrandedScoreWeights weights;

  /// Exponent for per-category quota allocation.
  ///
  /// 0.5 gives quota proportional to the square root of category size: large
  /// categories still dominate, but a category whose suppliers submit
  /// aggressively cannot consume the entire budget. 1.0 would be strictly
  /// proportional; 0.0 an equal split.
  final double categoryQuotaExponent;

  /// Floor so a small category is never squeezed to nothing.
  final int minPerCategory;

  /// Collapse records sharing a GTIN to one current record, marking the losers
  /// superseded. This is what makes barcode lookup single-valued.
  final bool collapseByGtin;

  /// Also collapse `(brand, normalised name)` duplicates after GTIN collapse.
  final bool collapseByBrandAndName;

  /// Package-size tokens stripped before comparing names, so "12 oz" and
  /// "Family Size" variants of one product collapse together.
  final List<String> packageSizeTokens;

  const BrandedCurationConfig({
    this.targetCount = 50000,
    this.candidateTargets = const <int>[25000, 50000, 100000],
    this.eligibility = const BrandedEligibilityConfig(),
    this.weights = const BrandedScoreWeights(),
    this.categoryQuotaExponent = 0.5,
    this.minPerCategory = 25,
    this.collapseByGtin = true,
    this.collapseByBrandAndName = true,
    this.packageSizeTokens = const <String>[
      'oz',
      'fl oz',
      'lb',
      'lbs',
      'g',
      'kg',
      'ml',
      'l',
      'ct',
      'count',
      'pack',
      'pk',
      'family size',
      'value pack',
      'single serve',
      'party size',
      'snack size',
    ],
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'targetCount': targetCount,
        'candidateTargets': candidateTargets,
        'eligibility': eligibility.toJson(),
        'weights': weights.toJson(),
        'categoryQuotaExponent': categoryQuotaExponent,
        'minPerCategory': minPerCategory,
        'collapseByGtin': collapseByGtin,
        'collapseByBrandAndName': collapseByBrandAndName,
        'packageSizeTokens': packageSizeTokens,
      };
}

/// Which USDA datasets a catalogue build includes.
class DatasetInclusionConfig {
  /// Foundation Foods — highest quality, small. Always included.
  final bool includeFoundation;

  /// SR Legacy — broadest generic coverage. Always included.
  final bool includeSrLegacy;

  /// FNDDS survey foods — prepared and mixed dishes.
  ///
  /// A flag because its value is asserted rather than measured: it is the
  /// least certain inclusion, and it must be droppable on evidence without a
  /// schema change. The running app neither knows nor cares which way this
  /// went.
  final bool includeFndds;

  /// Branded Foods, subject to [BrandedCurationConfig].
  final bool includeBranded;

  /// Discard FNDDS ingredient-decomposition tables, which dominate its 1.6 GB
  /// while adding nothing a tracker uses.
  final bool fnddsFoodsOnly;

  const DatasetInclusionConfig({
    this.includeFoundation = true,
    this.includeSrLegacy = true,
    this.includeFndds = true,
    this.includeBranded = true,
    this.fnddsFoodsOnly = true,
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'includeFoundation': includeFoundation,
        'includeSrLegacy': includeSrLegacy,
        'includeFndds': includeFndds,
        'includeBranded': includeBranded,
        'fnddsFoodsOnly': fnddsFoodsOnly,
      };
}

/// Everything the Phase 5 build pipeline needs.
class CatalogBuildConfig {
  /// Identifies this catalogue build; written to `catalog_meta`.
  final String catalogVersion;

  /// Upstream FDC release this derives from.
  final String fdcRelease;

  final DatasetInclusionConfig datasets;
  final BrandedCurationConfig branded;

  /// Runtime search defaults shipped alongside the catalogue.
  final Map<String, dynamic> searchDefaults;

  const CatalogBuildConfig({
    this.catalogVersion = 'unset',
    this.fdcRelease = 'unset',
    this.datasets = const DatasetInclusionConfig(),
    this.branded = const BrandedCurationConfig(),
    this.searchDefaults = const <String, dynamic>{},
  });

  Map<String, dynamic> toJson() => <String, dynamic>{
        'catalogVersion': catalogVersion,
        'fdcRelease': fdcRelease,
        'datasets': datasets.toJson(),
        'branded': branded.toJson(),
        'searchDefaults': searchDefaults,
      };

  /// Whether this config still carries provisional defaults rather than values
  /// chosen against real FDC data.
  ///
  /// Phase 5 sets a real [catalogVersion] and [fdcRelease] once it has
  /// measured. Until then this is true and every size or count derived from
  /// this config is an estimate.
  bool get isProvisional => catalogVersion == 'unset' || fdcRelease == 'unset';
}
