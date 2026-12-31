import 'package:nimvello_media/nimvello_media.dart';

/// Stands in for an upload endpoint, like the demo's mock data sources.
///
/// A real app passes its own [UploadAdapter], such as [LaravelMediaAdapter].
class DemoUploadAdapter implements UploadAdapter {
  const DemoUploadAdapter();

  @override
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    for (var step = 1; step <= 10; step++) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
      onProgress?.call(step / 10);
    }
    return UploadResult(
      url: 'https://demo.invalid/uploads/${attachment.id}/${attachment.name}',
    );
  }
}
