// test/food/food_identity_test.dart
//
// Food ids are what Saved Meals, Favourites and meal plans will point at. If
// one is not reproducible from (source, sourceRef), a catalogue rebuild
// orphans every reference a user has made — the failure Phase 3 called fatal.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/food/food_id.dart';
import 'package:macro_taco/food/food_source.dart';
import 'package:macro_taco/food/gtin.dart';

void main() {
  group('food id construction', () {
    test('namespaces each USDA dataset', () {
      expect(
        FoodId.forSource(FoodSource.usdaFoundation, '747997'),
        'usda:foundation:747997',
      );
      expect(
        FoodId.forSource(FoodSource.usdaSrLegacy, '171077'),
        'usda:sr_legacy:171077',
      );
      expect(
        FoodId.forSource(FoodSource.usdaFndds, '2262079'),
        'usda:fndds:2262079',
      );
      expect(
        FoodId.forSource(FoodSource.usdaBranded, '2032443'),
        'usda:branded:2032443',
      );
    });

    test('is deterministic — same input always gives the same id', () {
      final first = FoodId.forSource(FoodSource.usdaSrLegacy, '171077');
      final second = FoodId.forSource(FoodSource.usdaSrLegacy, '171077');
      expect(first, second);
    });

    test('the same reference in different datasets gives different ids', () {
      // FDC ids are unique across FDC, but namespacing means a future
      // non-USDA source reusing a number cannot collide either.
      expect(
        FoodId.forSource(FoodSource.usdaSrLegacy, '12345'),
        isNot(FoodId.forSource(FoodSource.usdaBranded, '12345')),
      );
    });

    test('custom foods get a UUID in their own namespace', () {
      final id = FoodId.forCustom(() => 'fixed-uuid');
      expect(id, 'custom:fixed-uuid');
      expect(FoodId.sourceOf(id), FoodSource.custom);
    });

    test('two custom foods never share an id', () {
      final ids = List.generate(200, (_) => FoodId.forCustom()).toSet();
      expect(ids.length, 200);
    });

    test('rejects a reference that would produce an unparseable id', () {
      expect(
        () => FoodId.forSource(FoodSource.usdaBranded, ''),
        throwsArgumentError,
      );
      expect(
        () => FoodId.forSource(FoodSource.usdaBranded, '123:456'),
        throwsArgumentError,
      );
    });

    test('rejects an unknown source rather than inventing a namespace', () {
      expect(
        () => FoodId.forSource('not_a_source', '1'),
        throwsArgumentError,
      );
    });
  });

  group('food id parsing', () {
    test('recovers source and reference', () {
      const id = 'usda:sr_legacy:171077';
      expect(FoodId.sourceOf(id), FoodSource.usdaSrLegacy);
      expect(FoodId.sourceRefOf(id), '171077');
    });

    test('round-trips every catalogue source', () {
      for (final source in FoodSource.all) {
        final id = FoodId.forSource(source, 'ref123');
        expect(FoodId.sourceOf(id), source, reason: 'source lost for $source');
        expect(FoodId.sourceRefOf(id), 'ref123');
      }
    });

    test('returns null for malformed ids instead of throwing', () {
      // These arrive from persisted user data and are untrusted.
      for (final bad in [
        null,
        '',
        'no-separator',
        'usda:',
        ':171077',
        'usda::171077',
        'a:b:c:d'
      ]) {
        expect(FoodId.sourceOf(bad), isNull, reason: 'parsed ${bad ?? "null"}');
      }
    });

    test('identifies catalogue-backed ids', () {
      expect(FoodId.isCatalogue('usda:sr_legacy:171077'), isTrue);
      expect(FoodId.isCatalogue('custom:abc'), isFalse);
      expect(FoodId.isCatalogue('garbage'), isFalse);
    });

    test('validates against known sources', () {
      expect(FoodId.isValid('usda:branded:1'), isTrue);
      expect(FoodId.isValid('unknown_source:1'), isFalse);
    });
  });

  group('food source', () {
    test('values are stable strings, never ordinals', () {
      // Persisted directly, so these literals are permanent.
      expect(FoodSource.usdaFoundation, 'usda_foundation');
      expect(FoodSource.usdaSrLegacy, 'usda_sr_legacy');
      expect(FoodSource.usdaFndds, 'usda_fndds');
      expect(FoodSource.usdaBranded, 'usda_branded');
      expect(FoodSource.custom, 'custom');
      expect(FoodSource.remoteCache, 'remote_cache');
    });

    test('ranks lab-analysed generic foods above branded labels', () {
      expect(
        FoodSource.rankingPriorFor(FoodSource.usdaFoundation),
        greaterThan(FoodSource.rankingPriorFor(FoodSource.usdaBranded)),
      );
      expect(
        FoodSource.rankingPriorFor(FoodSource.usdaSrLegacy),
        greaterThan(FoodSource.rankingPriorFor(FoodSource.usdaBranded)),
      );
    });

    test('an unknown source gets a low prior rather than throwing', () {
      expect(FoodSource.rankingPriorFor('from_the_future'), lessThan(50));
    });
  });

  group('GTIN normalisation', () {
    test('UPC-A, EAN-13 and GTIN-14 forms are the same product', () {
      const upcA = '049000050103';
      const ean13 = '0049000050103';
      const gtin14 = '00049000050103';

      expect(Gtin.normalize(upcA), gtin14);
      expect(Gtin.normalize(ean13), gtin14);
      expect(Gtin.normalize(gtin14), gtin14);
      expect(Gtin.sameProduct(upcA, ean13), isTrue);
      expect(Gtin.sameProduct(upcA, gtin14), isTrue);
    });

    test('preserves leading zeros', () {
      // Integer storage would destroy these and merge distinct products.
      expect(Gtin.normalize('00811620021401'), '00811620021401');
      expect(Gtin.normalize('0000000012345678'.substring(2))!.length, 14);
    });

    test('accepts common separators', () {
      expect(Gtin.normalize('0-49000-05010-3'), '00049000050103');
      expect(Gtin.normalize('0 49000 05010 3'), '00049000050103');
    });

    test('does not pad implausibly short codes', () {
      // Padding '12345' to 14 digits would invent a product identity.
      for (final tooShort in ['1', '12', '12345', '1234567']) {
        expect(
          Gtin.normalize(tooShort),
          isNull,
          reason: 'padded $tooShort into a fake GTIN',
        );
      }
    });

    test('accepts GTIN-8, the shortest real format', () {
      expect(Gtin.normalize('12345670'), '00000012345670');
    });

    test('rejects malformed values without throwing', () {
      for (final bad in [
        null,
        '',
        'abc',
        '12345abc678',
        '123456789012345',
        '00000000000000'
      ]) {
        expect(
          Gtin.normalize(bad),
          isNull,
          reason: 'accepted ${bad ?? "null"}',
        );
      }
    });

    test('sameProduct is false when either side is unusable', () {
      expect(Gtin.sameProduct('049000050103', null), isFalse);
      expect(Gtin.sameProduct(null, null), isFalse);
      expect(Gtin.sameProduct('049000050103', 'junk'), isFalse);
    });

    test('check digit validation is available but not applied by normalize',
        () {
      // USDA branded data contains records whose check digit fails; dropping
      // them would lose real products, so it is a quality signal only.
      expect(Gtin.normalize('00049000050103'), isNotNull);
      expect(Gtin.hasValidCheckDigit('00000012345670'), isTrue);
      expect(Gtin.hasValidCheckDigit('00000012345671'), isFalse);
    });
  });
}
