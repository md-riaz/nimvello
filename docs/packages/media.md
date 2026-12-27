# nimvello_media

`nimvello_media` provides file and image pickers, attachment models, reactive
attachment state, and upload contracts. Use the package on its own in a Flutter
app, or continue importing `package:nimvello/nimvello.dart` to use it through the
Nimvello umbrella.

## Standalone use

Add `nimvello_media` as a Git or path dependency. Create a picker service where
you wire the feature and pass it to the code that presents the picker.

```dart
import 'package:nimvello_media/nimvello_media.dart';

final media = MediaService();
final document = await media.pickFile(allowedExtensions: ['pdf']);
final photo = await media.pickImage(source: ImageSource.camera);
```

Single-item picks return `null` when cancelled. Multiple-item picks return an
empty list. By default, platform failures have the same results. Set
`rethrowErrors: true` to handle platform errors in your app.

On the web a picked file has no readable path, so its content is in
`MediaAttachment.bytes` and `localPath` is `null`. A custom `UploadAdapter`
should handle both, for example with `Nimvello.api.upload(bytes: ...)` or
`filePath:`. A file picked on another platform without a local path is read
into `bytes` too. Build one yourself with `MediaAttachment.memory`.

## Attachments and uploads

Use `AttachmentsMixin` in your controller to track attachment status,
progress, retry, and removal. Implement `presentAttachmentPicker` to open
your app's picker UI. Override `uploadAdapter` with your
`UploadAdapter`. The default `MockUploadAdapter` is useful for
development and returns a synthetic URL and ID.

`uploadAll()` completes when every upload has finished, including ones started
earlier by `uploadAttachment` or `retryAttachment`.

Umbrella apps can use `Nimvello.media` after `Nimvello.boot()` and use
`LaravelMediaAdapter` for a multipart endpoint that returns a Laravel Media
Library response. The record is the response body when that has a URL, else what
it holds under `data`. The Laravel adapter lives in the umbrella because its
default upload path uses `Nimvello.api`. Picker sheets, attachment rows,
and previews belong to the app.
