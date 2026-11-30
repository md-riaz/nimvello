import 'velora_attachment.dart';

/// The result returned by [VeloraUploadAdapter.upload].
///
/// Carries the display URL plus the server-assigned identifiers your backend
/// returns — numeric [mediaId] and [mediaUuid] from Laravel Media Library,
/// or just [url] for S3 / flat-file endpoints.
///
/// All fields from the raw server response are available in [meta] for
/// backends that return extra data (e.g. conversions, responsive images).
class VeloraUploadResult {
  final String url;
  final String? mediaId;
  final String? mediaUuid;
  final Map<String, dynamic> meta;

  const VeloraUploadResult({
    required this.url,
    this.mediaId,
    this.mediaUuid,
    this.meta = const {},
  });
}

/// Implement this interface to wire your server's file upload endpoint.
///
/// Return [VeloraUploadResult] on success; throw [Exception] on failure so
/// `VeloraAttachmentsMixin` can transition the attachment to the error state.
abstract class VeloraUploadAdapter {
  Future<VeloraUploadResult> upload(
    VeloraAttachment attachment, {
    void Function(double progress)? onProgress,
  });
}

/// Development stub — simulates upload latency and progress callbacks.
///
/// Returns a mock URL plus a fake [VeloraUploadResult.mediaId] so you can
/// exercise the full pick → upload → submit flow without a real backend.
///
/// Supply a production adapter when wiring the app's upload endpoint.
class VeloraMockUploadAdapter implements VeloraUploadAdapter {
  final int totalDelayMs;

  const VeloraMockUploadAdapter({this.totalDelayMs = 1500});

  @override
  Future<VeloraUploadResult> upload(
    VeloraAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    const steps = 10;
    final stepDelay = Duration(milliseconds: totalDelayMs ~/ steps);
    for (var i = 1; i <= steps; i++) {
      await Future<void>.delayed(stepDelay);
      onProgress?.call(i / steps);
    }
    return VeloraUploadResult(
      url:
          'https://mock.velora.dev/uploads/${attachment.id}/${attachment.name}',
      mediaId: _fakeId(),
      mediaUuid: attachment.id,
    );
  }

  static int _counter = 1000;
  static String _fakeId() => (++_counter).toString();
}
