import 'package:nimvello_storage/nimvello_storage.dart';

import 'session_stores.dart';

/// The record store of this platform: the preferences, on the web.
SessionRecordStore platformRecordStore(NimvelloStorage storage) =>
    PreferenceSessionRecordStore(storage);
