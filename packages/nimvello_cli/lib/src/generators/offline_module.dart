/// The files of `make:module <name> --offline` that differ from those of an
/// online module.
library;

import 'templates.g.dart';

/// What the server of `make:module <name> --offline` has to do. It restates
/// `OfflineFirstRepository` and `Outbox` of `nimvello_offline`.
String offlineServerContract(String name) =>
    '''

Server contract (paths are relative to API_BASE_URL):
- GET /$name answers all of the user's records, as a list or {"data": [...]}.
  Do not paginate: the app deletes its records that the answer leaves out,
  except those with a change that still waits.
- POST /$name creates a record. The app makes its id, a UUID, and sends it in
  the body. Keep that id. PUT and DELETE /$name/{id} change and delete it.
- Every write has an Idempotency-Key header. Remember the key per user with your
  answer, and answer a repeat with it without applying the write again. While
  the first one still runs, answer 429.
- After a 408, 429, or 5xx the app tries again. A 401 follows your auth setup.
  Another 4xx, or "success": false, refuses the write: the app keeps it as
  failed and doesn't send it again. The list page marks the record as not saved
  until the user retries or discards the change.
- For a web app on another origin (CORS), allow GET, POST, PUT, DELETE and the
  headers Authorization, Content-Type, and Idempotency-Key.\nDetails: `nimvello docs offline`.''';

String offlineModel(String className) =>
    moduleOfflineModelDart.render({'className': className});

String offlineRepository(String name, String className) =>
    moduleOfflineRepositoryDart.render({'name': name, 'className': className});

String offlineIndexPage(String name, String className, String title) =>
    moduleOfflineIndexPageDart.render({
      'name': name,
      'className': className,
      'title': title,
    });

/// [libImport] is the import path of the app's `lib/`.
String offlineControllerTest(String name, String className, String libImport) =>
    moduleOfflineControllerTestDart.render({
      'name': name,
      'className': className,
      'libImport': libImport,
    });
