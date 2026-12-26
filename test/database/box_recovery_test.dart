// test/database/box_recovery_test.dart
//
// The diary exists in one place: this file on this phone. These tests damage
// real Hive files and check that the app keeps everything that can be kept and
// never destroys the original.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:macro_taco/database/box_recovery.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/models/meal_entry.dart';

import '../support/hive_test_harness.dart';

MealEntry _meal(int i) => MealEntry(
      id: '$i',
      foodId: 'food',
      foodName: 'Meal $i',
      grams: 100,
      calories: 100,
      protein: 1,
      carbs: 1,
      fats: 1,
      processingLevel: 'processed',
      loggedAt: DateTime(2026, 1, 1, 8, i),
      diaryDateIso: '2026-01-01',
    );

void main() {
  late HiveTestStore store;
  late File file;

  /// Where each of the ten meals starts in the file.
  late List<int> offsets;

  setUp(() async {
    store = await HiveTestStore.open();
    file = File('${store.directory.path}/meals.hive');
    offsets = <int>[];
    for (var i = 0; i < 10; i++) {
      await HiveSetup.mealsBox.flush();
      offsets.add(file.lengthSync());
      await HiveSetup.mealsBox.put('$i', _meal(i));
    }
    await HiveSetup.mealsBox.flush();
    await Hive.close();
  });

  tearDown(() => store.dispose());

  Uint8List damage(void Function(Uint8List bytes) change) {
    final bytes = file.readAsBytesSync();
    change(bytes);
    file.writeAsBytesSync(bytes);
    return bytes;
  }

  List<File> preserved() => store.directory
      .listSync()
      .whereType<File>()
      .where((f) => f.path.contains('meals.hive.damaged-'))
      .toList();

  Future<void> open() => HiveSetup.initAt(store.directory.path);

  Set<String> without(Set<int> missing) => <String>{
        for (var i = 0; i < 10; i++)
          if (!missing.contains(i)) '$i',
      };

  test('a healthy store opens with no repair and no copies', () async {
    await open();
    expect(HiveSetup.mealsBox.length, 10);
    expect(HiveSetup.recoveries, isEmpty);
    expect(preserved(), isEmpty);
  });

  test('one bad byte costs one meal, not every meal after it', () async {
    damage((bytes) => bytes[offsets[2] + 30] ^= 0xFF);
    await open();

    expect(HiveSetup.mealsBox.keys.toSet(), without({2}));
    expect(HiveSetup.mealsBox.get('9')!.foodName, 'Meal 9');
  });

  test('the original damaged file is kept byte for byte', () async {
    final damaged = damage((bytes) => bytes[offsets[2] + 30] ^= 0xFF);
    await open();

    expect(preserved().single.readAsBytesSync(), damaged);
    final recovery = HiveSetup.recoveries.single;
    expect(recovery.boxName, 'meals');
    expect(recovery.preservedPath, preserved().single.path);
    expect(recovery.recordsKept, 9);
    expect(recovery.damagedRegions, 1);
  });

  test('a corrupt length field does not hide the records after it', () async {
    damage((bytes) => ByteData.sublistView(bytes)
        .setUint32(offsets[4], 0x7FFFFFFF, Endian.little));
    await open();
    expect(HiveSetup.mealsBox.keys.toSet(), without({4}));
  });

  test('damage to the very first record is survivable', () async {
    damage((bytes) => bytes[offsets[0] + 30] ^= 0xFF);
    await open();
    expect(HiveSetup.mealsBox.keys.toSet(), without({0}));
  });

  test('separate damaged stretches are each skipped', () async {
    damage((bytes) {
      bytes[offsets[1] + 30] ^= 0xFF;
      bytes[offsets[6] + 30] ^= 0xFF;
    });
    await open();
    expect(HiveSetup.mealsBox.keys.toSet(), without({1, 6}));
    expect(HiveSetup.recoveries.single.damagedRegions, 2);
  });

  test('a write cut short by a crash loses only that write', () async {
    file.writeAsBytesSync(
      Uint8List.sublistView(file.readAsBytesSync(), 0, offsets[9] + 20),
    );
    await open();
    expect(HiveSetup.mealsBox.keys.toSet(), without({9}));
  });

  test('a repaired store is healthy: it takes writes and reopens clean',
      () async {
    damage((bytes) => bytes[offsets[2] + 30] ^= 0xFF);
    await open();
    await HiveSetup.mealsBox.put('new', _meal(42));
    await store.restart();

    expect(HiveSetup.mealsBox.length, 10);
    expect(HiveSetup.recoveries, isEmpty);
    expect(preserved(), hasLength(1));
  });

  test('if the original cannot be copied, nothing is changed', () async {
    final damaged = damage((bytes) => bytes[offsets[2] + 30] ^= 0xFF);
    HiveSetup.registerAdapters();
    Hive.init(store.directory.path);

    await expectLater(
      BoxRecoverer.open<MealEntry>(
        'meals',
        directory: store.directory.path,
        onRecovered: (_) => fail('must not report a repair'),
        now: () => throw const FileSystemException('disk full'),
      ),
      throwsA(isA<FileSystemException>()),
    );
    expect(file.readAsBytesSync(), damaged);
  });

  test('an error that is not damage is rethrown and the file left alone',
      () async {
    // Not a Hive problem at all: the same healthy file, opened with a type the
    // running app does not know.
    final before = file.readAsBytesSync();
    Hive.resetAdapters();
    Hive.init(store.directory.path);

    await expectLater(
      BoxRecoverer.open<dynamic>(
        'meals',
        directory: store.directory.path,
        onRecovered: (_) => fail('must not report a repair'),
      ),
      throwsA(anything),
    );
    expect(file.readAsBytesSync(), before);
    expect(preserved(), isEmpty);
  });
}
