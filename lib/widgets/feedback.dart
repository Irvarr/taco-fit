// lib/widgets/feedback.dart
//
// Telling people what just happened, and letting them take it back.

import 'package:material_ui/material_ui.dart';

/// Shows [message], with Undo when [onUndo] is given.
void showMessage(
  ScaffoldMessengerState messenger,
  String message, {
  VoidCallback? onUndo,
}) {
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        // Long enough to read and react; it must not stay until dismissed,
        // which is the default when there is an action.
        duration: Duration(seconds: onUndo == null ? 3 : 6),
        persist: false,
        action: onUndo == null
            ? null
            : SnackBarAction(label: 'Undo', onPressed: onUndo),
      ),
    );
}

/// Runs a write and reports failure instead of pretending it worked.
/// Returns whether it succeeded.
Future<bool> tryWrite(
  ScaffoldMessengerState messenger,
  Future<void> Function() write, {
  String failure = 'Could not save. Check your phone has free space.',
}) async {
  try {
    await write();
    return true;
  } catch (_) {
    showMessage(messenger, failure);
    return false;
  }
}
