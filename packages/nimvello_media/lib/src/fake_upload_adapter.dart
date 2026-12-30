import 'dart:collection';

import 'attachment.dart';
import 'upload_adapter.dart';

/// An [UploadAdapter] that uploads nothing and records what it was given.
///
/// The URL of an upload is `https://fake.invalid/<name>`, and its media ID
/// counts from `1`.
class FakeUploadAdapter implements UploadAdapter {
  FakeUploadAdapter({this.failure});

  /// When set, every upload throws it.
  Exception? failure;

  final _uploaded = <MediaAttachment>[];
  late final List<MediaAttachment> uploaded = UnmodifiableListView(_uploaded);

  @override
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    if (failure case final failure?) throw failure;
    _uploaded.add(attachment);
    onProgress?.call(1);
    return UploadResult(
      url: 'https://fake.invalid/${attachment.name}',
      mediaId: '${_uploaded.length}',
      mediaUuid: attachment.id,
    );
  }
}
