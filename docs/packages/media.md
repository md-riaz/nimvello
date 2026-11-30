# velora_media

`velora_media` provides file and image pickers, attachment models, reactive
attachment state, and upload contracts. Use the package on its own in a Flutter
app, or continue importing `package:velora/velora.dart` to use it through the
Velora umbrella.

## Standalone use

Add `velora_media` as a Git or path dependency. Create a picker service where
you wire the feature and pass it to the code that presents the picker.

```dart
import 'package:velora_media/velora_media.dart';

final media = VeloraMediaService();
final document = await media.pickFile(allowedExtensions: ['pdf']);
final photo = await media.pickImage(source: ImageSource.camera);
```

Single-item picks return `null` when cancelled. Multiple-item picks return an
empty list. By default, platform failures have the same results. Set
`rethrowErrors: true` to handle platform errors in your app.

## Attachments and uploads

Use `VeloraAttachmentsMixin` in your controller to track attachment status,
progress, retry, and removal. Implement `presentAttachmentPicker` to open
your app's picker UI. Override `uploadAdapter` with your
`VeloraUploadAdapter`. The default `VeloraMockUploadAdapter` is useful for
development and returns a synthetic URL and ID.

Umbrella apps can use `Velora.media` after `Velora.boot()` and use
`LaravelMediaAdapter` for a multipart endpoint that returns a Laravel Media
Library response. The Laravel adapter lives in the umbrella because its
default upload path uses `VeloraApiService`. Picker sheets, attachment rows,
and previews belong to the app.
