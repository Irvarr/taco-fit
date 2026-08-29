// lib/repositories/local_profile_repository.dart
//
// THE LOCAL PROFILE IDENTITY CONTRACT
// ===================================
//
// v1 has no accounts, no authentication and no sync. It does have one stable
// local profile ID: a UUID generated on first launch and never changed.
//
// This is a cheap hedge, not a multi-profile system. Its only job is to give
// the data on this device a durable name, so that if accounts ever arrive the
// existing local data can be adopted by an account instead of being stranded
// or wiped.
//
// Deliberately NOT done here: records do not carry a profileId field. With
// exactly one local profile, backfilling ownership later is a single trivial
// pass, so adding the field to every model now would be speculative schema
// with no present use. See docs/persistence_policy.md.

import '../core/ids.dart';
import '../database/hive_setup.dart';

class LocalProfileRepository {
  /// Key in HiveSetup.appMetaBox holding the local profile UUID.
  static const String profileIdKey = 'local_profile_id';

  final IdGenerator _newId;

  LocalProfileRepository({IdGenerator? idGenerator})
      : _newId = idGenerator ?? Ids.newId;

  /// The stored profile ID, or null if one has not been created yet.
  ///
  /// Returns null for a missing, empty or non-String value rather than
  /// throwing, so a damaged metadata entry cannot block startup.
  String? currentProfileId() {
    final raw = HiveSetup.appMetaBox.get(profileIdKey);
    return raw is String && raw.isNotEmpty ? raw : null;
  }

  /// Returns the local profile ID, creating and persisting one on first call.
  ///
  /// Idempotent: once written the same ID is returned for the life of the
  /// install, including across restarts.
  Future<String> ensureProfileId() async {
    final existing = currentProfileId();
    if (existing != null) return existing;

    final created = _newId();
    await HiveSetup.appMetaBox.put(profileIdKey, created);
    return created;
  }
}
