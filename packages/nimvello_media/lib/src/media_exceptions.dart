import 'package:nimvello_core/nimvello_core.dart';

import 'attachment.dart';

/// A pick failed, for example because the platform has no camera. A cancelled
/// pick is not a failure.
///
/// Denied access is the [MediaPermissionDeniedException] kind.
class MediaPickerException implements Exception {
  /// What the platform threw.
  final Object cause;

  const MediaPickerException(this.cause);

  @override
  String toString() => 'MediaPickerException: $cause';
}

/// The user, or a rule on the device, does not allow access to the camera or
/// the photos.
///
/// ```dart
/// try {
///   await media.pickImage(source: ImageSource.camera);
/// } on MediaPermissionDeniedException {
///   // Point the user to the system settings.
/// } on MediaPickerException {
///   // Any other failed pick.
/// }
/// ```
final class MediaPermissionDeniedException extends MediaPickerException {
  const MediaPermissionDeniedException(super.cause);

  @override
  String toString() => 'MediaPermissionDeniedException: $cause';
}

/// An upload failed.
///
/// Its [NimvelloFailure] is that of the first of the [failed] attachments, so a
/// lost connection stays a [NetworkFailure].
class MediaUploadException implements FailureSource {
  final String message;

  /// The attachments that `AttachmentsMixin.uploadAll` found in the error
  /// state. Empty when an adapter throws this.
  final List<MediaAttachment> failed;

  const MediaUploadException(this.message, {this.failed = const []});

  @override
  NimvelloFailure toFailure([StackTrace? stackTrace]) =>
      failed.firstOrNull?.failure ?? UnexpectedFailure(this, stackTrace);

  @override
  String toString() => 'MediaUploadException: $message';
}
