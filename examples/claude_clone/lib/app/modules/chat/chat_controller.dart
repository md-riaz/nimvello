import 'package:material_ui/material_ui.dart';
import 'package:nimvello/nimvello.dart';
import 'package:nimvello_media/nimvello_media.dart';

import '../home/conversation_model.dart';
import '../home/conversations_datasource.dart';
import 'chat_message.dart';
import 'demo_upload_adapter.dart';
import 'messages_datasource.dart';
import 'widgets/rename_dialog.dart';

class ChatController extends NimvelloController with AttachmentsMixin {
  @override
  Future<List<MediaAttachment>?> presentAttachmentPicker(
    PickerConfig config,
  ) async {
    final context = Get.context;
    if (context == null) return null;
    final source = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (config.allowGallery)
              ListTile(
                leading: const Icon(Icons.photo),
                title: const Text('Photos'),
                onTap: () => Nimvello.nav.back(result: 'photos'),
              ),
            if (config.allowFiles)
              ListTile(
                leading: const Icon(Icons.attach_file),
                title: const Text('Files'),
                onTap: () => Nimvello.nav.back(result: 'files'),
              ),
          ],
        ),
      ),
    );
    try {
      return await _pick(source, config);
    } on MediaPermissionDeniedException {
      Nimvello.feedback.error('Allow access to your photos in the settings');
      return null;
    } on MediaPickerException {
      Nimvello.feedback.error('Could not open the picker');
      return null;
    }
  }

  Future<List<MediaAttachment>?> _pick(
    String? source,
    PickerConfig config,
  ) async {
    if (source == 'photos') {
      return config.allowMultiple
          ? NimvelloMedia.picker.pickMultiImage(
              imageQuality: config.imageQuality,
            )
          : [
              ?await NimvelloMedia.picker.pickImage(
                imageQuality: config.imageQuality,
              ),
            ];
    }
    if (source == 'files') {
      return config.allowMultiple
          ? NimvelloMedia.picker.pickFiles(
              allowedExtensions: config.allowedFileExtensions,
            )
          : [
              ?await NimvelloMedia.picker.pickFile(
                allowedExtensions: config.allowedFileExtensions,
              ),
            ];
    }
    return null;
  }

  final MessagesDataSource _messagesDs;
  final ConversationsDataSource _conversationsDs;

  final messages = <ChatMessage>[].obs;
  final isTyping = false.obs;
  final hasEarlier = false.obs;
  final loadingEarlier = false.obs;
  final inputController = TextEditingController();
  final scrollController = ScrollController();

  // Eagerly initialized (not late final) — avoids LateInitializationError that corrupts GetX proxy state before _bootstrapFromId completes.
  final conversation = Rx<ConversationModel>(
    ConversationModel(
      id: '',
      title: '',
      lastMessage: '',
      updatedAt: DateTime.utc(2020),
    ),
  );

  /// ID of the oldest loaded message — used as cursor for the next
  /// "load earlier" request.
  String? _earlierCursor;

  ChatController({
    MessagesDataSource? messagesDs,
    ConversationsDataSource? conversationsDs,
    this.uploadAdapter = const DemoUploadAdapter(),
  }) : _messagesDs = messagesDs ?? MockMessagesDataSource(),
       _conversationsDs = conversationsDs ?? MockConversationsDataSource();

  @override
  final UploadAdapter uploadAdapter;

  @override
  void onInit() {
    super.onInit();
    final id = Nimvello.nav.parameters['id'];
    if (id == null || id.isEmpty) {
      Nimvello.nav.back<void>();
      return;
    }
    final args = Nimvello.nav.arguments;
    if (args is ConversationModel && args.id == id) {
      conversation.value = args;
      _loadMessages();
    } else {
      conversation.value = ConversationModel(
        id: id,
        title: 'Loading...',
        lastMessage: '',
        updatedAt: DateTime.utc(2020),
      );
      _bootstrapFromId(id);
    }
  }

  Future<void> _bootstrapFromId(String id) async {
    final result = await run(() => _conversationsDs.getById(id));
    if (result case Success(value: final ConversationModel conv)) {
      conversation.value = conv;
      _loadMessages();
    } else {
      Nimvello.nav.back<void>();
    }
  }

  @override
  void onClose() {
    inputController.dispose();
    scrollController.dispose();
    super.onClose();
  }

  // ---------------------------------------------------------------------------
  // Message loading
  // ---------------------------------------------------------------------------

  Future<void> _loadMessages() async {
    await run(() async {
      final page = await _messagesDs.getPage(conversation.value.id);
      messages.assignAll(page.data);
      _earlierCursor = page.nextCursor;
      hasEarlier.value = page.hasMore;
      _scrollToBottom();
    });
  }

  /// Loads the next earlier page and prepends it to [messages].
  Future<void> loadEarlier() async {
    if (loadingEarlier.value || !hasEarlier.value) return;
    loadingEarlier.value = true;
    await run(() async {
      final page = await _messagesDs.getPage(
        conversation.value.id,
        beforeId: _earlierCursor,
      );
      // Capture the current max extent before prepending so we can restore
      // the reading position — without this the viewport snaps upward.
      final prevMax = scrollController.hasClients
          ? scrollController.position.maxScrollExtent
          : 0.0;
      messages.insertAll(0, page.data);
      _earlierCursor = page.nextCursor;
      hasEarlier.value = page.hasMore;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!isClosed && scrollController.hasClients) {
          final delta = scrollController.position.maxScrollExtent - prevMax;
          scrollController.jumpTo(scrollController.offset + delta);
        }
      });
    }, reportError: false);
    loadingEarlier.value = false;
  }

  // ---------------------------------------------------------------------------
  // Sending
  // ---------------------------------------------------------------------------

  Future<void> sendMessage() async {
    if (isTyping.value) return;
    final text = inputController.text.trim();
    if (text.isEmpty && !hasAttachments) return;

    isTyping.value = true;
    ChatMessage? optimistic;

    // The page shows the failure in its banner, so no message on top of it.
    final result = await run(() async {
      if (hasAttachments) await uploadAll();
      final urls = uploadedUrls;

      optimistic = ChatMessage(
        id: UniqueKey().toString(),
        content: text,
        role: MessageRole.user,
        createdAt: DateTime.now(),
      );
      messages.add(optimistic!);
      _scrollToBottom();

      final reply = await _messagesDs.sendMessage(
        conversation.value.id,
        text,
        attachmentUrls: urls,
      );
      messages.add(reply);
      inputController.clear();
      attachments.clear();

      // The primary send succeeded — don't roll back the user message if a
      // non-fatal secondary side effect (preview update) throws below.
      optimistic = null;

      // Keep the conversation's list preview in sync so the home list doesn't
      // show a stale last message. Persisted through the conversations data
      // source (single write) rather than mutating a second store by hand.
      final preview = text.isNotEmpty ? text : 'Attachment';
      final updatedAt = DateTime.now();
      await _conversationsDs.updateLastMessage(
        conversation.value.id,
        preview,
        updatedAt: updatedAt,
      );
      conversation.value = conversation.value.copyWith(
        lastMessage: preview,
        updatedAt: updatedAt,
      );
    }, reportError: false);

    if (result case Failed()) messages.remove(optimistic);
    isTyping.value = false;
    _scrollToBottom();
  }

  // ---------------------------------------------------------------------------
  // Conversation mutations
  // ---------------------------------------------------------------------------

  Future<void> renameConversation() async {
    final newTitle = await Get.dialog<String>(
      RenameConversationDialog(initialTitle: conversation.value.title),
    );
    if (newTitle == null || newTitle.trim().isEmpty) return;
    final trimmed = newTitle.trim();
    final result = await run(() async {
      await _messagesDs.rename(conversation.value.id, trimmed);
      await _conversationsDs.rename(conversation.value.id, trimmed);
    });
    if (result case Failed()) return;
    conversation.value = conversation.value.copyWith(title: trimmed);
    Nimvello.feedback.success('Renamed');
  }

  Future<void> toggleStar() async {
    final newStarred = !conversation.value.isStarred;
    conversation.value = conversation.value.copyWith(isStarred: newStarred);
    final result = await run(() async {
      await _messagesDs.toggleStar(conversation.value.id);
      await _conversationsDs.toggleStar(conversation.value.id);
    });
    if (result case Failed()) {
      conversation.value = conversation.value.copyWith(isStarred: !newStarred);
      return;
    }
    Nimvello.feedback.success(
      newStarred ? 'Added to starred' : 'Removed from starred',
    );
  }

  Future<void> clearHistory() async {
    if (isTyping.value) {
      Nimvello.feedback.success('Wait for the current reply to finish');
      return;
    }
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        confirmLabel: 'Confirm',
        cancelLabel: 'Cancel',
        title: 'Clear history',
        message: 'This will remove all messages from this conversation.',
      ),
    );
    if (!confirmed) return;
    final result = await run(() async {
      await _messagesDs.clearMessages(conversation.value.id);
      await _conversationsDs.clearHistory(conversation.value.id);
    });
    if (result case Failed()) return;
    messages.clear();
    hasEarlier.value = false;
    _earlierCursor = null;
    conversation.value = conversation.value.copyWith(lastMessage: '');
    Nimvello.feedback.success('Chat history cleared');
  }

  Future<void> deleteConversation() async {
    final confirmed = await Nimvello.feedback.confirm(
      ConfirmationRequest(
        confirmLabel: 'Confirm',
        cancelLabel: 'Cancel',
        title: 'Delete conversation',
        message: 'This will permanently delete this conversation and all its messages.',
      ),
    );
    if (!confirmed) return;
    final result = await run(() async {
      await _messagesDs.delete(conversation.value.id);
      await _conversationsDs.delete(conversation.value.id);
    });
    if (result case Failed()) return;
    Nimvello.nav.back();
    Nimvello.feedback.success('Conversation deleted');
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  void _scrollToBottom() {
    Future<void>.delayed(const Duration(milliseconds: 80), () {
      if (!isClosed && scrollController.hasClients) {
        scrollController.animateTo(
          scrollController.position.maxScrollExtent,
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeOut,
        );
      }
    });
  }
}
