import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

/// Keep cursor/focus notifications off the full-document serialization path.
/// Revision is synchronous, so an edit is visible before controller listeners
/// run; listening to the asynchronous changes stream would miss that boundary.
class JournalEditorCache {
  quill.Document? _document;
  int? _revision;
  List<dynamic>? _data;
  JournalEditorSnapshot? _captured;
  String? _snapshot;

  List<dynamic> documentData(quill.Document document) {
    if (!identical(document, _document) || document.revision != _revision) {
      _document = document;
      _revision = document.revision;
      _data = document.toDelta().toJson();
    }
    return _data!;
  }

  JournalEditorSnapshot capture({
    required quill.Document document,
    required String title,
    required bool titleBold,
    required List<String> tags,
  }) {
    final data = documentData(document);
    final previous = _captured;
    if (previous != null &&
        title == previous.title &&
        titleBold == previous.titleBold &&
        listEquals(tags, previous.tags) &&
        (identical(data, previous.document) ||
            _sameJson(data, previous.document))) {
      return previous;
    }
    _snapshot = null;
    return _captured = JournalEditorSnapshot(
      title: title,
      document: data,
      tags: List<String>.unmodifiable(tags),
      titleBold: titleBold,
    );
  }

  // Retain the serialized API for export and existing callers. Interactive
  // history holds immutable snapshots without encoding every keystroke.
  String snapshot({
    required quill.Document document,
    required String title,
    required bool titleBold,
    required List<String> tags,
  }) {
    final value = capture(
      document: document,
      title: title,
      titleBold: titleBold,
      tags: tags,
    );
    return _snapshot ??= jsonEncode({
      'title': value.title,
      'document': value.document,
      'tags': value.tags,
      'titleBold': value.titleBold,
    });
  }
}

class JournalEditorSnapshot {
  const JournalEditorSnapshot({
    required this.title,
    required this.document,
    required this.tags,
    required this.titleBold,
  });
  final String title;
  final List<dynamic> document;
  final List<String> tags;
  final bool titleBold;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is JournalEditorSnapshot &&
          title == other.title &&
          titleBold == other.titleBold &&
          listEquals(tags, other.tags) &&
          _sameJson(document, other.document);

  @override
  int get hashCode => Object.hash(title, titleBold, Object.hashAll(tags));
}

// Delta JSON can contain nested embed/attribute maps; shallow Map equality
// would create spurious undo steps after document restoration or no-op formats.
bool _sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    return a.keys.every(
      (key) => b.containsKey(key) && _sameJson(a[key], b[key]),
    );
  }
  return a == b;
}
