// test/support/hive_test_harness.dart
//
// Opens a real Hive store in a throwaway temp directory.
//
// HiveSetup.init() is not used here because it calls Hive.initFlutter(), which
// needs the path_provider platform channel. Tests drive the same adapter
// registration and box opening through the seams HiveSetup exposes, so they
// exercise the production code path rather than a parallel one.

import 'dart:io';

import 'package:hive/hive.dart';
import 'package:macro_taco/database/hive_setup.dart';

/// A live Hive store backed by a temporary directory.
class HiveTestStore {
  final Directory directory;

  HiveTestStore._(this.directory);

  /// Opens a fresh, empty store. Call [dispose] when finished.
  static Future<HiveTestStore> open() async {
    final directory = await Directory.systemTemp.createTemp('taco_hive_test_');
    Hive.init(directory.path);
    HiveSetup.registerAdapters();
    await HiveSetup.openBoxes();
    return HiveTestStore._(directory);
  }

  /// Closes every box and deletes the temp directory.
  Future<void> dispose() async {
    await Hive.close();
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  }

  /// Closes and reopens every box without deleting the files, simulating an
  /// app restart so persistence can be verified for real.
  Future<void> restart() async {
    await Hive.close();
    Hive.init(directory.path);
    HiveSetup.registerAdapters();
    await HiveSetup.openBoxes();
  }
}
