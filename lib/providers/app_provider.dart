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

part 'journal_state.dart';
part 'provider_state.dart';
part 'task_calendar_state.dart';
part 'tool_state.dart';

class AppProvider extends _ProviderState
    with _TaskCalendarState, _JournalState, _ToolState, WidgetsBindingObserver {
  bool _backupReady = false;
  SharedPreferences? _preferences;
  String? _backupSnapshot;
  String? _backupDay;
  Future<void> _backupWrite = Future.value();
  Timer? _backupTimer;

  @override
  void notifyListeners() {
    super.notifyListeners();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    // Coalesce rapid edits after the input frame instead of encoding the entire
    // library synchronously inside every listener notification.
    _backupTimer?.cancel();
    _backupTimer = Timer(const Duration(milliseconds: 700), _syncBackup);
  }

  void _syncBackup() {
    if (!_backupReady ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    final snapshot = exportData();
    final day = DateTime.now().toIso8601String().split('T').first;
    if (snapshot == _backupSnapshot && day == _backupDay) return;
    _backupSnapshot = snapshot;
    _backupDay = day;
    // Serialize complete snapshots; the background job never reads partially saved sections.
    _backupWrite = _backupWrite.then((_) async {
      try {
        await AppChannels.dataExport.invokeMethod<void>('syncBackup', {
          'data': snapshot,
        });
      } catch (_) {
        _backupSnapshot = null;
        _backupDay = null;
      }
    });
  }

  Timer? _maintenanceTimer;
  AppModule _lastModule = AppModule.todo;
  String get lastModule => _lastModule.id;

  Future<void> setLastModule(String value) async {
    final module = AppModule.fromId(value);
    if (module == null) return;
    await ready;
    _lastModule = module;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_module', value);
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
      final jsonString = prefs.getString(key);
      if (jsonString != null) {
        try {
          final List<dynamic> decoded = json.decode(jsonString);
          list.clear();
          for (var item in decoded) {
            list.add(parser(item as Map<String, dynamic>));
          }
        } catch (e) {
          debugPrint('Error parsing $key: $e');
        }
      }
    }

    await prefs.remove('timer_tasks');
    // Discard only the withdrawn backup build's cache; keep the live data.
    await prefs.remove('local_backup_snapshot');
    safeLoad('daily_tasks', _dailyTasks, (json) => TaskItem.fromJson(json));
    safeLoad('normal_tasks', _normalTasks, (json) => TaskItem.fromJson(json));
    safeLoad('cycle_tasks', _cycleTasks, (json) => CycleTask.fromJson(json));
    safeLoad('journal_entries', _journalEntries, JournalEntry.fromJson);
    try {
      final recent =
          jsonDecode(prefs.getString('journal_recently_deleted') ?? '[]')
              as List;
      for (final item in recent) {
        final entry = JournalEntry.fromJson(
          Map<String, dynamic>.from(item['entry'] as Map),
        );
        final deletedAt = DateTime.parse(item['deletedAt'] as String);
        if (_recoverable(deletedAt) &&
            !_journalEntries.any((e) => e.id == entry.id)) {
          _recentlyDeleted[entry.id] = (entry: entry, deletedAt: deletedAt);
        }
      }
    } catch (e) {
      debugPrint('Error parsing recent journal deletions: $e');
    }
    safeLoad(
      'journal_collections',
      _journalCollections,
      JournalCollection.fromJson,
    );
    // Getters can be read before the asynchronous initial load has finished.
    _sortedJournalCollections = null;
    _sortedJournalEntries = null;
    _journalEntryCounts = null;
    safeLoad(
      'calendar_countdowns',
      _countdowns,
      (json) => CalendarCountdown.fromJson(json),
    );
    final collectionsJson = prefs.getString('collections_data');
    if (collectionsJson != null) {
      try {
        final List<dynamic> list = json.decode(collectionsJson);
        _collections = list.map((e) => TaskCollection.fromJson(e)).toList();
      } catch (e) {
        debugPrint('Error parsing collections: $e');
      }
    }
    if (!prefs.containsKey('calendar_seen_alerts')) {
      _seenCalendarAlerts = calendarAlertIds;
      await prefs.setStringList(
        'calendar_seen_alerts',
        _seenCalendarAlerts.toList(),
      );
    }
    await _checkAndResetDailyTasks();
  }

  String exportData() {
    final data = {
      'journal_entries': _journalEntries.map((e) => e.toJson()).toList(),
      'journal_collections': _journalCollections
          .map((e) => e.toJson())
          .toList(),
      'calendar_countdowns': _countdowns.map((e) => e.toJson()).toList(),
      'daily_tasks': _dailyTasks.map((e) => e.toJson()).toList(),
      'normal_tasks': _normalTasks.map((e) => e.toJson()).toList(),
      'cycle_tasks': _cycleTasks.map((e) => e.toJson()).toList(),
      'collections': _collections.map((e) => e.toJson()).toList(),
      'work_log': _workLog.toJson(),
      'meal_menus': _meals.toJson(),
      'project_updates': _projectUpdates.toJson(),
      'academic_peers': _academicPeers.toJson(),
      'last_time': _lastTime.toJson(),
      'restaurant_records': _restaurants.toJson(),
      if (_preferences != null) 'preferences': backupPreferences(_preferences!),
    };
    return jsonEncode(data);
  }

  Future<bool> importData(String jsonString) async {
    try {
      final Map<String, dynamic> data = jsonDecode(jsonString.trim());
      // Parse all sections first: malformed backups must never partially replace data.
      List<T> parse<T>(
        String key,
        T Function(Map<String, dynamic>) parser,
        List<T> fallback,
      ) => data[key] == null
          ? List<T>.from(fallback)
          : (data[key] as List)
                .map((e) => parser(Map<String, dynamic>.from(e)))
                .toList();
      if (![
        'daily_tasks',
        'normal_tasks',
        'cycle_tasks',
        'collections',
        'calendar_countdowns',
        'journal_entries',
        'journal_collections',
        'work_log',
        'meal_menus',
        'project_updates',
        'academic_peers',
        'last_time',
        'restaurant_records',
      ].any(data.containsKey)) {
        return false;
      }
      final meals = data.containsKey('meal_menus')
          ? MealData.fromJson(Map<String, dynamic>.from(data['meal_menus']))
          : null;
      final projectUpdates = data.containsKey('project_updates')
          ? ProjectUpdatesData.fromJson(
              Map<String, dynamic>.from(data['project_updates']),
            )
          : null;
      final academicPeers = data.containsKey('academic_peers')
          ? AcademicPeersData.fromJson(
              Map<String, dynamic>.from(data['academic_peers']),
            )
          : null;
      final lastTime = data.containsKey('last_time')
          ? LastTimeData.fromJson(Map<String, dynamic>.from(data['last_time']))
          : null;
      final restaurants = data.containsKey('restaurant_records')
          ? RestaurantData.fromJson(
              Map<String, dynamic>.from(data['restaurant_records']),
            )
          : null;
      final preferences = parseBackupPreferences(data['preferences']);
      final workLog = data.containsKey('work_log')
          ? WorkLogData.fromJson(Map<String, dynamic>.from(data['work_log']))
          : null;
      final daily = parse('daily_tasks', TaskItem.fromJson, _dailyTasks);
      final entries = parse(
        'journal_entries',
        JournalEntry.fromJson,
        _journalEntries,
      );
      final journalCollections = parse(
        'journal_collections',
        JournalCollection.fromJson,
        _journalCollections,
      );
      final normal = parse('normal_tasks', TaskItem.fromJson, _normalTasks);
      final cycles = parse('cycle_tasks', CycleTask.fromJson, _cycleTasks);
      final collections = parse(
        'collections',
        TaskCollection.fromJson,
        _collections,
      );
      final countdowns = parse(
        'calendar_countdowns',
        CalendarCountdown.fromJson,
        _countdowns,
      );
      if (preferences != null) {
        final prefs = await SharedPreferences.getInstance();
        await restoreBackupPreferences(prefs, preferences);
        _loadPreferences(prefs);
      }
      _dailyTasks
        ..clear()
        ..addAll(daily);
      _normalTasks
        ..clear()
        ..addAll(normal);
      _cycleTasks
        ..clear()
        ..addAll(cycles);
      _collections = collections;
      _countdowns
        ..clear()
        ..addAll(countdowns);
      _maintainData();
      await _saveData();
      if (data.containsKey('journal_entries')) {
        _recentlyDeleted.clear();
        await _persistJournal(entries);
      }
      if (data.containsKey('journal_collections')) {
        await _persistJournalCollections(journalCollections);
      }
      if (meals != null) await updateMeals((_) => meals, clearRecovery: true);
      if (projectUpdates != null) {
        await updateProjectUpdates((_) => projectUpdates, clearRecovery: true);
      }
      if (academicPeers != null) {
        await updateAcademicPeers((_) => academicPeers);
      }
      if (lastTime != null) await updateLastTime((_) => lastTime);
      if (restaurants != null) await updateRestaurants((_) => restaurants);
      if (workLog != null) {
        await updateWorkLog((_) => workLog, rememberDeletions: false);
      }
      notifyListeners();
      return true;
    } catch (e) {
      debugPrint('Import failed: $e');
      return false;
    }
  }

  DateTime? _lastMaintenanceDay;
  Set<String> _lastCalendarAlertIds = {};
  void _maintainData() {
    if (_disposed) return;
    final toolRecoveredCount =
        _recentMealDeletions.length + _recentProjectUpdateDeletions.length;
    _recentMealDeletions.removeWhere((entry) => !_recoverable(entry.deletedAt));
    _recentProjectUpdateDeletions.removeWhere(
      (entry) => !_recoverable(entry.deletedAt),
    );
    final toolRecoveryChanged =
        toolRecoveredCount !=
        _recentMealDeletions.length + _recentProjectUpdateDeletions.length;
    final recoveredCount = _recentlyDeleted.length;
    _recentlyDeleted.removeWhere((_, item) => !_recoverable(item.deletedAt));
    final now = _now();
    clock.value = now;
    final day = DateTime(now.year, now.month, now.day);
    if (_lastMaintenanceDay != day) {
      _lastMaintenanceDay = day;
      _checkAndResetDailyTasks();
    }
    final before = _normalTasks.length;
    _normalTasks.removeWhere(
      (t) =>
          t.isCompleted &&
          t.finishedAt != null &&
          now.difference(t.finishedAt!) >= const Duration(days: 7),
    );
    final countdownCount = _countdowns.length;
    _countdowns.removeWhere((task) => !task.deadline.isAfter(now));
    bool changed =
        before != _normalTasks.length || countdownCount != _countdowns.length;
    bool cyclesChanged = false;
    for (final task in _cycleTasks) {
      if (!task.nextRunTime.isAfter(now)) {
        task.nextRunTime = nextOccurrence(task.time, task.frequency, now);
        cyclesChanged = true;
      }
    }
    final collectionsChanged = _removeCompletedCollections();
    final dataChanged = changed || cyclesChanged || collectionsChanged;
    final alerts = _calendarAlertIdsAt(now);
    final alertsChanged = !setEquals(alerts, _lastCalendarAlertIds);
    _lastCalendarAlertIds = alerts;
    if (dataChanged) _saveData();
    if (dataChanged ||
        alertsChanged ||
        recoveredCount != _recentlyDeleted.length ||
        toolRecoveryChanged) {
      notifyListeners();
    } else if (_backupDay != workLogDateKey(now) &&
        !(_backupTimer?.isActive ?? false)) {
      // A new calendar day still needs its backup even without business edits.
      _syncBackup();
    }
  }
}
