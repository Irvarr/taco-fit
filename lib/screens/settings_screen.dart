// lib/screens/settings_screen.dart
//
// Appearance, backup and restore, where the food data comes from, and privacy.

import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../app/app_info.dart';
import '../providers/food_library.dart';
import '../providers/goals_provider.dart';
import '../providers/meal_log_provider.dart';
import '../providers/settings_provider.dart';
import '../services/backup_service.dart';
import '../utils/formatting.dart';
import '../widgets/feedback.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = context.watch<SettingsProvider>();

    Widget heading(String text) => Padding(
      padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
      child: Semantics(
        header: true,
        child: Text(text, style: theme.textTheme.titleMedium),
      ),
    );

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        children: [
          heading('Appearance'),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SegmentedButton<ThemeMode>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: ThemeMode.system, label: Text('System')),
                ButtonSegment(value: ThemeMode.light, label: Text('Light')),
                ButtonSegment(value: ThemeMode.dark, label: Text('Dark')),
              ],
              selected: {settings.themeMode},
              onSelectionChanged: (v) => settings.setThemeMode(v.single),
            ),
          ),
          heading('Your data'),
          ListTile(
            leading: const Icon(Icons.save_alt_rounded),
            title: const Text('Save a backup'),
            subtitle: const Text(
              'One file with your diary, foods and goals, saved where you '
              'choose',
            ),
            onTap: () => _export(context),
          ),
          ListTile(
            leading: const Icon(Icons.restore_rounded),
            title: const Text('Restore a backup'),
            subtitle: const Text('Adds to what is here. Deletes nothing.'),
            onTap: () => _import(context),
          ),
          heading('About'),
          const _Note(
            title: 'Private by design',
            body:
                'Your diary stays on this phone. There is no account, no '
                'advertising and no tracking, and the app never uses the '
                'internet. If your phone backs up apps, your diary may be in '
                'that backup.',
          ),
          const _Note(
            title: 'Where the food data comes from',
            body:
                'U.S. Department of Agriculture, Agricultural Research '
                'Service. FoodData Central, 2019. fdc.nal.usda.gov. Values are '
                'averages; a particular product can differ.',
          ),
          const _Note(
            title: 'Not medical advice',
            body:
                'Taco Tuesday is a food diary. Talk to a doctor or dietitian '
                'about what is right for you.',
          ),
          ListTile(
            title: const Text('Open-source licenses'),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () => showLicensePage(
              context: context,
              applicationName: 'Taco Tuesday',
              applicationVersion: appVersion,
            ),
          ),
          const ListTile(title: Text('Version'), trailing: Text(appVersion)),
        ],
      ),
    );
  }

  Future<void> _export(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      final saved = await FilePicker.saveFile(
        fileName: BackupService.fileName(),
        bytes: utf8.encode(const BackupService().export()),
        mimeType: 'application/json',
      );
      if (saved != null) showMessage(messenger, 'Backup saved');
    } catch (_) {
      showMessage(messenger, 'Could not save the backup. Try another folder.');
    }
  }

  Future<void> _import(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final log = context.read<MealLogProvider>();
    final goals = context.read<GoalsProvider>();
    final library = context.read<FoodLibrary>();
    const service = BackupService();
    try {
      // Any file type: Android often does not recognise .json, and would show
      // the user's own backup greyed out.
      final file = await FilePicker.pickFile();
      if (file == null) return;
      final String contents;
      try {
        contents = utf8.decode(await file.readAsBytes());
      } on FormatException {
        throw const BackupException('This file is not a Taco Tuesday backup.');
      }
      final backup = service.parse(contents);
      if (!context.mounted) return;
      if (!await _confirm(context, backup, log)) return;
      final added = await service.restore(backup);
      log.reload();
      goals.reload();
      library.reload();
      showMessage(
        messenger,
        added == 0
            ? 'Restored. Everything in the diary was already here.'
            : 'Restored $added ${added == 1 ? 'entry' : 'entries'}',
      );
    } on BackupException catch (e) {
      showMessage(messenger, e.message);
    } catch (_) {
      showMessage(messenger, 'Could not restore the backup.');
    }
  }

  Future<bool> _confirm(
    BuildContext context,
    Backup backup,
    MealLogProvider log,
  ) async {
    final entries = backup.meals.length;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restore this backup?'),
        content: Text(
          '${formatWhole(entries.toDouble())} '
          '${entries == 1 ? 'entry' : 'entries'} over ${backup.days} '
          '${backup.days == 1 ? 'day' : 'days'}, and '
          '${backup.customFoods.length} of your own foods. '
          'They are added to this phone, and nothing is deleted.'
          '${backup.goals == null ? '' : ' Your goals change to the ones in the backup.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Restore'),
          ),
        ],
      ),
    );
    return result ?? false;
  }
}

class _Note extends StatelessWidget {
  final String title;
  final String body;

  const _Note({required this.title, required this.body});

  @override
  Widget build(BuildContext context) => ListTile(
    title: Text(title),
    subtitle: Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: Text(body),
    ),
  );
}
