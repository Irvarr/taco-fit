// lib/services/catalog_service.dart
//
// Brings the food catalogue up: check what SQLite can do, install the newest
// usable catalogue, open it read-only, and hand back a FoodRepository.
//
// Every failure lands in the same place — a repository that reports
// isAvailable == false and answers every query with nothing. Callers get the
// same type either way, so nothing upstream branches on null, and the app is
// degraded rather than broken: the diary, history and goals do not depend on
// the catalogue at all.

import 'dart:io';

import 'package:path_provider/path_provider.dart';

import '../database/catalog_database.dart';
import '../database/catalog_metadata.dart';
import '../database/sqlite_runtime.dart';
import '../food/food_repository.dart';
import '../food/food_search_config.dart';
import '../food/sqlite_food_repository.dart';
import 'catalog_installer.dart';

/// The catalogue's state after startup.
class CatalogStatus {
  /// Always usable. [UnavailableFoodRepository] when there is no catalogue.
  final FoodRepository repository;

  /// The installed catalogue's self-description, when one is open.
  final CatalogMetadata? metadata;

  /// What the installer did.
  final CatalogInstallOutcome outcome;

  /// Everything that went wrong, in reportable terms. Empty on success.
  final List<String> problems;

  /// What the bundled SQLite build can do.
  final SqliteCapabilities capabilities;

  final CatalogDatabase? _database;

  const CatalogStatus({
    required this.repository,
    required this.outcome,
    required this.capabilities,
    this.metadata,
    this.problems = const <String>[],
    CatalogDatabase? database,
  }) : _database = database;

  /// Whether search is backed by a real catalogue.
  bool get isAvailable => repository.isAvailable;

  /// Closes the underlying database. The app holds it open for its lifetime;
  /// tests and a future catalogue-update flow close it.
  void close() => _database?.close();

  @override
  String toString() => 'CatalogStatus(${outcome.name}, '
      '${isAvailable ? metadata : 'unavailable'}'
      '${problems.isEmpty ? '' : ', ${problems.join('; ')}'})';
}

/// Prepares the catalogue at startup.
class CatalogService {
  const CatalogService._();

  /// Subdirectory of the app support directory holding the catalogue.
  static const String directoryName = 'catalog';

  /// Installs and opens the catalogue.
  ///
  /// Never throws. [directory] is injectable so tests exercise the real code
  /// path without the path_provider platform channel.
  static Future<CatalogStatus> prepare({
    CatalogSource source = const BundledCatalogSource(),
    Directory? directory,
    FoodSearchConfig config = const FoodSearchConfig(),
  }) async {
    final capabilities = SqliteRuntime.probe();
    if (!capabilities.supportsCatalog) {
      // Installing a catalogue this build cannot query would only move the
      // failure later, into the user's first search.
      return CatalogStatus(
        repository: const UnavailableFoodRepository(),
        outcome: CatalogInstallOutcome.unavailable,
        capabilities: capabilities,
        problems: <String>[
          'SQLite ${capabilities.libraryVersion} cannot run the catalogue',
          ...capabilities.problems,
        ],
      );
    }

    final Directory target;
    try {
      target = directory ?? await _defaultDirectory();
    } catch (error) {
      return CatalogStatus(
        repository: const UnavailableFoodRepository(),
        outcome: CatalogInstallOutcome.unavailable,
        capabilities: capabilities,
        problems: <String>['no writable catalogue directory: $error'],
      );
    }

    final install = await CatalogInstaller(
      directory: target,
      source: source,
    ).ensureInstalled();

    if (!install.hasCatalog) {
      return CatalogStatus(
        repository: const UnavailableFoodRepository(),
        outcome: install.outcome,
        capabilities: capabilities,
        problems: install.problems,
      );
    }

    try {
      final database = CatalogDatabase.open(install.path!);
      return CatalogStatus(
        repository: SqliteFoodRepository(database, config: config),
        metadata: database.metadata,
        outcome: install.outcome,
        capabilities: capabilities,
        problems: install.problems,
        database: database,
      );
    } catch (error) {
      // The file validated during install and will not open now. Leave it in
      // place — a later build may read it, and deleting it gains nothing.
      return CatalogStatus(
        repository: const UnavailableFoodRepository(),
        outcome: CatalogInstallOutcome.unavailable,
        capabilities: capabilities,
        problems: <String>[...install.problems, '$error'],
      );
    }
  }

  static Future<Directory> _defaultDirectory() async {
    final support = await getApplicationSupportDirectory();
    return Directory('${support.path}${Platform.pathSeparator}$directoryName');
  }
}
