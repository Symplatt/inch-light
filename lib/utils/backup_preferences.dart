import 'package:shared_preferences/shared_preferences.dart';

const _boolKeys = {
  'loose_tasks_first',
  'countdowns_first',
  'auto_open_last_tool',
};
const _listKeys = {
  'todo_order',
  'hidden_todo_collections',
  'journal_operation_chain',
  'project_journal_operation_chain',
  'calendar_seen_alerts',
};
const _stringKeys = {
  'last_tool',
  'journal_collection_sort',
  'journal_entry_sort',
  'last_module',
  'last_journal_collection',
  'journal_page_style',
  'journal_image_style',
};

const _preferenceKeys = {..._boolKeys, ..._listKeys, ..._stringKeys};

Map<String, dynamic> backupPreferences(SharedPreferences prefs) => {
  for (final key in _preferenceKeys)
    if (prefs.containsKey(key)) key: prefs.get(key),
};

/// Validate the entire configuration before replacing any business data.
Map<String, dynamic>? parseBackupPreferences(dynamic raw) {
  if (raw == null) return null; // Older backups preserve current preferences.
  if (raw is! Map) throw const FormatException('Invalid backup preferences');
  final parsed = <String, dynamic>{};
  for (final key in _preferenceKeys) {
    if (!raw.containsKey(key)) continue;
    final value = raw[key];
    if ((_boolKeys.contains(key) && value is! bool) ||
        (_stringKeys.contains(key) && value is! String) ||
        (_listKeys.contains(key) &&
            (value is! List || value.any((v) => v is! String)))) {
      throw FormatException('Invalid preference: $key');
    }
    parsed[key] = value;
  }
  return parsed;
}

Future<void> restoreBackupPreferences(
  SharedPreferences prefs,
  Map<String, dynamic> values,
) async {
  // An older backup carries only the relative order of loose tasks and collections.
  if (values.containsKey('loose_tasks_first') &&
      !values.containsKey('todo_order')) {
    await prefs.remove('todo_order');
  }
  for (final entry in values.entries) {
    final value = entry.value;
    final saved = value is bool
        ? await prefs.setBool(entry.key, value)
        : value is String
        ? await prefs.setString(entry.key, value)
        : await prefs.setStringList(entry.key, (value as List).cast<String>());
    if (!saved) throw StateError('Cannot restore ${entry.key}');
  }
}
