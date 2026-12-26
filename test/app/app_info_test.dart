import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:macro_taco/app/app_info.dart';

void main() {
  test('the version shown in Settings is the one being released', () {
    final line = File('pubspec.yaml')
        .readAsLinesSync()
        .firstWhere((l) => l.startsWith('version:'));
    expect(line.split(':')[1].trim().split('+').first, appVersion);
  });
}
