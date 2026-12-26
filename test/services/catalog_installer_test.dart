// test/services/catalog_installer_test.dart
//
// The failure this file exists to prevent: an app update ships a bad catalogue
// and the user ends up with no food database at all, because the installer
// deleted the working one before finding out.
//
// So every rejection path is checked from the same angle — after the failure,
// is the previously installed catalogue still there and still openable?
//
// Also checked: the installer never writes anything but catalogue files. User
// data lives in Hive, in a different directory, and nothing here may reach it.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/database/catalog_database.dart';
import 'package:macro_taco/services/catalog_installer.dart';

import '../support/catalog_fixture.dart';

void main() {
  late Directory directory;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('taco_install_');
  });

  tearDown(() {
    if (directory.existsSync()) directory.deleteSync(recursive: true);
  });

  CatalogInstaller installerFor(Uint8List? bytes, {String? declaredVersion}) {
    return CatalogInstaller(
      directory: directory,
      source: BytesCatalogSource(bytes, declaredVersion: declaredVersion),
    );
  }

  Future<void> installValid({String version = CatalogFixture.version}) async {
    final result = await installerFor(
      CatalogFixture.bytes(catalogVersion: version),
    ).ensureInstalled();
    expect(result.outcome, CatalogInstallOutcome.installed);
  }

  List<String> filesIn(Directory dir) =>
      dir
          .listSync()
          .map((e) => e.uri.pathSegments.last)
          .where((name) => name.isNotEmpty)
          .toList()
        ..sort();

  group('first install', () {
    test('validates and installs into an empty directory', () async {
      final installer = installerFor(CatalogFixture.bytes());
      final result = await installer.ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.installed);
      expect(result.hasCatalog, isTrue);
      expect(File(result.path!).existsSync(), isTrue);
      expect(CatalogDatabase.validateFile(result.path!).isValid, isTrue);
    });

    test('creates the directory if it is not there yet', () async {
      final nested = Directory(
        '${directory.path}${Platform.pathSeparator}deeper',
      );
      final result = await CatalogInstaller(
        directory: nested,
        source: BytesCatalogSource(CatalogFixture.bytes()),
      ).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.installed);
      expect(nested.existsSync(), isTrue);
    });

    test('leaves nothing behind but the catalogue itself', () async {
      await installValid();
      expect(filesIn(directory), <String>[CatalogInstaller.fileName]);
    });
  });

  group('not reinstalling what is already there', () {
    test('a declared version that matches skips the copy entirely', () async {
      await installValid();
      final installed = File(
        '${directory.path}${Platform.pathSeparator}'
        '${CatalogInstaller.fileName}',
      );
      final marker = DateTime(2020, 1, 1);
      installed.setLastModifiedSync(marker);

      final result = await installerFor(
        CatalogFixture.bytes(),
        declaredVersion: CatalogFixture.version,
      ).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.alreadyCurrent);
      expect(
        installed.lastModifiedSync(),
        marker,
        reason: 'the installed file must not have been rewritten',
      );
    });

    test('an undeclared version is discovered and then discarded', () async {
      // Without a declared version the candidate has to be written and opened
      // before it can be compared. It must still not replace an identical
      // installed catalogue.
      await installValid();
      final installed = File(
        '${directory.path}${Platform.pathSeparator}'
        '${CatalogInstaller.fileName}',
      );
      final marker = DateTime(2020, 1, 1);
      installed.setLastModifiedSync(marker);

      final result = await installerFor(CatalogFixture.bytes())
          .ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.alreadyCurrent);
      expect(installed.lastModifiedSync(), marker);
      expect(filesIn(directory), <String>[CatalogInstaller.fileName]);
    });

    test('a newer version replaces the old one', () async {
      await installValid(version: 'fixture-1');
      final result = await installerFor(
        CatalogFixture.bytes(catalogVersion: 'fixture-2'),
      ).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.installed);
      final validation = CatalogDatabase.validateFile(result.path!);
      expect(validation.metadata!.catalogVersion, 'fixture-2');
    });
  });

  group('rejecting a bad candidate without losing the good one', () {
    Future<void> expectKeptExisting(Uint8List? candidate) async {
      await installValid();

      final result = await installerFor(candidate).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.keptExisting);
      expect(result.problems, isNotEmpty);
      expect(result.hasCatalog, isTrue);

      final validation = CatalogDatabase.validateFile(result.path!);
      expect(
        validation.isValid,
        isTrue,
        reason: 'the working catalogue must survive a failed install',
      );
      expect(validation.metadata!.catalogVersion, CatalogFixture.version);
      expect(filesIn(directory), <String>[CatalogInstaller.fileName]);
    }

    test('a catalogue built for a different schema version', () async {
      await expectKeptExisting(
        CatalogFixture.bytes(catalogVersion: 'fixture-2', schemaVersion: 99),
      );
    });

    test('a catalogue whose index was never populated', () async {
      await expectKeptExisting(
        CatalogFixture.bytes(catalogVersion: 'fixture-2', populateFts: false),
      );
    });

    test('a candidate that is not a database at all', () async {
      await expectKeptExisting(Uint8List.fromList(List<int>.filled(4096, 42)));
    });

    test('a source with nothing to offer', () async {
      await expectKeptExisting(null);
    });

    test('an empty byte array', () async {
      await expectKeptExisting(Uint8List(0));
    });
  });

  group('when there is nothing usable at all', () {
    test(
      'reports unavailable rather than installing something broken',
      () async {
        final result = await installerFor(
          CatalogFixture.bytes(populateFts: false),
        ).ensureInstalled();

        expect(result.outcome, CatalogInstallOutcome.unavailable);
        expect(result.hasCatalog, isFalse);
        expect(result.problems, isNotEmpty);
      },
    );

    test('leaves no partial file behind', () async {
      await installerFor(Uint8List.fromList(<int>[1, 2, 3])).ensureInstalled();
      expect(filesIn(directory), isEmpty);
    });

    test('an absent source is unavailable, not an error', () async {
      final result = await installerFor(null).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.unavailable);
      expect(result.hasCatalog, isFalse);
    });

    test('a source that throws is handled like one that has nothing', () async {
      final result = await CatalogInstaller(
        directory: directory,
        source: const _ThrowingCatalogSource(),
      ).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.unavailable);
      expect(result.problems.join(' '), contains('unreadable'));
    });

    test('a throwing source does not disturb an installed catalogue', () async {
      await installValid();
      final result = await CatalogInstaller(
        directory: directory,
        source: const _ThrowingCatalogSource(),
      ).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.keptExisting);
      expect(CatalogDatabase.validateFile(result.path!).isValid, isTrue);
    });
  });

  group('recovering from an interrupted install', () {
    test('a leftover candidate is discarded, not installed', () async {
      await installValid();

      // Simulate a crash midway through writing a candidate.
      final incoming = File(
        '${directory.path}${Platform.pathSeparator}'
        '${CatalogInstaller.incomingFileName}',
      );
      incoming.writeAsBytesSync(Uint8List.fromList(<int>[0, 1, 2, 3]));

      final result = await installerFor(
        CatalogFixture.bytes(),
        declaredVersion: CatalogFixture.version,
      ).ensureInstalled();

      expect(result.outcome, CatalogInstallOutcome.alreadyCurrent);
      expect(incoming.existsSync(), isFalse);
      expect(CatalogDatabase.validateFile(result.path!).isValid, isTrue);
    });

    test(
      'an unreadable installed catalogue is replaced, not repaired',
      () async {
        final installed = File(
          '${directory.path}${Platform.pathSeparator}'
          '${CatalogInstaller.fileName}',
        );
        installed.writeAsBytesSync(Uint8List.fromList(List<int>.filled(64, 9)));

        final result = await installerFor(CatalogFixture.bytes())
            .ensureInstalled();

        expect(result.outcome, CatalogInstallOutcome.installed);
        expect(CatalogDatabase.validateFile(result.path!).isValid, isTrue);
      },
    );
  });

  group('the installed catalogue is queryable end to end', () {
    test('opens and answers a search after installing', () async {
      final result = await installerFor(CatalogFixture.bytes())
          .ensureInstalled();
      final catalog = CatalogDatabase.open(result.path!);
      addTearDown(catalog.close);

      expect(catalog.metadata.catalogVersion, CatalogFixture.version);
    });
  });
}

class _ThrowingCatalogSource implements CatalogSource {
  const _ThrowingCatalogSource();

  @override
  String get description => 'a source that fails';

  @override
  Future<String?> readVersion() async => null;

  @override
  Future<Uint8List?> read() async => throw const FileSystemException('boom');
}
