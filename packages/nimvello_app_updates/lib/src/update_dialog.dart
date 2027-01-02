import 'package:material_ui/material_ui.dart';

import 'app_updates.dart';
import 'store_updates.dart';

/// Shows an optional Material prompt with app-supplied, localizable copy.
///
/// Returns `null` when nothing was chosen. Throws an `AppUpdateException` when
/// what was chosen fails.
Future<UpdateAction?> showNimvelloUpdateDialog(
  BuildContext context, {
  required AppUpdates updates,
  required UpdateCheck offer,
  required String title,
  required String updateLabel,
  required String laterLabel,
  required String storeLabel,
  String? message,
}) async {
  if (!context.mounted) return null;
  if (updates.isDeferred) return UpdateAction.deferred;
  if (offer.status != UpdateStatus.available &&
      offer.status != UpdateStatus.readyToInstall) {
    return null;
  }
  final action = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: message == null ? null : Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(laterLabel),
        ),
        if (offer.canUpdateInApp && updates.storeLinks.isNotEmpty)
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(storeLabel),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(offer.canUpdateInApp ? updateLabel : storeLabel),
        ),
      ],
    ),
  );
  if (!context.mounted || action == null) return null;
  return action ? updates.update(offer) : updates.openStore();
}
