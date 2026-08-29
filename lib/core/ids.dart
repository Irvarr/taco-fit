// lib/core/ids.dart
//
// THE RECORD ID CONTRACT
// ======================
//
// Every persisted record that has its own identity gets a UUID v4 generated
// here, and only here. One generator means one place to change if the scheme
// ever needs to evolve.
//
// A record ID is:
//   * globally unique      — safe to merge data from several devices later
//   * locally generated    — no server round-trip, works fully offline
//   * stable across edits  — editing a record never changes its ID
//   * stable across
//     export/restore       — the ID travels with the record
//
// A record ID must never be derived from any of the following, because none of
// them are stable: list index, Hive key position, display name, or a timestamp.
//
// Singleton records (for example the single UserGoals row) are the deliberate
// exception: they are addressed by a documented constant key rather than a
// UUID, because there is exactly one of them per local profile. See
// docs/persistence_policy.md.

import 'package:uuid/uuid.dart';

/// Produces a new record ID. Injected in tests to make IDs deterministic.
typedef IdGenerator = String Function();

/// The single source of record identity for persisted models.
class Ids {
  const Ids._();

  static const Uuid _uuid = Uuid();

  /// A new globally unique record ID (UUID v4).
  static String newId() => _uuid.v4();

  /// Whether [id] has the canonical 8-4-4-4-12 hexadecimal UUID shape.
  ///
  /// A cheap structural check used by tests and defensive assertions. It does
  /// not validate the UUID version or variant bits.
  static bool isValidFormat(String? id) {
    if (id == null || id.length != 36) return false;
    for (var i = 0; i < 36; i++) {
      final c = id.codeUnitAt(i);
      if (i == 8 || i == 13 || i == 18 || i == 23) {
        if (c != 0x2D) return false; // '-'
        continue;
      }
      final isDigit = c >= 0x30 && c <= 0x39; // 0-9
      final isLower = c >= 0x61 && c <= 0x66; // a-f
      final isUpper = c >= 0x41 && c <= 0x46; // A-F
      if (!isDigit && !isLower && !isUpper) return false;
    }
    return true;
  }
}
