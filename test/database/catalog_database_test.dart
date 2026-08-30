// test/database/catalog_database_test.dart
//
// A catalogue file arrives as bytes from a build pipeline this code never
// runs. It has to be vetted before anything trusts it, and rejected without
// consequence when it is wrong — the catalogue holds no user data, so refusing
// one costs a degraded search and nothing else.
//
// The case worth the most here is the unpopulated FTS index: it opens cleanly,
// passes every structural check, and makes every search return nothing. Only
// querying the index catches it.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/catalog_database.dart';
import 'package:macro_taco/database/catalog_metadata.dart';
import 'package:macro_taco/database/catalog_schema.dart';
import 'package:sqlite3/sqlite3.dart';

import '../support/catalog_fixture.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('taco_catalog_db_');
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  String path(String name) =>
      '${directory.path}${Platform.pathSeparator}$name';

  group('opening a valid catalogue', () {
    test('reads its self-description', () {
      final file = CatalogFixture.write(path('good.db'));
      final catalog = CatalogDatabase.open(file.path);
      addTearDown(catalog.close);

      expect(catalog.metadata.catalogVersion, CatalogFixture.version);
      expect(catalog.metadata.schemaVersion, CatalogSchema.schemaVersion);
      expect(catalog.metadata.fdcRelease, CatalogFixture.fdcRelease);
      expect(catalog.metadata.ftsTokenizer, CatalogSchema.ftsTokenizer);
      expect(catalog.metadata.builtAt, isNotNull);
    });

    test('is opened read-only, so nothing can write to it', () {
      // The catalogue is a build artefact replaced wholesale on update.
      // Anything written into it would be silently discarded, so writing is
      // made impossible rather than merely discouraged.
      final file = CatalogFixture.write(path('readonly.db'));
      final catalog = CatalogDatabase.open(file.path);
      addTearDown(catalog.close);

      expect(
        () => catalog.database.execute(
          "INSERT INTO catalog_meta (key, value) VALUES ('x', 'y')",
        ),
        throwsA(isA<SqliteException>()),
      );
    });

    test('validates', () {
      final file = CatalogFixture.write(path('valid.db'));
      final validation = CatalogDatabase.validateFile(file.path);

      expect(validation.isValid, isTrue, reason: validation.toString());
      expect(validation.metadata!.foodCount, CatalogFixture.foods.length);
    });
  });

  group('rejecting a catalogue this build cannot use', () {
    test('an index that was never populated', () {
      // Opens fine, answers every structural question, returns nothing for
      // every search. This is the failure the smoke query exists for.
      final file = CatalogFixture.write(path('empty_fts.db'),
          populateFts: false);
      final validation = CatalogDatabase.validateFile(file.path);

      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('never populated'));
    });

    test('a schema version from a different app build', () {
      final file = CatalogFixture.write(path('future.db'), schemaVersion: 99);
      final validation = CatalogDatabase.validateFile(file.path);

      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('schema version 99'));
    });

    test('a different FTS tokenizer', () {
      // A catalogue stemmed differently from the queries would drop results
      // with no error anywhere.
      final file = CatalogFixture.write(
        path('tokenizer.db'),
        ftsTokenizer: 'unicode61',
      );
      final validation = CatalogDatabase.validateFile(file.path);

      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('tokenizer'));
    });

    test('missing catalog_meta rows', () {
      final file =
          CatalogFixture.write(path('nometa.db'), includeMeta: false);
      final validation = CatalogDatabase.validateFile(file.path);

      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('catalog_meta'));
      expect(validation.metadata, isNull);
    });

    test('a database that is not a catalogue at all', () {
      final other = File(path('other.db'));
      final db = sqlite3.open(other.path);
      db.execute('CREATE TABLE unrelated (x TEXT)');
      db.close();

      final validation = CatalogDatabase.validateFile(other.path);

      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('missing tables'));
    });

    test('a file that is not a database', () {
      final junk = File(path('junk.db'));
      junk.writeAsBytesSync(Uint8List.fromList(List<int>.filled(512, 7)));

      final validation = CatalogDatabase.validateFile(junk.path);
      expect(validation.isValid, isFalse);
    });

    test('a file that does not exist', () {
      final validation = CatalogDatabase.validateFile(path('absent.db'));
      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('cannot open'));
    });

    test('a catalogue with no foods', () {
      final file = CatalogFixture.write(path('nofoods.db'),
          foods: const <FixtureFood>[]);
      final validation = CatalogDatabase.validateFile(file.path);

      expect(validation.isValid, isFalse);
      expect(validation.problems.join(' '), contains('no foods'));
    });

    test('open() throws rather than returning something half-usable', () {
      final file = CatalogFixture.write(path('bad.db'), schemaVersion: 99);
      expect(
        () => CatalogDatabase.open(file.path),
        throwsA(isA<CatalogUnusableException>()),
      );
    });

    test('validation never throws, whatever the input', () {
      for (final candidate in <String>[
        path('absent.db'),
        directory.path,
        '',
      ]) {
        expect(CatalogDatabase.validateFile(candidate).isValid, isFalse);
      }
    });
  });

  group('metadata', () {
    test('round-trips through catalog_meta', () {
      final original = CatalogMetadata(
        schemaVersion: CatalogSchema.schemaVersion,
        catalogVersion: '2026.08-1',
        fdcRelease: '2026-04',
        builtAt: DateTime.utc(2026, 8, 1, 12),
        ftsTokenizer: CatalogSchema.ftsTokenizer,
        foodCount: 51234,
      );

      final revived = CatalogMetadata.fromMap(original.toMap())!;

      expect(revived.catalogVersion, '2026.08-1');
      expect(revived.fdcRelease, '2026-04');
      expect(revived.builtAt, original.builtAt);
      expect(revived.foodCount, 51234);
      expect(revived.compatibility.isCompatible, isTrue);
    });

    test('refuses to guess when a required key is missing', () {
      for (final key in CatalogSchema.requiredMetaKeys) {
        final rows = <String, String>{
          CatalogSchema.metaSchemaVersion: '${CatalogSchema.schemaVersion}',
          CatalogSchema.metaCatalogVersion: 'v1',
          CatalogSchema.metaFdcRelease: '2026-04',
          CatalogSchema.metaBuiltAt: '2026-08-01T00:00:00Z',
        }..remove(key);

        expect(CatalogMetadata.fromMap(rows), isNull, reason: 'missing $key');
      }
    });

    test('a non-numeric schema version is not a catalogue', () {
      expect(
        CatalogMetadata.fromMap(<String, String>{
          CatalogSchema.metaSchemaVersion: 'one',
          CatalogSchema.metaCatalogVersion: 'v1',
          CatalogSchema.metaFdcRelease: '2026-04',
          CatalogSchema.metaBuiltAt: '2026-08-01T00:00:00Z',
        }),
        isNull,
      );
    });

    test('an unrecorded tokenizer is allowed', () {
      // It is optional metadata; only a recorded mismatch is a problem.
      const metadata = CatalogMetadata(
        schemaVersion: CatalogSchema.schemaVersion,
        catalogVersion: 'v1',
        fdcRelease: '2026-04',
      );
      expect(metadata.compatibility.isCompatible, isTrue);
    });

    test('an unparseable build date does not invalidate the catalogue', () {
      final metadata = CatalogMetadata.fromMap(<String, String>{
        CatalogSchema.metaSchemaVersion: '${CatalogSchema.schemaVersion}',
        CatalogSchema.metaCatalogVersion: 'v1',
        CatalogSchema.metaFdcRelease: '2026-04',
        CatalogSchema.metaBuiltAt: 'sometime',
      })!;

      expect(metadata.builtAt, isNull);
      expect(metadata.compatibility.isCompatible, isTrue);
    });
  });
}
