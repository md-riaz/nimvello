import 'package:material_ui/material_ui.dart';

import 'store_updates.dart';

/// Shows an optional Material prompt with app-supplied, localizable copy.
Future<UpdateAction?> showNimvelloUpdateDialog(
  BuildContext context, {
  required NimvelloAppUpdates updates,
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
