import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/models/user_goals.dart';

void main() {
  test('default goals keep grams and percentages synchronized', () {
    final goals = UserGoals.defaults().synced();

    expect(goals.calories, 2000);
    expect(
        goals.proteinPct + goals.carbsPct + goals.fatsPct, closeTo(100, 0.01));
    expect(goals.effectiveProtein, closeTo(150, 0.01));
    expect(goals.effectiveCarbs, closeTo(200, 0.01));
    expect(goals.effectiveFats, closeTo(66.67, 0.01));
  });
}
