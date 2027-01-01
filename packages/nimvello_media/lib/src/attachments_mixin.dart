import 'dart:async';

import 'package:get/get.dart';
import 'package:nimvello_core/nimvello_core.dart';

import 'attachment.dart';
import 'media_exceptions.dart';
import 'upload_adapter.dart';

/// Mix into any [GetxController] subclass to add reactive attachment
/// management: picking, uploading with progress, retry, and removal.
///
/// ```dart
/// class PostController extends GetxController with AttachmentsMixin {
///   PostController(this.uploadAdapter);
///
///   @override
///   final UploadAdapter uploadAdapter;
///
///   Future<void> submit() async {
///     await uploadAll();                              // upload pending files
///     await _api.createPost(text: body.value, data: {
///       'media_ids': mediaIds,                       // server-assigned IDs
///     });
///     attachments.clear();
///   }
/// }
/// ```
///
/// Implement [presentAttachmentPicker] to present your app's picker UI.
/// Read a reactive property such as `attachments.isEmpty` synchronously
/// inside an `Obx` when rendering attachment state.
mixin AttachmentsMixin {
  final attachments = <MediaAttachment>[].obs;
  final _uploadsInFlight = <String, Future<void>>{};

  /// Uploads the attachments.
  UploadAdapter get uploadAdapter;

  /// Opens the source picker and adds the selected files.
  ///
  /// If [config.uploadImmediately] is true, picked files are uploaded right
  /// after the picker closes.
  Future<void> showAttachmentPicker([
    PickerConfig config = const PickerConfig(),
  ]) async {
    final picked = await presentAttachmentPicker(config);
    if (picked == null || picked.isEmpty) return;
    for (final a in picked) {
      attachments.add(a);
    }
    if (config.uploadImmediately) await uploadAll();
  }

  /// Presents the app's picker and returns its chosen attachments.
  Future<List<MediaAttachment>?> presentAttachmentPicker(PickerConfig config);

  /// Append a pre-built attachment (e.g. loaded from remote).
  void addAttachment(MediaAttachment attachment) {
    attachments.add(attachment);
  }

  /// Remove an attachment by [id], regardless of its upload status.
  void removeAttachment(String id) {
    attachments.removeWhere((a) => a.id == id);
  }

  /// Upload a single [AttachmentStatus.pending] attachment.
  ///
  /// Transitions through [AttachmentStatus.uploading] → [AttachmentStatus.done]
  /// (or [AttachmentStatus.error] on failure, which sets
  /// [MediaAttachment.failure]).  Safe to call concurrently: a
  /// call for a running upload completes when that upload does.
  Future<void> uploadAttachment(String id) {
    final running = _uploadsInFlight[id];
    if (running != null) return running;
    final idx = attachments.indexWhere((a) => a.id == id);
    if (idx < 0 || attachments[idx].status != AttachmentStatus.pending) {
      return Future.value();
    }
    // Registered before the upload starts, because listeners of the list run
    // as soon as the status changes.
    final done = Completer<void>();
    _uploadsInFlight[id] = done.future;
    done.complete(_upload(id, idx));
    return done.future;
  }

  Future<void> _upload(String id, int idx) async {
    attachments[idx] = attachments[idx].copyWith(
      status: AttachmentStatus.uploading,
      progress: 0,
    );

    try {
      final result = await uploadAdapter.upload(
        attachments[idx],
        onProgress: (p) {
          final i = attachments.indexWhere((a) => a.id == id);
          if (i >= 0) attachments[i] = attachments[i].copyWith(progress: p);
        },
      );
      final i = attachments.indexWhere((a) => a.id == id);
      if (i >= 0) {
        attachments[i] = attachments[i].copyWith(
          status: AttachmentStatus.done,
          remoteUrl: result.url,
          mediaId: result.mediaId,
          mediaUuid: result.mediaUuid,
          progress: 1,
        );
      }
    } catch (error, stackTrace) {
      final i = attachments.indexWhere((a) => a.id == id);
      if (i >= 0) {
        attachments[i] = attachments[i].copyWith(
          status: AttachmentStatus.error,
          failure: NimvelloFailure.from(error, stackTrace),
        );
      }
    } finally {
      _uploadsInFlight.remove(id);
    }
  }

  /// Reset an errored attachment to [AttachmentStatus.pending] and retry.
  Future<void> retryAttachment(String id) async {
    final running = _uploadsInFlight[id];
    if (running != null) return running;
    final idx = attachments.indexWhere((a) => a.id == id);
    if (idx >= 0) {
      attachments[idx] = attachments[idx].copyWith(
        status: AttachmentStatus.pending,
        progress: 0,
      );
      await uploadAttachment(id);
    }
  }

  /// Upload all [AttachmentStatus.pending] attachments sequentially, then wait
  /// for uploads started elsewhere.
  ///
  /// Throws [MediaUploadException] if any attachment ends in [AttachmentStatus.error] so
  /// callers cannot silently submit with missing files.
  Future<void> uploadAll() async {
    for (final a
        in attachments
            .where((a) => a.status == AttachmentStatus.pending)
            .toList()) {
      await uploadAttachment(a.id);
    }
    while (_uploadsInFlight.isNotEmpty) {
      await Future.wait(_uploadsInFlight.values.toList());
    }
    final failed = attachments
        .where((a) => a.status == AttachmentStatus.error)
        .toList();
    if (failed.isNotEmpty) {
      throw MediaUploadException(
        '${failed.length} attachment(s) failed to upload. '
        'Remove or retry them before submitting.',
        failed: failed,
      );
    }
  }

  bool get hasAttachments => attachments.isNotEmpty;

  bool get isUploading =>
      attachments.any((a) => a.status == AttachmentStatus.uploading);

  bool get allSettled => attachments.every(
    (a) =>
        a.status == AttachmentStatus.done || a.status == AttachmentStatus.error,
  );

  /// Remote URLs for all successfully uploaded attachments.
  List<String> get uploadedUrls => attachments
      .where((a) => a.remoteUrl != null)
      .map((a) => a.remoteUrl!)
      .toList();

  /// Server-assigned media IDs for all successfully uploaded attachments.
  ///
  /// Use this with Laravel Media Library to associate uploaded files with a
  /// model: `await api.post('/posts', data: {'media_ids': mediaIds})`.
  List<String> get mediaIds => attachments
      .where((a) => a.mediaId != null)
      .map((a) => a.mediaId!)
      .toList();

  /// Server-assigned UUIDs for all successfully uploaded attachments.
  List<String> get mediaUuids => attachments
      .where((a) => a.mediaUuid != null)
      .map((a) => a.mediaUuid!)
      .toList();
}
