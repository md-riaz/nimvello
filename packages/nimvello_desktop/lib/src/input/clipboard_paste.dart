import 'dart:typed_data';

/// One typed payload captured from the system clipboard.
final class ClipboardEntry {
  ClipboardEntry({
    this.formatId,
    this.formatName,
    required Uint8List bytes,
  }) : bytes = Uint8List.fromList(bytes);

  /// Platform clipboard format id (e.g. Win32 `CF_*` / registered format id).
  final int? formatId;

  /// Platform clipboard format / UTI name (e.g. `public.utf8-plain-text`).
  final String? formatName;

  /// Raw payload bytes for this format.
  final Uint8List bytes;

  @override
  bool operator ==(Object other) {
    if (other is! ClipboardEntry) return false;
    if (other.formatId != formatId ||
        other.formatName != formatName ||
        other.bytes.length != bytes.length) {
      return false;
    }
    for (var i = 0; i < bytes.length; i++) {
      if (other.bytes[i] != bytes[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode => Object.hash(formatId, formatName, Object.hashAll(bytes));
}

/// Snapshot of system clipboard contents captured before a temporary write.
final class ClipboardSnapshot {
  ClipboardSnapshot({
    this.plainText,
    List<ClipboardEntry> entries = const [],
    this.sequenceNumber,
  }) : entries = List.unmodifiable(entries);

  /// Plain Unicode text present in the clipboard when captured, if any.
  final String? plainText;

  /// Raw format entries captured for lossless restore across non-text formats.
  final List<ClipboardEntry> entries;

  /// Platform clipboard change counter / sequence number at capture time.
  final int? sequenceNumber;

  /// Whether no text or format entries were present in the snapshot.
  bool get isEmpty => plainText == null && entries.isEmpty;

  @override
  bool operator ==(Object other) {
    if (other is! ClipboardSnapshot) return false;
    if (other.plainText != plainText ||
        other.sequenceNumber != sequenceNumber ||
        other.entries.length != entries.length) {
      return false;
    }
    for (var i = 0; i < entries.length; i++) {
      if (other.entries[i] != entries[i]) return false;
    }
    return true;
  }

  @override
  int get hashCode =>
      Object.hash(plainText, sequenceNumber, Object.hashAll(entries));

  @override
  String toString() =>
      'ClipboardSnapshot(plainTextLength: ${plainText?.length}, '
      'entries: ${entries.length}, sequenceNumber: $sequenceNumber)';
}

/// System clipboard access with snapshot/restore for non-destructive paste.
abstract interface class ClipboardPastePort {
  /// Reads plain Unicode text from the clipboard, or `null` if unavailable.
  Future<String?> readText();

  /// Replaces the clipboard contents with plain Unicode [text] and returns
  /// the resulting clipboard sequence number when supported.
  Future<int?> writeText(String text);

  /// Captures current clipboard contents so they can be restored later.
  Future<ClipboardSnapshot> snapshot();

  /// Restores a previously captured [snapshot].
  ///
  /// When [expectedSequenceNumber] is provided, implementations skip restoring
  /// and return `false` if another application modified the clipboard after the
  /// temporary write that produced [expectedSequenceNumber].
  Future<bool> restore(
    ClipboardSnapshot snapshot, {
    int? expectedSequenceNumber,
  });
}
