import 'attachment.dart';

/// A pick failed, for example because access was denied or the platform has no
/// camera. A cancelled pick is not a failure.
class MediaPickerException implements Exception {
  /// What the platform threw.
  final Object cause;

  const MediaPickerException(this.cause);

  @override
  String toString() => 'MediaPickerException: $cause';
}

/// An upload failed.
class MediaUploadException implements Exception {
  final String message;

  /// The attachments that `AttachmentsMixin.uploadAll` found in the error
  /// state. Empty when an adapter throws this.
  final List<MediaAttachment> failed;

  const MediaUploadException(this.message, {this.failed = const []});

  @override
  String toString() => 'MediaUploadException: $message';
}
