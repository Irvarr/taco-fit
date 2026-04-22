// lib/providers/goals_provider.dart

import 'package:flutter/foundation.dart';

import '../models/user_goals.dart';
import '../repositories/goals_repository.dart';

class GoalsProvider extends ChangeNotifier {
  final GoalsRepository _repository;
  late UserGoals _goals;

  GoalsProvider({GoalsRepository? repository})
      : _repository = repository ?? GoalsRepository() {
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

  Future<void> saveGoals(UserGoals updated) async {
    _goals = updated.synced();
    await _repository.saveGoals(_goals);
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
