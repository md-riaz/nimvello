import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';

import 'package:claude_clone/app/modules/home/conversation_model.dart';
import 'package:claude_clone/app/modules/home/conversations_datasource.dart';
import 'package:claude_clone/app/modules/home/home_controller.dart';

class _OfflineConversations extends MockConversationsDataSource {
  @override
  Future<PaginatedData<ConversationModel>> getPage(int page) =>
      Future.error(StateError('offline'));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  tearDown(Nimvello.reset);

  test('toggling the theme leaves the load failure of the list', () async {
    final theme = FakeTheme();
    final feedback = FakeFeedback();
    await Nimvello.testBoot(theme: theme, feedback: feedback);
    final controller = HomeController(dataSource: _OfflineConversations());
    await controller.reload();
    final failure = controller.failure;
    expect(failure, isNotNull);

    await controller.toggleTheme();
    expect(theme.mode, ThemeMode.dark);
    expect(controller.failure, failure);

    final reported = feedback.errors.length;
    theme.failure = StateError('disk');
    await controller.toggleTheme();
    expect(theme.mode, ThemeMode.dark);
    expect(controller.failure, failure);
    expect(feedback.errors, hasLength(reported + 1));
  });
}
