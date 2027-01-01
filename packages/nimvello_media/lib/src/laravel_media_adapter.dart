import 'package:dio/dio.dart';
import 'package:get/get.dart' show Get, Inst;
import 'package:nimvello_http/nimvello_http.dart';

import 'attachment.dart';
import 'media_exceptions.dart';
import 'upload_adapter.dart';

/// Ready-to-use adapter for [Spatie Laravel Media Library](https://spatie.be/docs/laravel-medialibrary).
///
/// Uploads via multipart `POST` and maps the standard Laravel Media Library
/// JSON response — `id`, `uuid`, `original_url` — into [UploadResult].
///
/// The record is the response body when that has a URL, else what it holds under
/// `data` (with [api], under the client's `dataKey`). It is preserved in
/// [UploadResult.meta] for accessing custom properties, conversions, or
/// responsive images.
///
/// ## Setup
///
/// 1. Register a route in `routes/api.php` (or reuse the default media endpoint):
/// ```php
/// Route::post('/media', [MediaController::class, 'store'])->middleware('auth:sanctum');
/// ```
///
/// 2. Wire the adapter in your controller:
/// ```dart
/// class PostController extends NimvelloController with AttachmentsMixin {
///   @override
///   UploadAdapter get uploadAdapter => LaravelMediaAdapter();
///
///   Future<void> submit() async {
///     await uploadAll();
///     // Associate with the model on the server using the server-assigned IDs:
///     await Nimvello.api.post('/posts', data: {
///       'title': title.value,
///       'media_ids': mediaIds,   // e.g. ['42', '43']
///     });
///     attachments.clear();
///   }
/// }
/// ```
///
/// ## Another client
///
/// By default the adapter uploads through the app's [ApiClient], the one
/// `Nimvello.api` returns, which is authenticated and error-normalized. Pass
/// [api] to use another one, which an app without `Nimvello.boot` has to. Pass your own
/// [Dio] only if you need a separate HTTP client that bypasses both. A failed
/// request is an `ApiException` with it too:
/// ```dart
/// LaravelMediaAdapter(dio: myCustomDio, endpoint: '/api/v2/media')
/// ```
class LaravelMediaAdapter implements UploadAdapter {
  final String endpoint;
  final Dio? _customDio;

  final ApiClient? _api;

  LaravelMediaAdapter({this.endpoint = '/api/media', Dio? dio, this._api})
    : _customDio = dio;

  @override
  Future<UploadResult> upload(
    MediaAttachment attachment, {
    void Function(double progress)? onProgress,
  }) async {
    final localPath = attachment.localPath;
    final bytes = attachment.bytes;
    if (bytes == null && (localPath == null || localPath.isEmpty)) {
      throw ArgumentError.value(
        attachment.id,
        'attachment',
        'Cannot upload an attachment without a local path or bytes '
            '(already remote?).',
      );
    }

    void reportProgress(int sent, int total) {
      if (total > 0) onProgress?.call(sent / total);
    }

    final customDio = _customDio;
    if (customDio != null) {
      // Advanced escape hatch: a fully separate client, bypassing the service.
      final contentType = attachment.mimeType != null
          ? DioMediaType.parse(attachment.mimeType!)
          : null;
      final form = FormData.fromMap({
        'file': bytes != null
            ? MultipartFile.fromBytes(
                bytes,
                filename: attachment.name,
                contentType: contentType,
              )
            : await MultipartFile.fromFile(
                localPath!,
                filename: attachment.name,
                contentType: contentType,
              ),
      });
      final Response<Object?> response;
      try {
        response = await customDio.post<Object?>(
          endpoint,
          data: form,
          onSendProgress: reportProgress,
        );
      } on DioException catch (error, stackTrace) {
        // A `DioException` says nothing of its failure; the client's type does.
        Error.throwWithStackTrace(ApiException.fromDio(error), stackTrace);
      }
      final body = response.data;
      return _result(body, body is Map ? body['data'] : null);
    }

    final response = await (_api ?? Get.find<ApiClient>()).upload<Object?>(
      endpoint,
      filePath: bytes == null ? localPath : null,
      bytes: bytes,
      filename: attachment.name,
      contentType: attachment.mimeType,
      onSendProgress: reportProgress,
      parser: (value) => value,
    );
    // Read here: the client turns what a parser throws into an ApiException.
    return _result(response.body, response.data);
  }

  /// Reads the record from [body], or from [enveloped], what it holds under
  /// `data`, when [body] has no URL.
  static UploadResult _result(Object? body, Object? enveloped) {
    for (final candidate in [body, enveloped]) {
      if (candidate is! Map) continue;
      final record = Map<String, dynamic>.from(candidate);
      for (final key in const ['original_url', 'url', 'path']) {
        final url = record[key];
        if (url is! String || url.isEmpty) continue;
        return UploadResult(
          url: url,
          mediaId: record['id']?.toString(),
          mediaUuid: record['uuid']?.toString(),
          meta: record,
        );
      }
    }
    throw MediaUploadException(
      'LaravelMediaAdapter: upload response contained no usable URL. '
      'Expected one of: original_url, url, path. '
      'Response: ${body ?? enveloped}',
    );
  }
}
