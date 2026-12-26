// lib/app/startup_failure_screen.dart
//
// Shown when AppBootstrap reports a fatal failure.
//
// The single most important thing this screen does is tell the truth: startup
// failed, and nothing was deleted. The app never "recovers" by wiping the local
// database, so a user hitting this screen still has every logged meal on disk
// and a later build can read it.

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

import 'app_bootstrap.dart';

class StartupFailureScreen extends StatelessWidget {
  final BootstrapResult result;
  final VoidCallback onRetry;

  const StartupFailureScreen({
    super.key,
    required this.result,
    required this.onRetry,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stage = result.failedStage?.label ?? 'app';

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Taco Tuesday couldn’t start',
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text('Something went wrong while preparing the $stage.'),
                const SizedBox(height: 16),
                // The two things that matter most here: nothing was lost, and
                // the usual advice for a broken app would lose it.
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      'Your diary and goals have not been deleted or changed. '
                      'Please don’t uninstall the app or clear its data: that '
                      'would delete them.',
                      style: theme.textTheme.bodyLarge,
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                const Text(
                  'Check that your phone has free space, restart it, and try '
                  'again.',
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: onRetry,
                  child: const Text('Try again'),
                ),
                const SizedBox(height: 16),
                Text('Details', style: theme.textTheme.labelLarge),
                const SizedBox(height: 4),
                SelectableText(
                  '${result.error}',
                  style: theme.textTheme.bodySmall,
                ),
                if (kDebugMode && result.stackTrace != null) ...[
                  const SizedBox(height: 8),
                  SelectableText(
                    '${result.stackTrace}',
                    maxLines: 12,
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
