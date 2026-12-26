// lib/utils/food_rating.dart
//
// Single source of truth for all processing level presentation:
// colors, labels, badge backgrounds, and sort scores.
//
// String constants are defined here so nothing in the app holds
// raw 'unprocessed' / 'ultra_processed' literals except this file
// and foods.json itself.

import 'package:material_ui/material_ui.dart';

class FoodRating {
  // ─── Processing level constants ───────────────────────────────────────────
  // Must match the values in assets/foods.json exactly.
  static const String unprocessed        = 'unprocessed';
  static const String minimallyProcessed = 'minimally_processed';
  static const String processed          = 'processed';
  static const String ultraProcessed     = 'ultra_processed';

  // ─── Color ───────────────────────────────────────────────────────────────

  /// Primary color for the processing level.
  /// Used for: left border on meal tiles, progress bar tint, badge text.
  static Color colorFor(String level) {
    switch (level) {
      case unprocessed:
        return const Color(0xFF43A047); // green
      case minimallyProcessed:
        return const Color(0xFF7CB342); // light green
      case processed:
        return const Color(0xFFFB8C00); // amber/orange
      case ultraProcessed:
        return const Color(0xFFE53935); // red
      default:
        return const Color(0xFF9E9E9E); // grey fallback
    }
  }

  /// Light tinted background for pill badges.
  static Color backgroundColorFor(String level) {
    return colorFor(level).withValues(alpha: 0.12);
  }

  // ─── Labels ───────────────────────────────────────────────────────────────

  /// Short label for compact badges on meal tiles.
  static String shortLabelFor(String level) {
    switch (level) {
      case unprocessed:
        return 'Whole Food';
      case minimallyProcessed:
        return 'Min. Processed';
      case processed:
        return 'Processed';
      case ultraProcessed:
        return 'Ultra-Processed';
      default:
        return 'Unknown';
    }
  }

  /// Full label for detail views and the food search screen.
  static String labelFor(String level) {
    switch (level) {
      case unprocessed:
        return 'Unprocessed';
      case minimallyProcessed:
        return 'Minimally Processed';
      case processed:
        return 'Processed';
      case ultraProcessed:
        return 'Ultra-Processed';
      default:
        return 'Unknown';
    }
  }

  /// Quality score 1–4 (lower = healthier).
  /// Used for sorting foods in the search screen by quality.
  static int scoreFor(String level) {
    switch (level) {
      case unprocessed:        return 1;
      case minimallyProcessed: return 2;
      case processed:          return 3;
      case ultraProcessed:     return 4;
      default:                 return 5;
    }
  }

  /// All valid processing levels in quality order (best → worst).
  static const List<String> allLevels = [
    unprocessed,
    minimallyProcessed,
    processed,
    ultraProcessed,
  ];
}
