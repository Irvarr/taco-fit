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
    final stage = result.failedStage?.label ?? 'startup';

    return Scaffold(
      backgroundColor: const Color(0xFFF2F2F7),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 44,
                  color: Color(0xFFEF5350),
                ),
                const SizedBox(height: 16),
                const Text(
                  "Taco Tuesday couldn't start",
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.bold,
                    color: Color(0xFF1C1C1E),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Something went wrong while preparing the $stage.',
                  style: const TextStyle(
                    fontSize: 14,
                    color: Color(0xFF636366),
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 16),

                // The reassurance that matters most on this screen.
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: const Color(0xFF43A047).withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.shield_outlined,
                        size: 18,
                        color: Color(0xFF43A047),
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Your logged food and goals have not been deleted or '
                          'changed. Nothing on this device was reset.',
                          style: TextStyle(
                            fontSize: 13,
                            color: Color(0xFF1C1C1E),
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 20),

                _ErrorDetails(result: result),
                const SizedBox(height: 24),

                SizedBox(
                  width: double.infinity,
                  height: 50,
                  child: FilledButton(
                    onPressed: onRetry,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFE8622A),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Text(
                      'Try again',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'If this keeps happening, restarting your device or '
                  'reinstalling after backing up may help.',
                  style: TextStyle(fontSize: 12, color: Color(0xFF8A8A8E)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Diagnostics block. The message always shows so a user can report it; the
/// stack trace is debug-only noise control, not secrecy.
class _ErrorDetails extends StatelessWidget {
  final BootstrapResult result;

  const _ErrorDetails({required this.result});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Details',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: Color(0xFF8A8A8E),
            ),
          ),
          const SizedBox(height: 6),
          SelectableText(
            '${result.error}',
            style: const TextStyle(
              fontSize: 12,
              color: Color(0xFF1C1C1E),
              height: 1.4,
            ),
          ),
          if (kDebugMode && result.stackTrace != null) ...[
            const SizedBox(height: 10),
            SelectableText(
              '${result.stackTrace}',
              maxLines: 12,
              style: const TextStyle(
                fontSize: 10,
                color: Color(0xFF8A8A8E),
                height: 1.3,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
