import 'package:flutter/foundation.dart';
import 'package:nimvello_storage/nimvello_storage.dart';
import 'package:path_provider/path_provider.dart';

import 'file_session_record_store.dart';
import 'session_stores.dart';

/// The record store of this platform. Only [StorageService] on Linux and
/// Windows needs a file: its preferences are rewritten in place there. Another
/// storage, such as `FakeStorage`, keeps the record itself.
SessionRecordStore platformRecordStore(NimvelloStorage storage) =>
    storage is StorageService &&
        (defaultTargetPlatform == TargetPlatform.linux ||
            defaultTargetPlatform == TargetPlatform.windows)
    ? const FileSessionRecordStore(getApplicationSupportDirectory)
    : PreferenceSessionRecordStore(storage);
