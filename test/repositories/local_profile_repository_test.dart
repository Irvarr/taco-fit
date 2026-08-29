// test/repositories/local_profile_repository_test.dart
//
// The local profile ID is the name this device's data will be adopted under if
// accounts ever arrive. If it were regenerated on a restart, that link would
// break, so stability is the whole point of these tests.

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/core/ids.dart';
import 'package:macro_taco/database/hive_setup.dart';
import 'package:macro_taco/repositories/local_profile_repository.dart';

import '../support/hive_test_harness.dart';

void main() {
  late HiveTestStore store;
  late LocalProfileRepository repository;

  setUp(() async {
    store = await HiveTestStore.open();
    repository = LocalProfileRepository();
  });

  tearDown(() async {
    await store.dispose();
  });

  test('no profile ID exists before one is requested', () {
    expect(repository.currentProfileId(), isNull);
  });

  test('creates and persists an ID on first request', () async {
    final id = await repository.ensureProfileId();

    expect(Ids.isValidFormat(id), isTrue);
    expect(repository.currentProfileId(), id);
  });

  test('returns the same ID on repeated calls', () async {
    final first = await repository.ensureProfileId();
    final second = await repository.ensureProfileId();
    final third = await repository.ensureProfileId();

    expect(second, first);
    expect(third, first);
  });

  test('the ID survives a restart', () async {
    final original = await repository.ensureProfileId();

    await store.restart();

    expect(await LocalProfileRepository().ensureProfileId(), original);
  });

  test('a fresh repository instance sees the stored ID', () async {
    final original = await repository.ensureProfileId();

    expect(LocalProfileRepository().currentProfileId(), original);
  });

  test('uses the injected generator', () async {
    final injected = LocalProfileRepository(idGenerator: () => 'fixed-id');

    expect(await injected.ensureProfileId(), 'fixed-id');
  });

  test('does not regenerate over an existing ID', () async {
    await repository.ensureProfileId();
    final original = repository.currentProfileId();

    final other = LocalProfileRepository(idGenerator: () => 'should-not-win');

    expect(await other.ensureProfileId(), original);
  });

  group('damaged metadata', () {
    test('an empty stored value is replaced rather than returned', () async {
      await HiveSetup.appMetaBox.put(
        LocalProfileRepository.profileIdKey,
        '',
      );

      final id = await repository.ensureProfileId();

      expect(id, isNotEmpty);
      expect(Ids.isValidFormat(id), isTrue);
    });

    test('a non-string stored value does not throw', () async {
      await HiveSetup.appMetaBox.put(LocalProfileRepository.profileIdKey, 42);

      expect(repository.currentProfileId(), isNull);
      expect(Ids.isValidFormat(await repository.ensureProfileId()), isTrue);
    });
  });

  group('Ids', () {
    test('generates unique values', () {
      final ids = List.generate(500, (_) => Ids.newId());
      expect(ids.toSet().length, 500);
    });

    test('generates well-formed UUIDs', () {
      expect(Ids.isValidFormat(Ids.newId()), isTrue);
    });

    test('rejects malformed IDs', () {
      for (final bad in [
        null,
        '',
        'not-a-uuid',
        '12345678-1234-1234-1234-12345678901', // too short
        '12345678-1234-1234-1234-1234567890123', // too long
        '12345678x1234-1234-1234-123456789012', // wrong separator
        '1234567g-1234-1234-1234-123456789012', // non-hex
      ]) {
        expect(
          Ids.isValidFormat(bad),
          isFalse,
          reason: 'should reject ${bad ?? "null"}',
        );
      }
    });
  });
}
