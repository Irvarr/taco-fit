// lib/providers/settings_provider.dart

import 'package:material_ui/material_ui.dart';

import '../repositories/settings_repository.dart';

class SettingsProvider extends ChangeNotifier {
  final SettingsRepository _repository;

  SettingsProvider({SettingsRepository? repository})
    : _repository = repository ?? SettingsRepository();

  late ThemeMode _themeMode = ThemeMode.values.firstWhere(
    (m) => m.name == _repository.themeMode,
    orElse: () => ThemeMode.system,
  );

  ThemeMode get themeMode => _themeMode;

  Future<void> setThemeMode(ThemeMode mode) async {
    _themeMode = mode;
    notifyListeners();
    await _repository.setThemeMode(mode.name);
  }
}
