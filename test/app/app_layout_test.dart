// test/app/app_layout_test.dart
//
// Every screen, on a small phone and with large text, in light and dark, with
// Flutter's own accessibility checks. A RenderFlex overflow fails the test by
// itself: the first version clipped its tab labels on an ordinary phone.

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/app_harness.dart';
import 'app_flows_test.dart' show logBroccoli;

void main() {
  for (final (name, size, scale, theme) in [
    ('phone, light', const Size(390, 844), 1.0, ThemeMode.light),
    ('phone, dark', const Size(390, 844), 1.0, ThemeMode.dark),
    ('small phone', const Size(320, 568), 1.0, ThemeMode.light),
    ('largest text', const Size(360, 740), 2.0, ThemeMode.light),
    ('landscape', const Size(844, 390), 1.0, ThemeMode.light),
  ]) {
    testWidgets('every screen fits and is accessible: $name', (t) async {
      final semantics = t.ensureSemantics();
      final app = await AppHarness.start(
        t,
        size: size,
        textScale: scale,
        theme: theme,
        before: (app) async {
          await logBroccoli(app);
          await logBroccoli(app, daysAgo: 2);
        },
      );
      Future<void> check(String screen) async {
        expect(t.takeException(), isNull, reason: '$screen overflowed');
        await expectLater(t, meetsGuideline(textContrastGuideline));
        await expectLater(t, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(t, meetsGuideline(androidTapTargetGuideline));
      }

      await check('diary');
      await app.tap(find.text('All nutrients'));
      await check('nutrients');
      await app.back();
      await app.tap(find.text('Log food'));
      await check('add food');
      await t.enterText(find.byType(TextField), 'chicken');
      await app.settle();
      await check('search results');
      await app.tap(find.byType(ListTile));
      await check('food detail');
      await app.back();
      await app.tap(find.byTooltip('Clear search'));
      await app.tap(find.text('Quick add'));
      await check('quick add');
      await app.back();
      await app.tap(find.text('Create a food'));
      await check('create food');
      await app.back();
      await app.back();
      await app.tap(find.text('History'));
      await check('history');
      await app.tap(find.text('Goals'));
      await check('goals');
      await app.tap(find.byTooltip('Settings'));
      await check('settings');
      semantics.dispose();
      await app.stop();
    });
  }
}
