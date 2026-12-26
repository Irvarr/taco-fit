// test/database/hive_type_ids_test.dart
//
// A duplicate Hive type ID means two models decode each other's bytes, which
// corrupts data silently and is close to impossible to diagnose from a bug
// report. These assertions make a collision a red test instead.

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_ce/hive_ce.dart';
import 'package:macro_taco/database/hive_type_ids.dart';
import 'package:macro_taco/models/meal_entry.dart';
import 'package:macro_taco/models/user_goals.dart';

void main() {
  group('registry integrity', () {
    test('no registered type ID is used twice', () {
      expect(
        HiveTypeIds.registered.toSet().length,
        HiveTypeIds.registered.length,
        reason: 'a duplicate typeId silently corrupts stored data',
      );
    });

    test('no registered ID collides with a retired one', () {
      final overlap = HiveTypeIds.registered.toSet().intersection(
        HiveTypeIds.retired.toSet(),
      );
      expect(
        overlap,
        isEmpty,
        reason: 'retired IDs are burned and must never be reissued',
      );
    });

    test('nextAvailable is free', () {
      expect(
        HiveTypeIds.registered,
        isNot(contains(HiveTypeIds.nextAvailable)),
      );
      expect(HiveTypeIds.retired, isNot(contains(HiveTypeIds.nextAvailable)));
    });

    test('nextAvailable is above every allocated ID', () {
      final allocated = [...HiveTypeIds.registered, ...HiveTypeIds.retired];
      for (final id in allocated) {
        expect(
          HiveTypeIds.nextAvailable,
          greaterThan(id),
          reason: 'allocating $id again would reuse a burned ID',
        );
      }
    });

    test('type IDs are within the range Hive supports', () {
      for (final id in HiveTypeIds.registered) {
        expect(id, inInclusiveRange(0, 223));
      }
    });
  });

  group('adapters match the registry', () {
    test('MealEntryAdapter uses the registered ID', () {
      expect(MealEntryAdapter().typeId, HiveTypeIds.mealEntry);
    });

    test('UserGoalsAdapter uses the registered ID', () {
      expect(UserGoalsAdapter().typeId, HiveTypeIds.userGoals);
    });

    test('every live adapter ID appears in the registry', () {
      final liveIds = <int>[
        MealEntryAdapter().typeId,
        UserGoalsAdapter().typeId,
      ];

      for (final id in liveIds) {
        expect(
          HiveTypeIds.registered,
          contains(id),
          reason: 'adapter typeId $id is not declared in HiveTypeIds',
        );
      }
      expect(liveIds.toSet().length, liveIds.length);
    });

    test('the shipped IDs have not been renumbered', () {
      // These values are permanent: existing installs hold bytes tagged with
      // them. Changing either one makes stored data undecodable.
      expect(HiveTypeIds.mealEntry, 0);
      expect(HiveTypeIds.userGoals, 1);
    });
  });

  group('adapter registration', () {
    test('adapters report themselves as TypeAdapters for their model', () {
      expect(MealEntryAdapter(), isA<TypeAdapter<MealEntry>>());
      expect(UserGoalsAdapter(), isA<TypeAdapter<UserGoals>>());
    });
  });
}
