import 'package:nimvello_flutter_ui/nimvello_flutter_ui.dart';
import 'package:nimvello/nimvello.dart';

import '../../data/message.dart';
import 'chat_controller.dart';

/// A single conversation's message thread — WhatsApp-style bubbles, an
/// offline banner driven by the demo's connectivity toggle, and a compose
/// bar that writes through `nimvello_offline`'s offline-first repository.
class ChatPage extends GetView<ChatController> {
  const ChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Nimvello.nav.back(),
        ),
        title: Text(controller.conversationTitle),
      ),
      body: Column(
        children: [
          Obx(() {
            if (controller.isOnline.value) return const SizedBox.shrink();
            return Container(
              width: double.infinity,
              color: Theme.of(context).colorScheme.errorContainer,
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacingMd,
                vertical: tokens.spacingSm,
              ),
              child: Row(
                children: [
                  Icon(
                    Icons.cloud_off,
                    size: 16,
                    color: Theme.of(context).colorScheme.onErrorContainer,
                  ),
                  SizedBox(width: tokens.spacingSm),
                  Expanded(
                    child: Text(
                      "You're offline — messages will send when you "
                      'reconnect.',
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onErrorContainer,
                        fontSize: 12,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
          Expanded(
            child: Obx(() {
              final items = controller.messages;
              if (items.isEmpty) {
                return const Center(child: Text('No messages yet. Say hi!'));
              }
              return ListView.builder(
                padding: EdgeInsets.symmetric(vertical: tokens.spacingSm),
                itemCount: items.length,
                itemBuilder: (context, index) =>
                    _MessageBubble(message: items[index]),
              );
            }),
          ),
          _ComposeBar(controller: controller),
        ],
      ),
    );
  }
}

class _MessageBubble extends StatelessWidget {
  final Message message;

  const _MessageBubble({required this.message});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tokens = DesignTokens.of(context);
    final isOutgoing = message.outgoing;

    return Align(
      alignment: isOutgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * 0.75,
        ),
        margin: EdgeInsets.symmetric(
          horizontal: tokens.spacingSm + tokens.spacingXs,
          vertical: tokens.spacingXs,
        ),
        padding: EdgeInsets.symmetric(
          horizontal: tokens.spacingSm + tokens.spacingXs,
          vertical: tokens.spacingSm,
        ),
        decoration: BoxDecoration(
          color: isOutgoing
              ? scheme.primaryContainer
              : scheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              message.body,
              style: TextStyle(
                color: isOutgoing
                    ? scheme.onPrimaryContainer
                    : scheme.onSurfaceVariant,
              ),
            ),
            if (isOutgoing) ...[
              SizedBox(height: tokens.spacingXs / 2),
              Icon(
                message.isPending ? Icons.schedule : Icons.done,
                size: 14,
                color: scheme.onPrimaryContainer.withValues(alpha: 0.7),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ComposeBar extends StatelessWidget {
  final ChatController controller;

  const _ComposeBar({required this.controller});

  @override
  Widget build(BuildContext context) {
    final tokens = DesignTokens.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.all(tokens.spacingSm),
        child: Row(
          children: [
            Expanded(
              child: TextField(
                controller: controller.composeController,
                textInputAction: TextInputAction.send,
                onSubmitted: controller.send,
                decoration: InputDecoration(
                  hintText: 'Message',
                  border: const OutlineInputBorder(
                    borderRadius: BorderRadius.all(Radius.circular(24)),
                  ),
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: tokens.spacingMd,
                    vertical: tokens.spacingSm + tokens.spacingXs / 2,
                  ),
                ),
              ),
            ),
            SizedBox(width: tokens.spacingSm),
            IconButton.filled(
              icon: const Icon(Icons.send),
              onPressed: () =>
                  controller.send(controller.composeController.text),
            ),
          ],
        ),
      ),
    );
  }
}
