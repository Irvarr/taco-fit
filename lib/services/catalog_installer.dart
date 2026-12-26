// lib/services/catalog_installer.dart
//
// Putting a catalogue file where the app can open it, without ever being one
// interrupted write away from having no food database.
//
// THE RULE: the catalogue in use is never modified in place and never deleted
// before its replacement is proven good. A new build is written to a temporary
// file, opened and validated there, and only then swapped in with a single
// rename. A crash, a full disk or a corrupt asset at any point leaves the
// previously installed catalogue exactly as it was.
//
// THIS CODE NEVER TOUCHES HIVE. The catalogue is a disposable build artefact;
// the diary, goals and food reference snapshots are user data in a different
// store, and no failure here may reach them. See docs/persistence_policy.md.
//
// Failure is degraded, never fatal: without a catalogue the app still opens,
// still shows the diary and history, and still logs from the legacy asset.

import 'dart:io';

// Uint8List comes from here along with rootBundle; importing dart:typed_data
// as well would be redundant.
import 'package:flutter/services.dart';

import '../database/catalog_database.dart';

/// Where a catalogue file comes from.
abstract interface class CatalogSource {
  /// For log lines and failure messages.
  String get description;

  /// The `catalog_version` this source will produce, when it can be known
  /// without reading the whole file.
  ///
  /// Null means "not known in advance": the installer then reads and validates
  /// the candidate before comparing, and discards it if it turns out to match
  /// what is already installed. Declaring it is purely an optimisation — it
  /// avoids copying tens of megabytes on every cold start.
  Future<String?> readVersion();

  /// The catalogue bytes, or null when this source has nothing to offer.
  Future<Uint8List?> read();
}

/// The catalogue shipped inside the app bundle.
///
/// Written by tool/build_catalog.dart, along with the small version file.
class BundledCatalogSource implements CatalogSource {
  /// Asset path the build pipeline writes to.
  static const String assetPath = 'assets/catalog/food_catalog.db';

  /// Holds just the catalogue version, so a normal start can tell the
  /// installed copy is current without loading megabytes to find out.
  static const String versionAssetPath = 'assets/catalog/catalog_version.txt';

  const BundledCatalogSource();

  @override
  String get description => 'bundled asset $assetPath';

  @override
  Future<String?> readVersion() async {
    try {
      final version = (await rootBundle.loadString(versionAssetPath)).trim();
      return version.isEmpty ? null : version;
    } catch (_) {
      return null; // The installer falls back to reading the catalogue itself.
    }
  }

  @override
  Future<Uint8List?> read() async {
    try {
      final data = await rootBundle.load(assetPath);
      return data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
    } catch (_) {
      // No asset bundled yet, or an unreadable one. Both mean "nothing to
      // install", which is a degraded state and not an error.
      return null;
    }
  }
}

/// A catalogue held in memory. Used by tests and by any future download path.
class BytesCatalogSource implements CatalogSource {
  final Uint8List? bytes;

  @override
  final String description;

  final String? declaredVersion;

  const BytesCatalogSource(
    this.bytes, {
    this.description = 'in-memory catalogue',
    this.declaredVersion,
  });

  @override
  Future<String?> readVersion() async => declaredVersion;

  @override
  Future<Uint8List?> read() async => bytes;
}

/// What the installer did.
enum CatalogInstallOutcome {
  /// The installed catalogue is the one the source offers; nothing was copied.
  alreadyCurrent,

  /// A new catalogue was validated and swapped in.
  installed,

  /// The candidate was unusable or absent, and a previously installed
  /// catalogue was kept. Search still works, on older data.
  keptExisting,

  /// There is no usable catalogue. The app runs degraded.
  unavailable,
}

/// Outcome of an install attempt.
class CatalogInstallResult {
  final CatalogInstallOutcome outcome;

  /// Path of the usable catalogue, or null when there is none.
  final String? path;

  /// Why the candidate was rejected, when it was. Empty on success.
  final List<String> problems;

  const CatalogInstallResult({
    required this.outcome,
    this.path,
    this.problems = const <String>[],
  });

  bool get hasCatalog => path != null;

  @override
  String toString() =>
      'CatalogInstallResult(${outcome.name}'
      '${problems.isEmpty ? '' : ', ${problems.join('; ')}'})';
}

/// Installs catalogue files into a directory, one at a time, atomically.
class CatalogInstaller {
  /// Directory the catalogue lives in. Created if absent.
  final Directory directory;

  /// Where a new catalogue comes from.
  final CatalogSource source;

  const CatalogInstaller({required this.directory, required this.source});

  /// Name of the live catalogue file.
  static const String fileName = 'food_catalog.db';

  /// Name of the candidate being validated. A leftover one is a crashed
  /// install and is safe to delete: it was never the live file.
  static const String incomingFileName = '$fileName.incoming';

  String get installedPath =>
      '${directory.path}${Platform.pathSeparator}'
      '$fileName';

  String get _incomingPath =>
      '${directory.path}${Platform.pathSeparator}'
      '$incomingFileName';

  /// Makes sure the newest usable catalogue is installed.
  ///
  /// Never throws. Every failure resolves to either the previously installed
  /// catalogue or no catalogue at all — never to a half-written one.
  Future<CatalogInstallResult> ensureInstalled() async {
    _discardStaleCandidate();

    final live = File(installedPath);
    final liveValidation = live.existsSync()
        ? CatalogDatabase.validateFile(live.path)
        : null;
    final liveIsUsable = liveValidation?.isValid ?? false;
    final liveVersion = liveValidation?.metadata?.catalogVersion;

    // Fast path: the source already told us which build it carries and we have
    // it. Avoids copying the whole file on every cold start.
    final declared = await source.readVersion();
    if (liveIsUsable && declared != null && declared == liveVersion) {
      return CatalogInstallResult(
        outcome: CatalogInstallOutcome.alreadyCurrent,
        path: live.path,
      );
    }

    Uint8List? bytes;
    try {
      bytes = await source.read();
    } catch (error) {
      bytes = null;
      if (!liveIsUsable) {
        return CatalogInstallResult(
          outcome: CatalogInstallOutcome.unavailable,
          problems: <String>['${source.description} unreadable: $error'],
        );
      }
    }

    if (bytes == null || bytes.isEmpty) {
      return _keepOrGiveUp(live, liveIsUsable, <String>[
        '${source.description} has no catalogue to install',
      ]);
    }

    final incoming = File(_incomingPath);
    try {
      if (!directory.existsSync()) directory.createSync(recursive: true);
      incoming.writeAsBytesSync(bytes, flush: true);
    } catch (error) {
      _delete(incoming);
      return _keepOrGiveUp(live, liveIsUsable, <String>[
        'could not write candidate catalogue: $error',
      ]);
    }

    final validation = CatalogDatabase.validateFile(incoming.path);
    if (!validation.isValid) {
      // The live catalogue has not been touched at any point above.
      _delete(incoming);
      return _keepOrGiveUp(live, liveIsUsable, validation.problems);
    }

    // The source did not declare a version, so the comparison happens here
    // instead. Same build: keep what is installed and drop the candidate.
    if (liveIsUsable && validation.metadata!.catalogVersion == liveVersion) {
      _delete(incoming);
      return CatalogInstallResult(
        outcome: CatalogInstallOutcome.alreadyCurrent,
        path: live.path,
      );
    }

    try {
      _swapIn(incoming, live);
    } catch (error) {
      _delete(incoming);
      return _keepOrGiveUp(live, liveIsUsable, <String>[
        'could not install candidate catalogue: $error',
      ]);
    }

    return CatalogInstallResult(
      outcome: CatalogInstallOutcome.installed,
      path: live.path,
    );
  }

  /// Replaces [live] with [incoming] in one step.
  ///
  /// rename(2) over an existing path is atomic on POSIX, so a reader either
  /// sees the whole old file or the whole new one. Windows cannot rename onto
  /// an existing file; it is not a target platform, and the fallback there is
  /// briefly non-atomic — the candidate is already validated and still on disk,
  /// so the worst case is one retry on the next start.
  void _swapIn(File incoming, File live) {
    if (Platform.isWindows && live.existsSync()) {
      live.deleteSync();
    }
    incoming.renameSync(live.path);
  }

  CatalogInstallResult _keepOrGiveUp(
    File live,
    bool liveIsUsable,
    List<String> problems,
  ) {
    if (liveIsUsable) {
      return CatalogInstallResult(
        outcome: CatalogInstallOutcome.keptExisting,
        path: live.path,
        problems: problems,
      );
    }
    return CatalogInstallResult(
      outcome: CatalogInstallOutcome.unavailable,
      problems: problems,
    );
  }

  /// Removes a candidate left behind by an interrupted install. It was never
  /// the live catalogue, so nothing depends on it.
  void _discardStaleCandidate() => _delete(File(_incomingPath));

  static void _delete(File file) {
    try {
      if (file.existsSync()) file.deleteSync();
    } catch (_) {
      // A candidate we cannot delete is harmless — it is overwritten on the
      // next attempt and never opened.
    }
  }
}
