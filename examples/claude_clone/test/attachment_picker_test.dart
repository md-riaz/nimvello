import 'package:claude_clone/app/modules/chat/chat_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello/testing.dart';
import 'package:nimvello_media/nimvello_media.dart';
import 'package:nimvello_media/testing.dart';

void main() {
  tearDown(Nimvello.reset);

  testWidgets('a failed pick is reported and attaches nothing', (tester) async {
    final feedback = FakeFeedback();
    await Nimvello.testBoot(
      feedback: feedback,
      plugins: [
        FakeMediaPicker(failure: const MediaPickerException('access denied')),
      ],
    );
    await tester.pumpWidget(
      MaterialApp(navigatorKey: Get.key, home: const Scaffold()),
    );
    final controller = ChatController(uploadAdapter: FakeUploadAdapter());

    final done = controller.showAttachmentPicker();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    await done;

    expect(feedback.errors, ['Could not open the picker']);
    expect(controller.attachments, isEmpty);
  });
}
