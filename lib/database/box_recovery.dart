// lib/database/box_recovery.dart
//
// Opening a Hive box without letting Hive throw data away.
//
// THE PROBLEM: Hive's default, crashRecovery: true, handles an unreadable
// record by truncating the file at that point. That is right for a write cut
// short by a crash, where the bad record is the last one. For damage anywhere
// else it silently deletes every intact record after it: one flipped byte in
// the third of ten meals left two, with nothing kept to recover from.
//
// WHAT THIS DOES INSTEAD: open with crashRecovery off. If that fails and the
// file really is damaged, then, in this order:
//
//   1. copy the file, untouched, to `<box>.hive.damaged-<timestamp>`
//   2. rebuild it from every record whose checksum still passes, including the
//      ones after the damage
//   3. swap the rebuilt file in with a single rename
//
// If step 1 fails, nothing else happens and the error propagates: no copy, no
// repair. Copies are never deleted automatically. See
// docs/persistence_policy.md §7.

import 'dart:io';
import 'dart:typed_data';

import 'package:hive_ce/hive_ce.dart';

/// What was done to get a damaged box open again.
class BoxRecovery {
  /// The box that was damaged, e.g. 'meals'.
  final String boxName;

  /// Where the original, damaged file was kept.
  final String preservedPath;

  /// Records carried over. Counts writes, not entries: an entry edited twice
  /// is two records in Hive's log.
  final int recordsKept;

  /// Separate damaged stretches skipped. Each held at least one record.
  final int damagedRegions;

  const BoxRecovery({
    required this.boxName,
    required this.preservedPath,
    required this.recordsKept,
    required this.damagedRegions,
  });

  @override
  String toString() =>
      'BoxRecovery($boxName, kept: $recordsKept, '
      'damaged regions: $damagedRegions, original: $preservedPath)';
}

/// The intact part of a damaged box file.
class SalvagedFrames {
  final Uint8List bytes;
  final int recordsKept;
  final int damagedRegions;

  const SalvagedFrames({
    required this.bytes,
    required this.recordsKept,
    required this.damagedRegions,
  });
}

class BoxRecoverer {
  const BoxRecoverer._();

  /// Opens [name] from [directory], salvaging it first if it is damaged.
  ///
  /// [onRecovered] fires only when a repair was needed. An error that is not
  /// file damage (a missing adapter, a permissions problem) is rethrown with
  /// the file left alone.
  static Future<Box<T>> open<T>(
    String name, {
    required String directory,
    required void Function(BoxRecovery recovery) onRecovered,
    DateTime Function() now = DateTime.now,
  }) async {
    if (Hive.isBoxOpen(name)) return Hive.box<T>(name);

    try {
      return await Hive.openBox<T>(name, crashRecovery: false);
    } catch (_) {
      final file = File('$directory${Platform.pathSeparator}$name.hive');
      if (!file.existsSync()) rethrow;

      final original = file.readAsBytesSync();
      final salvaged = salvage(original);
      if (salvaged.damagedRegions == 0) rethrow;

      final preserved = _preserve(file, original, now());
      _replace(file, salvaged.bytes);
      onRecovered(
        BoxRecovery(
          boxName: name,
          preservedPath: preserved.path,
          recordsKept: salvaged.recordsKept,
          damagedRegions: salvaged.damagedRegions,
        ),
      );
    }
    return Hive.openBox<T>(name, crashRecovery: false);
  }

  /// Writes [original] beside [file] and confirms it landed before returning.
  static File _preserve(File file, Uint8List original, DateTime at) {
    final stamp = at.toUtc().toIso8601String().replaceAll(RegExp('[-:.]'), '');
    var copy = File('${file.path}.damaged-$stamp');
    for (var i = 1; copy.existsSync(); i++) {
      copy = File('${file.path}.damaged-$stamp-$i');
    }
    copy.writeAsBytesSync(original, flush: true);
    if (copy.lengthSync() != original.length) {
      throw FileSystemException('Incomplete copy of damaged file', copy.path);
    }
    return copy;
  }

  static void _replace(File file, Uint8List bytes) {
    final rebuilt = File('${file.path}.rebuilt')
      ..writeAsBytesSync(bytes, flush: true);
    // Windows cannot rename onto an existing file. The original is already
    // preserved by the time this runs.
    if (Platform.isWindows) file.deleteSync();
    rebuilt.renameSync(file.path);
  }

  // ─── Frame scanning ─────────────────────────────────────────────────────
  //
  // Hive's file is an append-only log of frames:
  //   uint32 length | key type (0 int, 1 string) | key | value | uint32 crc
  // little-endian, length covering the whole frame, crc covering everything
  // before it.

  static const int _minFrameLength = 9;

  /// Collects every frame in [bytes] whose checksum passes, in order.
  static SalvagedFrames salvage(Uint8List bytes) {
    final data = ByteData.sublistView(bytes);
    final kept = BytesBuilder(copy: false);
    var records = 0;
    var regions = 0;
    var inDamage = false;

    var offset = 0;
    while (offset < bytes.length) {
      final length = _validFrameLength(bytes, data, offset);
      if (length != null) {
        kept.add(Uint8List.sublistView(bytes, offset, offset + length));
        records++;
        inDamage = false;
        offset += length;
        continue;
      }
      if (!inDamage) regions++;
      inDamage = true;
      // The damaged frame's own length cannot be trusted, so look for the next
      // place a frame checks out.
      offset++;
    }

    return SalvagedFrames(
      bytes: kept.toBytes(),
      recordsKept: records,
      damagedRegions: regions,
    );
  }

  /// Length of the intact frame at [offset], or null if there is none.
  static int? _validFrameLength(Uint8List bytes, ByteData data, int offset) {
    final remaining = bytes.length - offset;
    if (remaining < _minFrameLength) return null;

    final length = data.getUint32(offset, Endian.little);
    if (length < _minFrameLength || length > remaining) return null;
    // Rejects nearly every false start before paying for a checksum.
    if (bytes[offset + 4] > 1) return null;

    final crcOffset = offset + length - 4;
    final expected = data.getUint32(crcOffset, Endian.little);
    return _crc32(bytes, offset, crcOffset) == expected ? length : null;
  }

  static final Uint32List _crcTable = _buildCrcTable();

  static Uint32List _buildCrcTable() {
    final table = Uint32List(256);
    for (var i = 0; i < 256; i++) {
      var c = i;
      for (var bit = 0; bit < 8; bit++) {
        c = c.isOdd ? 0xEDB88320 ^ (c >> 1) : c >> 1;
      }
      table[i] = c;
    }
    return table;
  }

  static int _crc32(Uint8List bytes, int start, int end) {
    var crc = 0xFFFFFFFF;
    for (var i = start; i < end; i++) {
      crc = _crcTable[(crc ^ bytes[i]) & 0xFF] ^ (crc >> 8);
    }
    return crc ^ 0xFFFFFFFF;
  }
}
