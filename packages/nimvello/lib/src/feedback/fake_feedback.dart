import 'dart:collection';

import 'feedback_presenter.dart';

/// A [FeedbackPresenter] that records what the app asked to show.
///
/// ```dart
/// final feedback = FakeFeedback(confirms: true);
/// await Nimvello.testBoot(feedback: feedback);
/// ```
class FakeFeedback implements FeedbackPresenter {
  FakeFeedback({this.confirms = false});

  /// The answer to every [confirm].
  bool confirms;

  final _successes = <String>[];
  final _errors = <String>[];
  final _confirmations = <ConfirmationRequest>[];

  late final List<String> successes = UnmodifiableListView(_successes);
  late final List<String> errors = UnmodifiableListView(_errors);
  late final List<ConfirmationRequest> confirmations = UnmodifiableListView(
    _confirmations,
  );

  @override
  void success(String message) => _successes.add(message);

  @override
  void error(String message) => _errors.add(message);

  @override
  Future<bool> confirm(ConfirmationRequest request) async {
    _confirmations.add(request);
    return confirms;
  }
}
