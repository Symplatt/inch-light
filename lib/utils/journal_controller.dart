import 'package:flutter/services.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;
import 'package:flutter_quill/quill_delta.dart';

import '../models/journal_entry.dart';
import '../models/journal_table.dart';
import 'journal_markdown.dart';
import 'journal_markdown_import.dart';

/// Select a table on the first backspace and delete it on the next one. Keeping
/// this in the controller covers both IME replacements and hardware backspace.
class JournalController extends quill.QuillController {
  JournalController({
    required super.document,
    required super.selection,
    super.config,
  }) {
    _ensureTableTail();
    addListener(_ensureTableTail);
    onReplaceText = _replace;
    onDelete = (position, forward) {
      if (!forward && handleDividerBackspace()) return;
      if (!forward && handleListBackspace()) return;
      if (!forward && clearLeadingEmptyLines()) return;
      if (!forward && position > 0) {
        replaceText(
          position - 1,
          1,
          '',
          TextSelection.collapsed(offset: position - 1),
        );
      }
    };
  }

  // The table's own newline cannot host a caret below the embed. Normalize
  // before the editor captures its undo snapshot, including on paste or load.
  void _ensureTableTail() {
    final last = document.root.last;
    if (last is! quill.Line || !last.hasEmbed) return;
    final embed = last.toDelta().first.data;
    if (embed is! Map || !embed.containsKey('table')) return;
    document.compose(
      Delta()
        ..retain(document.length - 1)
        ..insert('\n'),
      quill.ChangeSource.local,
    );
  }

  static String? _copiedMarkdown;
  static Delta? _copiedDocument;
  String? Function(String)? preparePaste;
  bool _preparingPaste = false;

  @override
  bool clipboardSelection(bool copy) {
    if (selection.isCollapsed || (!copy && readOnly)) return false;
    final range = selection;
    final delta = document.toDelta().slice(range.start, range.end);
    final last = delta.last.data;
    if (last is! String || !last.endsWith('\n')) {
      final line = document.queryChild(range.end - 1).node;
      delta.insert(
        '\n',
        line?.style.attributes.map((k, v) => MapEntry(k, v.value)),
      );
    }
    final formatted = delta.toList().any(
      (op) => op.data is! String || (op.attributes?.isNotEmpty ?? false),
    );
    final text = formatted
        ? journalToMarkdown(
            JournalEntry(
              id: '',
              title: '',
              document: delta.toJson(),
              createdAt: DateTime(1970),
              updatedAt: DateTime(1970),
            ),
          )
        : document.getPlainText(range.start, range.end - range.start);
    copiedImageUrl = null;
    _copiedMarkdown = formatted ? text : null;
    _copiedDocument = formatted ? delta : null;
    Clipboard.setData(ClipboardData(text: text));
    if (!copy) {
      replaceText(
        range.start,
        range.end - range.start,
        '',
        TextSelection.collapsed(offset: range.start),
      );
    }
    return true;
  }

  /// Remove one continuous inline effect only when the caret lies inside it.
  bool clearInlineAtCaret(quill.Attribute attribute) {
    if (!selection.isCollapsed) return false;
    final position = selection.baseOffset;
    final active = <bool>[];
    for (final op in document.toDelta().toJson()) {
      final attrs = op['attributes'] as Map?;
      final match = attribute.key == 'background'
          ? (attrs?['background'] != null)
          : (attrs?[attribute.key] == attribute.value);
      final data = op['insert'];
      if (data is String) {
        for (var i = 0; i < data.length; i++) {
          active.add(match && data[i] != '\n');
        }
      } else {
        active.add(false);
      }
    }
    final before =
        position > 0 && position <= active.length && active[position - 1];
    final after = position >= 0 && position < active.length && active[position];
    if (attribute == quill.Attribute.inlineCode && before != after) {
      formatSelection(quill.Attribute.clone(attribute, null));
      return true;
    }
    if (!before || !after) return false;
    var start = position - 1;
    var end = position + 1;
    while (start > 0 && active[start - 1]) {
      start--;
    }
    while (end < active.length && active[end]) {
      end++;
    }
    formatText(start, end - start, quill.Attribute.clone(attribute, null));
    formatSelection(quill.Attribute.clone(attribute, null));
    return true;
  }

  int? pendingTable;
  bool _deleting = false;

  void clearHeadingEmphasis() {
    final first = document.queryChild(selection.start).node;
    final last = document
        .queryChild(selection.isCollapsed ? selection.end : selection.end - 1)
        .node;
    if (first is! quill.Line || last is! quill.Line) return;
    final start = first.documentOffset;
    final length = last.documentOffset + last.length - start;
    for (final attribute in [quill.Attribute.bold, quill.Attribute.italic]) {
      final cleared = quill.Attribute.clone(attribute, null);
      formatText(start, length, cleared);
      // Also clear pending typing styles at a collapsed caret.
      formatSelection(cleared);
    }
  }

  /// Quill splits a quote into blocks when list styles change. Treat adjacent
  /// quoted paragraphs as one quote, independent of those internal blocks.
  void toggleQuote() {
    final line = document.queryChild(selection.start).node;
    if (!selection.isCollapsed ||
        line is! quill.Line ||
        line.toDelta().last.attributes?['blockquote'] != true) {
      final active =
          getSelectionStyle().attributes['blockquote']?.value == true;
      formatSelection(
        quill.Attribute.clone(quill.Attribute.blockQuote, active ? null : true),
      );
      return;
    }
    var start = line.documentOffset;
    var end = start + line.length;
    while (start > 0) {
      final previous = document.queryChild(start - 1).node;
      if (previous is! quill.Line ||
          previous.toDelta().last.attributes?['blockquote'] != true) {
        break;
      }
      start = previous.documentOffset;
    }
    while (end < document.length) {
      final next = document.queryChild(end).node;
      if (next is! quill.Line ||
          next.toDelta().last.attributes?['blockquote'] != true) {
        break;
      }
      end += next.length;
    }
    final cleared = quill.Attribute.clone(quill.Attribute.blockQuote, null);
    // Clearing the entire block must also clear the caret's pending style,
    // otherwise a quote enabled at this caret can survive in the toolbar.
    toggledStyle = toggledStyle.put(cleared);
    formatText(start, end - start, cleared);
  }

  void formatList(quill.Attribute attribute) {
    final line = document.queryChild(selection.start).node;
    final current = line?.style.attributes[quill.Attribute.list.key]?.value;
    final checklist = current == 'checked' || current == 'unchecked';
    final same =
        current == attribute.value ||
        (checklist && attribute == quill.Attribute.unchecked);
    final next = same ? quill.Attribute.clone(attribute, null) : attribute;
    if (!selection.isCollapsed || current == null || line is! quill.Line) {
      formatSelection(next);
      return;
    }
    // A collapsed caret changes only its paragraph. Plain paragraphs split
    // ordered lists naturally, so each remaining segment restarts at one.
    formatText(line.documentOffset, line.length - 1, next);
  }

  void insertDivider() {
    final range = selection;
    final plain = document.toPlainText();
    final start = range.start.clamp(0, document.length - 1);
    final end = range.end.clamp(start, document.length - 1);
    final line = document.queryChild(start).node;
    final attributes = line is quill.Line
        ? line.toDelta().last.attributes
        : null;
    final leadingBreak = start > 0 && plain[start - 1] != '\n';
    // Reuse an existing paragraph break, but keep the final editable line.
    final consumeBreak = plain[end] == '\n' && end < plain.length - 1;
    final delta = Delta()
      ..retain(start)
      ..delete(end - start + (consumeBreak ? 1 : 0));
    if (leadingBreak) delta.insert('\n', attributes);
    delta
      ..insert({'divider': 'hr'})
      ..insert('\n');
    document.compose(delta, quill.ChangeSource.local);
    updateSelection(
      TextSelection.collapsed(offset: start + (leadingBreak ? 1 : 0) + 2),
      quill.ChangeSource.local,
    );
  }

  bool handleDividerBackspace() {
    if (_deleting || !selection.isCollapsed || selection.start < 2) {
      return false;
    }
    final start = selection.start;
    final previous = document.toDelta().slice(start - 2, start).toList();
    if (previous.length != 2 ||
        previous.first.data is! Map ||
        !(previous.first.data as Map).containsKey('divider') ||
        previous.last.data != '\n') {
      return false;
    }
    document.compose(
      Delta()
        ..retain(start - 2)
        ..delete(2),
      quill.ChangeSource.local,
    );
    updateSelection(
      TextSelection.collapsed(offset: start - 2),
      quill.ChangeSource.local,
    );
    return true;
  }

  /// Unlist the first item at its start; remove only interior blank items.
  /// Raw deltas prevent Quill's paragraph merge from copying list attributes.
  bool handleListBackspace() {
    if (_deleting || !selection.isCollapsed || selection.baseOffset < 0) {
      return false;
    }
    final line = document.queryChild(selection.baseOffset).node;
    if (line is! quill.Line) {
      return false;
    }
    String? kind(quill.Node? node) {
      if (node is! quill.Line) return null;
      final value = node.toDelta().last.attributes?['list'];
      if (value == 'checked' || value == 'unchecked') return 'check';
      return value == 'ordered' || value == 'bullet' ? value as String : null;
    }

    final type = kind(line);
    if (type == null) return false;
    final start = line.documentOffset;
    final previous = start > 0 ? document.queryChild(start - 1).node : null;
    // Backspace at the second list should remove a separating blank
    // paragraph before applying the usual first-item unlist behavior.
    if (type == 'ordered' &&
        selection.baseOffset == start &&
        previous is quill.Line &&
        previous.length == 1 &&
        kind(previous) == null) {
      var before = previous.documentOffset;
      while (before > 0) {
        final candidate = document.queryChild(before - 1).node;
        if (candidate is! quill.Line) break;
        if (kind(candidate) == 'ordered') {
          _deleteGap(start - 1, 1);
          return true;
        }
        if (candidate.length != 1 || kind(candidate) != null) break;
        before = candidate.documentOffset;
      }
    }
    final blank = line.toPlainText().trim().isEmpty;
    if (!blank && (selection.baseOffset != start || kind(previous) == type)) {
      return false;
    }
    final nextAt = start + line.length;
    final next = nextAt < document.length
        ? document.queryChild(nextAt).node
        : null;
    final middle = kind(previous) == type && kind(next) == type;
    _deleting = true;
    pendingTable = null;
    try {
      final delta = Delta()..retain(start);
      if (blank && middle) {
        delta.delete(line.length);
      } else {
        if (blank) {
          delta.delete(line.length - 1);
        } else {
          delta.retain(line.length - 1);
        }
        delta.retain(1, {
          'list': null,
          'indent': null,
          if (line.toDelta().last.attributes?['blockquote'] == true)
            'blockquote': true,
        });
      }
      compose(
        delta,
        TextSelection.collapsed(offset: start),
        quill.ChangeSource.local,
      );
    } finally {
      _deleting = false;
    }
    return true;
  }

  /// Insert on a clean paragraph without splitting or replacing existing prose.
  /// Compose once so whitespace cleanup and insertion share one undo step.
  void insertTable(JournalTableData table, TextSelection caret) {
    final plain = document.toPlainText();
    final offset = caret.start.clamp(0, plain.length - 1);
    final start = offset == 0 ? 0 : plain.lastIndexOf('\n', offset - 1) + 1;
    final end = plain.indexOf('\n', offset);
    final blank = plain.substring(start, end).trim().isEmpty;
    final last = end == plain.length - 1;
    final at = blank ? start : (last ? end : end + 1);
    final delta = Delta()..retain(at);
    // Quill requires the terminal newline to survive; insert before it.
    if (!blank && last) delta.insert('\n');
    if (blank) delta.delete(end - start + (last ? 0 : 1));
    delta
      ..insert({'table': table.encode()})
      ..insert('\n');
    if (blank && last) {
      final attributes = document.queryChild(end).node!.style.attributes;
      delta.retain(1, {for (final key in attributes.keys) key: null});
    }
    pendingTable = null;
    compose(
      delta,
      TextSelection.collapsed(offset: at + 2 + (!blank && last ? 1 : 0)),
      quill.ChangeSource.local,
    );
  }

  bool handleTableBackspace() {
    var offset = 0;
    for (final op in document.toDelta().toJson()) {
      final insert = op['insert'];
      if (insert is Map && insert['table'] is String) {
        if (pendingTable == offset && !selection.isCollapsed) {
          return deleteTable(JournalTableData.decode(insert['table']).id);
        }
        if (selection.isCollapsed &&
            selection.baseOffset >= offset &&
            selection.baseOffset <= offset + 2) {
          pendingTable = offset;
          updateSelection(
            TextSelection(baseOffset: offset, extentOffset: offset + 1),
            quill.ChangeSource.local,
          );
          return true;
        }
      }
      offset += insert is String ? insert.length : 1;
    }
    return false;
  }

  /// Insert a plain paragraph before the existing embed, preserving its data
  /// and attributes and allowing the entire move to be undone in one step.
  bool moveTableDown(String id) {
    var offset = 0;
    for (final op in document.toDelta().toJson()) {
      final insert = op['insert'];
      if (insert is Map &&
          insert['table'] is String &&
          JournalTableData.decode(insert['table']).id == id) {
        pendingTable = null;
        compose(
          Delta()
            ..retain(offset)
            ..insert('\n'),
          TextSelection.collapsed(offset: offset),
          quill.ChangeSource.local,
        );
        return true;
      }
      offset += insert is String ? insert.length : 1;
    }
    return false;
  }

  bool deleteTable(String id) {
    var offset = 0;
    for (final op in document.toDelta().toJson()) {
      final insert = op['insert'];
      if (insert is Map &&
          insert['table'] is String &&
          JournalTableData.decode(insert['table']).id == id) {
        final length = document.length - offset > 2 ? 2 : 1;
        pendingTable = null;
        compose(
          Delta()
            ..retain(offset)
            ..delete(length),
          TextSelection.collapsed(offset: offset),
          quill.ChangeSource.local,
        );
        return true;
      }
      offset += insert is String ? insert.length : 1;
    }
    return false;
  }

  /// Only collapse leading blank paragraphs when the caret is inside them.
  /// Delete a document range so the first nonempty line retains its attributes.
  bool clearLeadingEmptyLines() {
    if (_deleting || !selection.isCollapsed) return false;
    final plain = document.toPlainText();
    final match = RegExp(r'^(?:[ \t]*\n)+').firstMatch(plain);
    if (match == null ||
        match.end >= plain.length ||
        selection.baseOffset < 0 ||
        selection.baseOffset >= match.end) {
      return false;
    }
    pendingTable = null;
    _deleting = true;
    try {
      // A raw deletion avoids Quill's ordinary paragraph-merge rule, which
      // would copy the empty first paragraph's style onto the surviving line.
      compose(
        Delta()..delete(match.end),
        const TextSelection.collapsed(offset: 0),
        quill.ChangeSource.local,
      );
    } finally {
      _deleting = false;
    }
    return true;
  }

  bool get onEmbedLine {
    if (!selection.isCollapsed) return true;
    final line = document.queryChild(selection.baseOffset).node;
    return line is quill.Line && line.hasEmbed;
  }

  void _deleteGap(int index, int length) {
    pendingTable = null;
    document.compose(
      Delta()
        ..retain(index)
        ..delete(length),
      quill.ChangeSource.local,
    );
    updateSelection(
      TextSelection.collapsed(offset: index),
      quill.ChangeSource.local,
    );
  }

  bool _replace(int index, int length, Object? data) {
    if (!_deleting &&
        data is String &&
        data == _copiedMarkdown &&
        _copiedDocument != null) {
      final copied = _copiedDocument!;
      replaceText(
        index,
        length,
        copied,
        TextSelection.collapsed(offset: index),
      );
      return false;
    }
    if (!_preparingPaste && !_deleting && data is String && data.length > 1) {
      final next = preparePaste?.call(data);
      if (next != null) {
        _preparingPaste = true;
        try {
          replaceText(
            index,
            length,
            next,
            TextSelection.collapsed(offset: index + next.length),
          );
        } finally {
          _preparingPaste = false;
        }
        return false;
      }
    }
    if (!_deleting && data is String && data.length > 1) {
      final style = document.collectStyle(index, 0).attributes;
      if (style['code']?.value != true && style['code-block']?.value != true) {
        final parsed = journalMarkdownInsertion(data);
        if (parsed != null) {
          final plain = document.toPlainText();
          final insertion = Delta();
          if (parsed.blocks && index > 0 && plain[index - 1] != '\n') {
            insertion.insert('\n');
          }
          for (final op in parsed.delta.toList()) {
            insertion.push(op);
          }
          final end = index + length;
          var removed = length;
          // Reuse a blank target paragraph's newline instead of adding an
          // empty paragraph after every complete pasted block.
          if (parsed.blocks && end < plain.length && plain[end] == '\n') {
            removed++;
          }
          final change = Delta()
            ..retain(index)
            ..delete(removed);
          for (final op in insertion.toList()) {
            change.push(op);
          }
          pendingTable = null;
          final insertedLength = insertion.toList().fold<int>(
            0,
            (n, op) => n + (op.length ?? 0),
          );
          final caret = (index + insertedLength).clamp(
            0,
            document.length - removed + insertedLength - 1,
          );
          // Quill.compose transforms the old selection and ignores its supplied
          // selection; set the post-conversion caret before notifying listeners.
          document.compose(change, quill.ChangeSource.local);
          updateSelection(
            TextSelection.collapsed(offset: caret),
            quill.ChangeSource.local,
          );
          return false;
        }
      }
    }
    if (_deleting) return true;
    if (data == '' &&
        length == 1 &&
        index == selection.start - 1 &&
        handleDividerBackspace()) {
      return false;
    }
    if (data == '' &&
        length > 0 &&
        selection.isCollapsed &&
        index < selection.baseOffset &&
        handleListBackspace()) {
      return false;
    }
    if (data == '' &&
        length > 0 &&
        selection.isCollapsed &&
        index < selection.baseOffset &&
        clearLeadingEmptyLines()) {
      return false;
    }
    if (data != '' || length <= 0) {
      pendingTable = null;
      return true;
    }
    if (pendingTable != null &&
        selection.start == pendingTable &&
        !selection.isCollapsed) {
      handleTableBackspace();
      return false;
    }
    // Delete whole intervening paragraphs without copying their style
    // onto the first surviving item of the second list.
    if (index > 0 && index + length < document.length) {
      final right = document.queryChild(index + length).node;
      if (right is quill.Line &&
          right.documentOffset == index + length &&
          right.toDelta().last.attributes?['list'] == 'ordered') {
        final left = document.queryChild(index - 1).node;
        if (left is quill.Line &&
            left.toDelta().last.attributes?['list'] == 'ordered') {
          final gap = left.documentOffset + left.length;
          if (gap >= index && gap <= index + 1 && gap < index + length) {
            _deleteGap(gap, index + length - gap);
            return false;
          }
        }
      }
    }
    if (!selection.isCollapsed || length > 1) return true;
    var at = 0;
    for (final op in document.toDelta().toJson()) {
      final insert = op['insert'];
      if (insert is Map &&
          insert.containsKey('table') &&
          (index == at || index == at + 1) &&
          selection.baseOffset <= at + 2) {
        pendingTable = at;
        updateSelection(
          TextSelection(baseOffset: at, extentOffset: at + 1),
          quill.ChangeSource.local,
        );
        return false;
      }
      at += insert is String ? insert.length : 1;
    }
    pendingTable = null;
    return true;
  }

  @override
  void formatText(
    int index,
    int len,
    quill.Attribute? attribute, {
    bool shouldNotifyListeners = true,
  }) {
    // Enforce heading/code exclusion for toolbar and Markdown shortcuts alike.
    if (attribute?.key == 'code' && attribute?.value != null) {
      var offset = index;
      final end = index + len;
      do {
        final line = document.queryChild(offset).node;
        if (line is! quill.Line) break;
        final next = line.documentOffset + line.length;
        if (line.style.attributes['header'] == null) {
          super.formatText(
            offset,
            len == 0 ? 0 : (next < end ? next : end) - offset,
            attribute,
            // ignore: experimental_member_use
            shouldNotifyListeners: false,
          );
        }
        offset = next;
      } while (offset < end);
      if (shouldNotifyListeners) notifyListeners();
      return;
    }
    if (attribute?.key == 'header' && attribute?.value != null) {
      final first = document.queryChild(index).node;
      final last = document.queryChild(len == 0 ? index : index + len - 1).node;
      if (first is quill.Line && last is quill.Line) {
        super.formatText(
          first.documentOffset,
          last.documentOffset + last.length - first.documentOffset,
          quill.Attribute.clone(quill.Attribute.inlineCode, null),
          // ignore: experimental_member_use
          shouldNotifyListeners: false,
        );
        toggledStyle = toggledStyle.put(
          quill.Attribute.clone(quill.Attribute.inlineCode, null),
        );
      }
    }
    if (attribute != null &&
        (attribute.key == 'list' || attribute.key == 'blockquote') &&
        _formatMixedBlocks(index, len, attribute)) {
      if (shouldNotifyListeners) notifyListeners();
      return;
    }
    super.formatText(
      index,
      len,
      attribute,
      // Quill 11.6 passes false for batched edits; this override must forward it.
      // ignore: experimental_member_use
      shouldNotifyListeners: shouldNotifyListeners,
    );
  }

  bool _formatMixedBlocks(int index, int len, quill.Attribute attribute) {
    final other = attribute.key == 'list' ? 'blockquote' : 'list';
    final lines = <({int at, Map<String, dynamic> attributes})>[];
    var start = 0;
    var offset = 0;
    for (final op in document.toDelta().toJson()) {
      final insert = op['insert'];
      if (insert is! String) {
        offset++;
        continue;
      }
      for (var i = 0; i < insert.length; i++) {
        if (insert[i] == '\n') {
          final at = offset + i;
          if (at >= index &&
              (start < index + len || len == 0 && start <= index)) {
            lines.add((
              at: at,
              attributes: Map<String, dynamic>.from(op['attributes'] ?? {}),
            ));
          }
          start = at + 1;
        }
      }
      offset += insert.length;
    }
    if (!lines.any((line) => line.attributes[other] != null)) {
      return false;
    }
    final delta = Delta();
    var at = 0;
    for (final line in lines) {
      delta
        ..retain(line.at - at)
        ..retain(1, {
          attribute.key: attribute.value,
          if (line.attributes[other] != null) other: line.attributes[other],
          if (attribute.value != null) 'header': null,
          if (attribute.value != null) 'code-block': null,
        });
      at = line.at + 1;
    }
    document.compose(delta, quill.ChangeSource.local);
    return true;
  }

  @override
  void updateSelection(TextSelection textSelection, quill.ChangeSource source) {
    if (pendingTable != null &&
        (textSelection.start != pendingTable || textSelection.isCollapsed)) {
      pendingTable = null;
    }
    super.updateSelection(textSelection, source);
  }
}
