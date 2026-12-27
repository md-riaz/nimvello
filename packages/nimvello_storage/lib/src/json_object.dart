import 'dart:convert';

import 'storage_exception.dart';

/// The JSON object stored under [key] as [value], for `getJson`.
Map<String, dynamic>? decodeJsonObject(String key, Object? value) {
  if (value == null) return null;
  Object? decoded;
  try {
    decoded = jsonDecode(value as String);
  } catch (error) {
    throw StorageException(key, error);
  }
  // setJson(key, null) stores "null".
  if (decoded == null) return null;
  if (decoded is Map<String, dynamic>) return decoded;
  throw StorageException(key, const FormatException('Not a JSON object'));
}
