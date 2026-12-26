// test/support/hive_test_harness.dart
//
// Opens a real Hive store in a throwaway temp directory.
//
// HiveSetup.init() is not used here because it calls Hive.initFlutter(), which
// needs the path_provider platform channel. HiveSetup.initAt() runs the same
// registration, opening and damage recovery against a given directory.

import 'dart:io';

import 'package:macro_taco/database/hive_setup.dart';

/// A live Hive store backed by a temporary directory.
class HiveTestStore {
  final Directory directory;

  HiveTestStore._(this.directory);

  /// Opens a fresh, empty store. Call [dispose] when finished.
  static Future<HiveTestStore> open() async {
    final directory = await Directory.systemTemp.createTemp('taco_hive_test_');
    await HiveSetup.initAt(directory.path);
    return HiveTestStore._(directory);
  }

  /// Closes every box and deletes the temp directory.
  Future<void> dispose() async {
    await HiveSetup.closeAll();
    if (directory.existsSync()) {
      directory.deleteSync(recursive: true);
    }
  }

  /// Closes and reopens every box without deleting the files, simulating an
  /// app restart so persistence can be verified for real.
  Future<void> restart() async {
    await HiveSetup.closeAll();
    await HiveSetup.initAt(directory.path);
  }
}
