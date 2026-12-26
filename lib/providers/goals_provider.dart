// lib/providers/goals_provider.dart

import 'package:flutter/foundation.dart';

import '../models/user_goals.dart';
import '../repositories/goals_repository.dart';
import '../repositories/settings_repository.dart';

class GoalsProvider extends ChangeNotifier {
  final GoalsRepository _repository;
  late UserGoals _goals;

  final SettingsRepository _settings;

  GoalsProvider({GoalsRepository? repository, SettingsRepository? settings})
    : _repository = repository ?? GoalsRepository(),
      _settings = settings ?? SettingsRepository() {
    _goals = _repository.getGoals().normalized();
  }

  // ─── Getters ──────────────────────────────────────────────────────────────

  UserGoals get goals => _goals;

  String get goalMode => _goals.goalMode;

  double get targetCalories => _goals.calories;

  // Always returns effective grams — derived from % when in percent mode.
  double get targetProtein => _goals.effectiveProtein;
  double get targetCarbs => _goals.effectiveCarbs;
  double get targetFats => _goals.effectiveFats;

  // Goal macro percentages for display.
  double get goalProteinPct => _goals.displayProteinPct;
  double get goalCarbsPct => _goals.displayCarbsPct;
  double get goalFatsPct => _goals.displayFatsPct;

  // Raw percentage fields (only meaningful in percent mode, but always readable).
  double get rawProteinPct => _goals.proteinPct;
  double get rawCarbsPct => _goals.carbsPct;
  double get rawFatsPct => _goals.fatsPct;

  // ─── Write ────────────────────────────────────────────────────────────────

  /// Stores [updated], then shows it: the screen never claims goals were saved
  /// when they were not.
  Future<void> saveGoals(UserGoals updated) async {
    final synced = updated.synced();
    await _repository.saveGoals(synced);
    _goals = synced;
    if (!reviewed) await _settings.setGoalsReviewed();
    notifyListeners();
  }

  /// Whether the user has looked at their goals. Until then the diary points
  /// out that the numbers are only a starting point.
  bool get reviewed => _settings.goalsReviewed;

  Future<void> markReviewed() async {
    await _settings.setGoalsReviewed();
    notifyListeners();
  }

  /// Re-reads stored goals, for example after a restore.
  void reload() {
    _goals = _repository.getGoals().normalized();
    notifyListeners();
  }

  Future<void> resetToDefaults() async {
    await saveGoals(UserGoals.defaults());
  }

  // ─── Progress helpers (0.0 – 1.0, clamped) ───────────────────────────────

  double caloriesProgress(double consumed) =>
      _safeRatio(consumed, _goals.calories);

  double proteinProgress(double consumed) =>
      _safeRatio(consumed, _goals.effectiveProtein);

  double carbsProgress(double consumed) =>
      _safeRatio(consumed, _goals.effectiveCarbs);

  double fatsProgress(double consumed) =>
      _safeRatio(consumed, _goals.effectiveFats);

  // ─── Remaining helpers ────────────────────────────────────────────────────

  double remainingCalories(double consumed) => _goals.calories - consumed;
  double remainingProtein(double consumed) =>
      _goals.effectiveProtein - consumed;
  double remainingCarbs(double consumed) => _goals.effectiveCarbs - consumed;
  double remainingFats(double consumed) => _goals.effectiveFats - consumed;

  // ─── Over-goal flags ──────────────────────────────────────────────────────

  bool isOverCalories(double consumed) => consumed > _goals.calories;
  bool isOverProtein(double consumed) => consumed > _goals.effectiveProtein;
  bool isOverCarbs(double consumed) => consumed > _goals.effectiveCarbs;
  bool isOverFats(double consumed) => consumed > _goals.effectiveFats;

  // ─── Private ─────────────────────────────────────────────────────────────

  static double _safeRatio(double consumed, double target) {
    if (target <= 0) return 0.0;
    return (consumed / target).clamp(0.0, 1.0);
  }
}
