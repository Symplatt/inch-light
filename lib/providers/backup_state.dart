part of 'app_provider.dart';

/// Manual exports and Android snapshots share the same wire format.
mixin _BackupState
    on _ProviderState, _TaskCalendarState, _JournalState, _ToolState {
  SharedPreferences? _preferences;
  bool _backupReady = false;
  bool _restoring = false;
  bool _backupDirty = true;
  Timer? _backupTimer;
  DateTime? _backupDay;
  String? _backupSnapshot;
  String? _savedPreferences;
  Future<void> _backupWrite = Future.value();

  void _loadPreferences(SharedPreferences prefs);

  @override
  void notifyListeners() {
    if (_restoring) return;
    super.notifyListeners();
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    _backupDirty = true;
    _backupTimer?.cancel();
    _backupTimer = Timer(const Duration(milliseconds: 700), _syncBackup);
  }

  void _syncBackup() {
    if (!_backupReady ||
        _restoring ||
        _disposed ||
        kIsWeb ||
        defaultTargetPlatform != TargetPlatform.android) {
      return;
    }
    final time = now;
    final day = DateTime(time.year, time.month, time.day);
    // Editors can save style and shortcut preferences without notifying us.
    // Check this small subset before serializing the library on pause.
    final preferences = _snapshotPreferences();
    final settings = jsonEncode(preferences);
    if (!_backupDirty && _backupDay == day && _savedPreferences == settings) {
      return;
    }
    final snapshot = _encodeBackup(preferences);
    _backupDirty = false;
    _savedPreferences = settings;
    if (_backupDay == day && _backupSnapshot == snapshot) return;
    _backupSnapshot = snapshot;
    _backupDay = day;
    _backupWrite = _backupWrite.then((_) async {
      try {
        await AppChannels.dataExport.invokeMethod<void>('syncBackup', {
          'data': snapshot,
        });
      } catch (_) {
        // Only retry if a newer snapshot hasn't already been queued.
        if (identical(_backupSnapshot, snapshot)) {
          _backupSnapshot = null;
          _backupDay = null;
        }
      }
    });
  }

  // Let the JSON encoder visit each model's toJson in turn. This avoids
  // materializing a second full list of maps for each section.
  Map<String, Object> get _sections => {
    'journal_entries': _journalEntries,
    'journal_collections': _journalCollections,
    'calendar_countdowns': _countdowns,
    'daily_tasks': _dailyTasks,
    'normal_tasks': _normalTasks,
    'cycle_tasks': _cycleTasks,
    'collections': _collections,
    'work_log': _workLog,
    'meal_menus': _meals,
    'project_updates': _projectUpdates,
    'academic_peers': _academicPeers,
    'last_time': _lastTime,
    'restaurant_records': _restaurants,
  };

  String _encodeBackup(Map<String, dynamic>? preferences) => jsonEncode({
    ..._sections,
    'preferences': ?preferences,
  });

  // This selection can still be queued for disk. An explicit empty list
  // restores "show all" even if no visibility preference was written yet.
  Map<String, dynamic> _snapshotPreferences() => {
    ...backupPreferences(_preferences!),
    'hidden_todo_collections': _hiddenTodoCollections.toList(),
  };

  String exportData() =>
      _encodeBackup(_preferences == null ? null : _snapshotPreferences());

  Future<bool> importData(String jsonString) async {
    await ready;
    if (_disposed || _restoring) return false;
    try {
      final data = jsonDecode(jsonString.trim()) as Map<String, dynamic>;
      if (!_sections.keys.any(data.containsKey)) return false;

      // Validate all supplied sections before changing live data. Omitted
      // sections in older backups stay in place, without copying their lists.
      List<T>? parseList<T>(
        String key,
        T Function(Map<String, dynamic>) parse,
      ) => (data[key] as List?)
          ?.cast<Map<String, dynamic>>()
          .map(parse)
          .toList();
      T? parseObject<T>(String key, T Function(Map<String, dynamic>) parse) =>
          data.containsKey(key)
          ? parse(data[key] as Map<String, dynamic>)
          : null;

      final daily = parseList('daily_tasks', _dailyItem);
      final normal = parseList('normal_tasks', _normalItem);
      final cycles = parseList('cycle_tasks', CycleTask.fromJson);
      final collections = parseList('collections', TaskCollection.fromJson);
      final countdowns = parseList(
        'calendar_countdowns',
        CalendarCountdown.fromJson,
      );
      final entries = parseList('journal_entries', JournalEntry.fromJson);
      final journalCollections = parseList(
        'journal_collections',
        JournalCollection.fromJson,
      );
      final meals = parseObject('meal_menus', MealData.fromJson);
      final projectUpdates = parseObject(
        'project_updates',
        ProjectUpdatesData.fromJson,
      );
      final academicPeers = parseObject(
        'academic_peers',
        AcademicPeersData.fromJson,
      );
      final lastTime = parseObject('last_time', LastTimeData.fromJson);
      final restaurants = parseObject(
        'restaurant_records',
        RestaurantData.fromJson,
      );
      final workLog = parseObject('work_log', WorkLogData.fromJson);
      final preferences = parseBackupPreferences(data['preferences']);

      // The individual queues notify on success. Defer those notifications
      // and automatic backups until all sections have finished restoring.
      _restoring = true;
      if (preferences != null) {
        await restoreBackupPreferences(_preferences!, preferences);
        _loadPreferences(_preferences!);
      }
      void replace<T>(List<T> target, List<T>? source) {
        if (source == null) return;
        target
          ..clear()
          ..addAll(source);
      }

      replace(_dailyTasks, daily);
      replace(_normalTasks, normal);
      replace(_cycleTasks, cycles);
      replace(_collections, collections);
      replace(_countdowns, countdowns);
      _maintainTasks(now, force: true);
      await _saveData();
      if (entries != null) {
        _recentlyDeleted.clear();
        await _persistJournal(entries);
      }
      if (journalCollections != null) {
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
      return true;
    } catch (e) {
      debugPrint('Import failed: $e');
      return false;
    } finally {
      if (_restoring) {
        _restoring = false;
        _notifyIfActive();
      }
    }
  }
}
