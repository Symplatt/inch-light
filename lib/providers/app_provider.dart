import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/academic_peers.dart';
import '../models/app_module.dart';
import '../models/journal_entry.dart';
import '../models/last_time.dart';
import '../models/meal_menu.dart';
import '../models/project_updates.dart';
import '../models/restaurant_records.dart';
import '../models/task_model.dart';
import '../models/todo_task_groups.dart';
import '../models/work_log.dart';
import '../utils/backup_preferences.dart';
import '../utils/journal_sort.dart';
import '../utils/platform_channels.dart';
import '../utils/schedule.dart';

export '../utils/journal_sort.dart' show JournalSort;

part 'backup_state.dart';
part 'journal_state.dart';
part 'provider_state.dart';
part 'task_calendar_state.dart';
part 'tool_state.dart';

class AppProvider extends _ProviderState
    with
        _TaskCalendarState,
        _JournalState,
        _ToolState,
        _BackupState,
        WidgetsBindingObserver {
  Timer? _maintenanceTimer;
  AppModule _lastModule = AppModule.todo;
  String get lastModule => _lastModule.id;

  Future<void> setLastModule(String value) async {
    final module = AppModule.fromId(value);
    if (module == null) return;
    await ready;
    if (_disposed) return;
    _lastModule = module;
    if (_preferences!.getString('last_module') == value) return;
    await _preferences!.setString('last_module', value);
  }

  AppProvider({super.journalNow, super.now}) {
    ready = _initData();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposed = true;
    _maintenanceTimer?.cancel();
    _backupTimer?.cancel();
    clock.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _maintainData();
    } else if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused) {
      _backupTimer?.cancel();
      _syncBackup();
    }
  }

  Future<void> _initData() async {
    await _loadData();
    if (_disposed) return;
    _backupReady = true;
    _maintainData();
    _maintenanceTimer = Timer.periodic(
      const Duration(seconds: 1),
      (_) => _maintainData(),
    );
    notifyListeners();
  }

  @override
  void _loadPreferences(SharedPreferences prefs) {
    _hiddenTodoCollections =
        (prefs.getStringList('hidden_todo_collections') ?? []).toSet();
    final order = prefs.getStringList('todo_order');
    _hasTodoOrder =
        order != null &&
        order.length == TodoSection.values.length &&
        TodoSection.values.every((item) => order.contains(item.name));
    _todoOrder = _hasTodoOrder
        ? List.unmodifiable(order!.map(TodoSection.values.byName))
        : (prefs.getBool('loose_tasks_first') ?? true)
        ? const [TodoSection.daily, TodoSection.loose, TodoSection.collections]
        : const [TodoSection.daily, TodoSection.collections, TodoSection.loose];
    _countdownsFirst = prefs.getBool('countdowns_first') ?? true;
    _autoOpenLastTool = prefs.getBool('auto_open_last_tool') ?? false;
    _lastTool = prefs.getString('last_tool');
    _journalCollectionSort =
        prefs.getString('journal_collection_sort') == 'name'
        ? JournalSort.name
        : JournalSort.edited;
    _journalEntrySort = prefs.getString('journal_entry_sort') == 'name'
        ? JournalSort.name
        : JournalSort.edited;
    _sortedJournalCollections = null;
    _sortedJournalEntries = null;
    _lastJournalCollection = prefs.getString('last_journal_collection');
    _lastModule =
        AppModule.fromId(prefs.getString('last_module')) ?? AppModule.todo;
    _seenCalendarAlerts =
        (prefs.getStringList('calendar_seen_alerts') ??
                calendarAlertIds.toList())
            .toSet();
  }

  Future<void> _loadData() async {
    final prefs = await SharedPreferences.getInstance();
    _preferences = prefs;
    _loadPreferences(prefs);
    await _loadToolData(prefs);
    void safeLoad<T>(
      String key,
      List<T> list,
      T Function(Map<String, dynamic>) parser,
    ) {
      final raw = prefs.getString(key);
      if (raw == null) return;
      try {
        final decoded = jsonDecode(raw) as List;
        list.clear();
        for (final item in decoded) {
          try {
            list.add(parser(item as Map<String, dynamic>));
          } catch (e) {
            // A malformed row must not drop every valid record after it.
            debugPrint('Error parsing item in $key: $e');
          }
        }
      } catch (e) {
        debugPrint('Error parsing $key: $e');
      }
    }

    // Obsolete preferences only need a platform write on the first upgrade.
    for (final key in const ['timer_tasks', 'local_backup_snapshot']) {
      if (prefs.containsKey(key)) await prefs.remove(key);
    }
    safeLoad('daily_tasks', _dailyTasks, _dailyItem);
    safeLoad('normal_tasks', _normalTasks, _normalItem);
    safeLoad('cycle_tasks', _cycleTasks, CycleTask.fromJson);
    safeLoad('journal_entries', _journalEntries, JournalEntry.fromJson);
    _loadDeletedEntries(prefs.getString('journal_recently_deleted'));
    safeLoad(
      'journal_collections',
      _journalCollections,
      JournalCollection.fromJson,
    );
    // Getters can be read before the asynchronous initial load has finished.
    _sortedJournalCollections = null;
    _sortedJournalEntries = null;
    _journalEntryCounts = null;
    safeLoad('calendar_countdowns', _countdowns, CalendarCountdown.fromJson);
    safeLoad('collections_data', _collections, TaskCollection.fromJson);
    _calendarWindow = null;
    if (!prefs.containsKey('calendar_seen_alerts')) {
      _seenCalendarAlerts = calendarAlertIds;
      await prefs.setStringList(
        'calendar_seen_alerts',
        _seenCalendarAlerts.toList(),
      );
    }
    final time = now;
    _lastMaintenanceDay = DateTime(time.year, time.month, time.day);
    await _checkAndResetDailyTasks();
  }

  void _loadDeletedEntries(String? raw) {
    if (raw == null || raw == '[]') return;
    try {
      final recent = jsonDecode(raw) as List;
      final liveIds = {for (final entry in _journalEntries) entry.id};
      for (final item in recent) {
        try {
          final deletedAt = DateTime.parse(item['deletedAt'] as String);
          if (!_recoverable(deletedAt)) continue;
          final data = item['entry'] as Map<String, dynamic>;
          if (liveIds.contains(data['id'])) continue;
          final entry = JournalEntry.fromJson(data);
          _recentlyDeleted[entry.id] = (entry: entry, deletedAt: deletedAt);
        } catch (e) {
          // A single corrupt recovery copy must not hide later valid ones.
          debugPrint('Error parsing deleted journal entry: $e');
        }
      }
    } catch (e) {
      debugPrint('Error parsing recent journal deletions: $e');
    }
  }

  DateTime? _lastMaintenanceDay;
  Set<String> _lastCalendarAlertIds = {};
  void _maintainData() {
    if (_disposed || !_backupReady || _restoring) return;
    final toolRecoveryChanged = _expireToolDeletions();
    final recoveredCount = _recentlyDeleted.length;
    _recentlyDeleted.removeWhere((_, item) => !_recoverable(item.deletedAt));
    final now = _now();
    clock.value = now;
    final day = DateTime(now.year, now.month, now.day);
    if (_lastMaintenanceDay != day) {
      _lastMaintenanceDay = day;
      _checkAndResetDailyTasks();
    }
    final dataChanged = _maintainTasks(now);
    final alerts = _calendarAlertIdsAt(now);
    final alertsChanged = !setEquals(alerts, _lastCalendarAlertIds);
    _lastCalendarAlertIds = alerts;
    if (dataChanged ||
        alertsChanged ||
        recoveredCount != _recentlyDeleted.length ||
        toolRecoveryChanged) {
      notifyListeners();
    } else if (_backupDay != day && !(_backupTimer?.isActive ?? false)) {
      // A new calendar day still needs its backup even without business edits.
      _syncBackup();
    }
  }
}
