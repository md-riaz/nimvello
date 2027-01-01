import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:nimvello_storage/nimvello_storage.dart';

import 'outbox_entry.dart';
import 'outbox_table.dart';
import 'uuid.dart';

/// Moves the queue of an earlier version, which was one value in the
/// preferences, into the outbox. Running it again adds nothing.
///
/// A write that names no owner goes to [storedData]'s user, and is a guest's
/// without stored data. With data whose user can't be told it is dropped: it
/// was never sent, and it must not be sent as somebody else's.
Future<void> moveLegacyQueue(
  NimvelloStorage storage,
  OutboxTable table, {
  required ({String? userId})? storedData,
}) async {
  const key = 'velora.offline.queue';
  Map<String, dynamic>? json;
  try {
    json = storage.getJson(key);
  } on StorageException catch (error) {
    // It stays, so that a later start can try again.
    debugPrint('nimvello_offline could not read the stored queue: $error');
    return;
  }
  final items = json?['items'];
  if (items is! List) return;

  await table.db.transaction(() async {
    // The earlier queue kept writes apart that shared a key, for example one
    // that the app set itself. The suffix is the same in every run.
    final ids = <String>{};
    for (final item in items.whereType<Map>()) {
      final path = item['path']?.toString() ?? '';
      if (path.isEmpty) continue;
      var owner = item['userId']?.toString();
      // No entry, or an empty one, for a user whose id wasn't known.
      if (!item.containsKey('userId') || owner == '') {
        if (storedData != null && storedData.userId == null) {
          debugPrint(
            'nimvello_offline dropped a queued write to $path: its user '
            "can't be told.",
          );
          continue;
        }
        owner = storedData?.userId;
      }
      var method = item['method']?.toString().toUpperCase();
      if (!const {'PUT', 'PATCH', 'DELETE'}.contains(method)) method = 'POST';
      final wanted =
          (item['idempotencyKey'] ?? item['id'])?.toString() ?? uuid();
      var id = wanted;
      for (var n = 2; !ids.add(id); n++) {
        id = '$wanted-$n';
      }
      await table.insert(
        id: id,
        owner: owner,
        op: OutboxOp(method!, path, userScoped: item['userScoped'] != false),
        body: item['data'] == null ? null : jsonEncode(item['data']),
        createdAt:
            DateTime.tryParse(item['createdAt']?.toString() ?? '') ??
            DateTime.now(),
      );
    }
  });
  await storage.remove(key);
}
