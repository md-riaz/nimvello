import 'attachment.dart';

/// The result returned by [UploadAdapter.upload].
///
/// Carries the display URL plus the server-assigned identifiers your backend
/// returns — numeric [mediaId] and [mediaUuid] from Laravel Media Library,
/// or just [url] for S3 / flat-file endpoints.
///
/// All fields from the raw server response are available in [meta] for
/// backends that return extra data (e.g. conversions, responsive images).
class UploadResult {
  final String url;
  final String? mediaId;
  final String? mediaUuid;
  final Map<String, dynamic> meta;

  const UploadResult({
    required this.url,
    this.mediaId,
    this.mediaUuid,
    this.meta = const {},
  });
}

/// Implement this interface to wire your server's file upload endpoint.
///
/// Return [UploadResult] on success; throw [Exception] on failure so
/// `AttachmentsMixin` can transition the attachment to the error state.
abstract interface class UploadAdapter {
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  });
}
