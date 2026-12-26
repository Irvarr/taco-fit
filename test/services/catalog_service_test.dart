// test/services/catalog_service_test.dart
//
// Startup composition: probe SQLite, install the newest usable catalogue, open
// it, hand back a repository.
//
// The property that matters is that there is only one shape of answer. Whether
// the catalogue installs, is rejected, or was never there at all, callers get a
// FoodRepository they can call — an unavailable one answers every query with
// nothing rather than throwing or being null. Screens that branch on null are
// how "no catalogue" turns into a crash.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/food/food_repository.dart';
import 'package:macro_taco/food/sqlite_food_repository.dart';
import 'package:macro_taco/services/catalog_installer.dart';
import 'package:macro_taco/services/catalog_service.dart';

import '../support/catalog_fixture.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('taco_catalog_service_');
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  group('with a usable catalogue', () {
    test('installs, opens and serves search', () async {
      final status = await CatalogService.prepare(
        source: BytesCatalogSource(CatalogFixture.bytes()),
        directory: directory,
      );
      addTearDown(status.close);

      expect(status.isAvailable, isTrue);
      expect(status.outcome, CatalogInstallOutcome.installed);
      expect(status.problems, isEmpty);
      expect(status.metadata!.catalogVersion, CatalogFixture.version);
      expect(status.repository, isA<SqliteFoodRepository>());

      final results = await status.repository.search('broccoli');
      expect(results.single.id, CatalogFixture.broccoliRaw);
    });

    test('reports what the bundled SQLite can do', () async {
      final status = await CatalogService.prepare(
        source: BytesCatalogSource(CatalogFixture.bytes()),
        directory: directory,
      );
      addTearDown(status.close);

      expect(status.capabilities.supportsCatalog, isTrue);
      expect(status.capabilities.libraryVersion, isNotEmpty);
    });

    test('a second start does not reinstall it', () async {
      final first = await CatalogService.prepare(
        source: BytesCatalogSource(CatalogFixture.bytes()),
        directory: directory,
      );
      first.close();

      final second = await CatalogService.prepare(
        source: BytesCatalogSource(
          CatalogFixture.bytes(),
          declaredVersion: CatalogFixture.version,
        ),
        directory: directory,
      );
      addTearDown(second.close);

      expect(second.outcome, CatalogInstallOutcome.alreadyCurrent);
      expect(second.isAvailable, isTrue);
    });
  });

  group('without one', () {
    test('degrades to a repository that serves nothing', () async {
      final status = await CatalogService.prepare(
        source: const BytesCatalogSource(null),
        directory: directory,
      );

      expect(status.isAvailable, isFalse);
      expect(status.repository, isA<UnavailableFoodRepository>());
      expect(status.metadata, isNull);
      expect(status.problems, isNotEmpty);

      // Every entry point answers, and none of them throws.
      expect(await status.repository.search('chicken'), isEmpty);
      expect(
        await status.repository.getById(CatalogFixture.eggWholeRaw),
        isNull,
      );
      expect(await status.repository.getByIds(<String>['a', 'b']), isEmpty);
      expect(await status.repository.getByBarcode('00811620021401'), isNull);
      expect(await status.repository.currentVersionOf('x'), isNull);
    });

    test('a rejected catalogue degrades and says why', () async {
      final status = await CatalogService.prepare(
        source: BytesCatalogSource(CatalogFixture.bytes(schemaVersion: 99)),
        directory: directory,
      );

      expect(status.isAvailable, isFalse);
      expect(status.outcome, CatalogInstallOutcome.unavailable);
      expect(status.problems.join(' '), contains('schema version 99'));
    });

    test('an unwritable directory degrades rather than throwing', () async {
      // A file where the directory should be: creating it must fail.
      final blocked = File('${directory.path}${Platform.pathSeparator}blocked')
        ..writeAsStringSync('not a directory');

      final status = await CatalogService.prepare(
        source: BytesCatalogSource(CatalogFixture.bytes()),
        directory: Directory(blocked.path),
      );

      expect(status.isAvailable, isFalse);
      expect(status.problems, isNotEmpty);
    });

    test('closing an unavailable status is harmless', () async {
      final status = await CatalogService.prepare(
        source: const BytesCatalogSource(null),
        directory: directory,
      );
      expect(status.close, returnsNormally);
    });
  });
}
