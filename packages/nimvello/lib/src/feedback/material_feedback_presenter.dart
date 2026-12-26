import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

import 'feedback_presenter.dart';

/// Shows messages as snack bars and confirmations as an [AlertDialog].
///
/// It finds the app through [navigatorKey], which is `Get.key` unless given.
/// Above that navigator it needs the `ScaffoldMessenger` and
/// `MaterialLocalizations` of `material_ui`:
///
/// * A `material_ui` `MaterialApp` with `navigatorKey: Get.key` has both.
/// * `GetMaterialApp` uses `Get.key` but has neither, because it builds the
///   `MaterialApp` of `package:flutter`. Add
///   `localizationsDelegates: [DefaultMaterialLocalizations.delegate]` and
///   `builder: (context, child) => ScaffoldMessenger(child: child!)`, both
///   from `material_ui`. Without them messages are dropped and [confirm] fails.
///
/// Before that navigator is mounted, messages are dropped and [confirm] throws
/// a [StateError].
class MaterialFeedbackPresenter implements FeedbackPresenter {
  const MaterialFeedbackPresenter({this.navigatorKey});

  final GlobalKey<NavigatorState>? navigatorKey;

  BuildContext? get _context => (navigatorKey ?? Get.key).currentContext;

  void _show(String message) {
    final context = _context;
    if (context == null) return;
    ScaffoldMessenger.maybeOf(context)
        ?.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  void success(String message) => _show(message);

  @override
  void error(String message) => _show(message);

  @override
  Future<bool> confirm(ConfirmationRequest request) async {
    final context = _context;
    if (context == null) {
      throw StateError(
        'No navigator to show a confirmation on. Give the app '
        'navigatorKey: Get.key, or pass its key to MaterialFeedbackPresenter.',
      );
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(request.title),
        content: Text(request.message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(request.cancelLabel),
          ),
          TextButton(
            style: request.destructive
                ? TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                  )
                : null,
            onPressed: () => Navigator.pop(context, true),
            child: Text(request.confirmLabel),
          ),
        ],
      ),
    );
    // Null is a dialog dismissed without an answer.
    return confirmed ?? false;
  }
}
