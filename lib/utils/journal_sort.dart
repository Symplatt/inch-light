import 'package:lpinyin/lpinyin.dart';

enum JournalSort { edited, name }

/// Compare names only when the primary order ties. Keys live for one sort.
List<T> sortedByJournalName<T>(
  Iterable<T> items,
  String Function(T) nameOf, {
  Comparator<T>? compareFirst,
}) {
  final keys = <String, JournalNameKey>{};
  JournalNameKey key(T item) {
    final name = nameOf(item);
    return keys[name] ??= JournalNameKey(name);
  }

  return items.toList()..sort((a, b) {
    final order = compareFirst?.call(a, b) ?? 0;
    return order == 0 ? key(a).compareTo(key(b)) : order;
  });
}

/// Convert once per item while sorting; keep English names ahead of Han names.
class JournalNameKey implements Comparable<JournalNameKey> {
  static final _firstSortable = RegExp(r'[a-z\u3400-\u9fff0-9]');
  static final _han = RegExp(r'[\u3400-\u9fff]');

  JournalNameKey(String title) : original = title.trim().toLowerCase() {
    final first = _firstSortable.firstMatch(original)?[0];
    group = first != null && _han.hasMatch(first) ? 1 : 0;
    pinyin = PinyinHelper.getPinyinE(
      original,
      separator: '',
      format: PinyinFormat.WITHOUT_TONE,
    ).toLowerCase();
  }

  final String original;
  late final int group;
  late final String pinyin;

  @override
  int compareTo(JournalNameKey other) {
    final category = group.compareTo(other.group);
    if (category != 0) return category;
    final name = pinyin.compareTo(other.pinyin);
    return name != 0 ? name : original.compareTo(other.original);
  }
}
