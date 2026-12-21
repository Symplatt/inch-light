part of 'app_provider.dart';

mixin _ToolState on _ProviderState {
  bool _autoOpenLastTool = false;
  String? _lastTool;
  bool get autoOpenLastTool => _autoOpenLastTool;
  String? get lastTool => _lastTool;

  Future<void> setAutoOpenLastTool(bool value) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool('auto_open_last_tool', value)) {
      throw StateError('Unable to save tool preference');
    }
    _autoOpenLastTool = value;
    _notifyIfActive();
  }

  Future<void> setLastTool(String value) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_tool', value);
    _lastTool = value;
  }

  MealData _meals = MealData.empty();
  MealData get meals => _meals;
  final _mealWrite = _WriteQueue();

  List<({String parentId, MealDish item, int index, DateTime deletedAt})>
  _recentMealDeletions = [];

  int get recoverableMealCount => _recentMealDeletions
      .where((entry) => _recoverable(entry.deletedAt))
      .length;

  Future<int> restoreRecentMealItems() async {
    var count = 0;
    await updateMeals((data) {
      var next = data;
      for (final entry in _recentMealDeletions.reversed) {
        if (!_recoverable(entry.deletedAt)) continue;
        final parent = next.menus
            .where((p) => p.id == entry.parentId)
            .firstOrNull;
        if (parent == null ||
            parent.dishes.any((item) => item.id == entry.item.id)) {
          continue;
        }
        final items = [...parent.dishes];
        items.insert(entry.index.clamp(0, items.length), entry.item);
        next = next.replace(parent.withDishes(items));
        count++;
      }
      return next;
    });
    return count;
  }

  Future<void> updateMeals(
    MealData Function(MealData) update, {
    bool rememberDeletions = false,
    bool clearRecovery = false,
  }) {
    // Save live data and recovery copies together; failed writes change neither.
    return _mealWrite.run(() async {
      await ready;
      final next = update(_meals);
      final parents = next.menus.map((p) => p.id).toSet();
      final live = next.menus
          .expand((p) => p.dishes)
          .map((item) => item.id)
          .toSet();
      final recent = _recentMealDeletions
          .where(
            (entry) =>
                !clearRecovery &&
                _recoverable(entry.deletedAt) &&
                parents.contains(entry.parentId) &&
                !live.contains(entry.item.id),
          )
          .toList();
      if (rememberDeletions) {
        for (final parent in _meals.menus) {
          if (!parents.contains(parent.id)) continue;
          for (var index = parent.dishes.length - 1; index >= 0; index--) {
            final item = parent.dishes[index];
            if (!live.contains(item.id)) {
              recent.add((
                parentId: parent.id,
                item: item,
                index: index,
                deletedAt: _journalNow(),
              ));
            }
          }
        }
      }
      final encoded = jsonEncode({
        ...next.toJson(),
        'recentlyDeleted': [
          for (final entry in recent)
            {
              'parentId': entry.parentId,
              'item': entry.item.toJson(),
              'index': entry.index,
              'deletedAt': entry.deletedAt.toIso8601String(),
            },
        ],
      });
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('meal_menus', encoded)) {
        throw StateError('菜单保存失败，请重试');
      }
      _meals = next;
      _recentMealDeletions = recent;
      _notifyIfActive();
    });
  }

  ProjectUpdatesData _projectUpdates = ProjectUpdatesData.empty();
  ProjectUpdatesData get projectUpdates => _projectUpdates;
  final _projectUpdatesWrite = _WriteQueue();

  List<({String parentId, ProjectUpdate item, int index, DateTime deletedAt})>
  _recentProjectUpdateDeletions = [];

  int get recoverableProjectUpdateCount => _recentProjectUpdateDeletions
      .where((entry) => _recoverable(entry.deletedAt))
      .length;

  Future<int> restoreRecentProjectUpdateItems() async {
    var count = 0;
    await updateProjectUpdates((data) {
      var next = data;
      for (final entry in _recentProjectUpdateDeletions.reversed) {
        if (!_recoverable(entry.deletedAt)) continue;
        final parent = next.projects
            .where((p) => p.id == entry.parentId)
            .firstOrNull;
        if (parent == null ||
            parent.updates.any((item) => item.id == entry.item.id)) {
          continue;
        }
        final items = [...parent.updates];
        items.insert(entry.index.clamp(0, items.length), entry.item);
        next = next.replace(parent.withUpdates(items));
        count++;
      }
      return next;
    });
    return count;
  }

  Future<void> updateProjectUpdates(
    ProjectUpdatesData Function(ProjectUpdatesData) update, {
    bool rememberDeletions = false,
    bool clearRecovery = false,
  }) {
    // Save live data and recovery copies together; failed writes change neither.
    return _projectUpdatesWrite.run(() async {
      await ready;
      final next = update(_projectUpdates);
      final parents = next.projects.map((p) => p.id).toSet();
      final live = next.projects
          .expand((p) => p.updates)
          .map((item) => item.id)
          .toSet();
      final recent = _recentProjectUpdateDeletions
          .where(
            (entry) =>
                !clearRecovery &&
                _recoverable(entry.deletedAt) &&
                parents.contains(entry.parentId) &&
                !live.contains(entry.item.id),
          )
          .toList();
      if (rememberDeletions) {
        for (final parent in _projectUpdates.projects) {
          if (!parents.contains(parent.id)) continue;
          for (var index = parent.updates.length - 1; index >= 0; index--) {
            final item = parent.updates[index];
            if (!live.contains(item.id)) {
              recent.add((
                parentId: parent.id,
                item: item,
                index: index,
                deletedAt: _journalNow(),
              ));
            }
          }
        }
      }
      final encoded = jsonEncode({
        ...next.toJson(),
        'recentlyDeleted': [
          for (final entry in recent)
            {
              'parentId': entry.parentId,
              'item': entry.item.toJson(),
              'index': entry.index,
              'deletedAt': entry.deletedAt.toIso8601String(),
            },
        ],
      });
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('project_updates', encoded)) {
        throw StateError('项目更新保存失败，请重试');
      }
      _projectUpdates = next;
      _recentProjectUpdateDeletions = recent;
      _notifyIfActive();
    });
  }

  AcademicPeersData _academicPeers = AcademicPeersData();
  AcademicPeersData get academicPeers => _academicPeers;
  final _academicPeersWrite = _WriteQueue();

  Future<void> updateAcademicPeers(
    AcademicPeersData Function(AcademicPeersData) update,
  ) {
    return _academicPeersWrite.run(() async {
      await ready;
      final next = update(_academicPeers);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('academic_peers', jsonEncode(next.toJson()))) {
        throw StateError('同门资料保存失败，请重试');
      }
      _academicPeers = next;
      _notifyIfActive();
    });
  }

  LastTimeData _lastTime = LastTimeData();
  LastTimeData get lastTime => _lastTime;
  final _lastTimeWrite = _WriteQueue();

  Future<void> updateLastTime(LastTimeData Function(LastTimeData) update) {
    return _lastTimeWrite.run(() async {
      await ready;
      final next = update(_lastTime);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('last_time', jsonEncode(next.toJson()))) {
        throw StateError('事项保存失败，请重试');
      }
      _lastTime = next;
      _notifyIfActive();
    });
  }

  RestaurantData _restaurants = RestaurantData.empty();
  RestaurantData get restaurants => _restaurants;
  final _restaurantWrite = _WriteQueue();

  Future<void> updateRestaurants(
    RestaurantData Function(RestaurantData) update,
  ) {
    return _restaurantWrite.run(() async {
      await ready;
      final next = update(_restaurants);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(
        'restaurant_records',
        jsonEncode(next.toJson()),
      )) {
        throw StateError('盘飧记保存失败，请重试');
      }
      _restaurants = next;
      _notifyIfActive();
    });
  }

  WorkLogData _workLog = WorkLogData.empty();
  WorkLogData get workLog => _workLog;
  final _workLogWrite = _WriteQueue();

  List<({String day, WorkLogItem item, int index, DateTime deletedAt})>
  _recentWorkLogDeletions = [];

  int get recoverableWorkLogCount =>
      _recentWorkLogDeletions.where((e) => _recoverable(e.deletedAt)).length;

  Future<int> restoreRecentWorkLogItems() async {
    var count = 0;
    await updateWorkLog((data) {
      var next = data;
      for (final entry in _recentWorkLogDeletions.reversed) {
        if (!_recoverable(entry.deletedAt) ||
            next.days.values
                .expand((items) => items)
                .any((item) => item.id == entry.item.id)) {
          continue;
        }
        final items = [...?next.days[entry.day]];
        var item = entry.item;
        if (!data.columns.any((c) => c.id == item.columnId)) {
          final target = data.columns.firstWhere(
            (c) => item.columnId == 'skill'
                ? c.id == 'study' || c.name == '学习'
                : c.id == 'other' || c.name == '其他',
          );
          item = WorkLogItem(id: item.id, columnId: target.id, text: item.text);
        }
        items.insert(entry.index.clamp(0, items.length), item);
        next = WorkLogData(
          columns: next.columns,
          days: {...next.days, entry.day: items},
        );
        count++;
      }
      return next;
    });
    return count;
  }

  Future<void> updateWorkLog(
    WorkLogData Function(WorkLogData) update, {
    bool rememberDeletions = true,
  }) {
    // Live items and recovery copies share one atomic, serialized write.
    return _workLogWrite.run(() async {
      await ready;
      final next = update(_workLog);
      final liveIds = next.days.values
          .expand((items) => items)
          .map((item) => item.id)
          .toSet();
      final recent = rememberDeletions
          ? _recentWorkLogDeletions
                .where(
                  (e) =>
                      _recoverable(e.deletedAt) && !liveIds.contains(e.item.id),
                )
                .toList()
          : <({String day, WorkLogItem item, int index, DateTime deletedAt})>[];
      if (rememberDeletions) {
        for (final day in _workLog.days.entries) {
          for (var index = day.value.length - 1; index >= 0; index--) {
            final item = day.value[index];
            if (!liveIds.contains(item.id)) {
              recent.add((
                day: day.key,
                item: item,
                index: index,
                deletedAt: _journalNow(),
              ));
            }
          }
        }
      }
      final prefs = await SharedPreferences.getInstance();
      final encoded = jsonEncode({
        ...next.toJson(),
        'recentlyDeleted': [
          for (final entry in recent)
            {
              'day': entry.day,
              'item': entry.item.toJson(),
              'index': entry.index,
              'deletedAt': entry.deletedAt.toIso8601String(),
            },
        ],
      });
      if (!await prefs.setString('work_log', encoded)) {
        throw StateError('工作日志保存失败，请重试');
      }
      _workLog = next;
      _recentWorkLogDeletions = recent;
      _notifyIfActive();
    });
  }

  Future<void> _loadToolData(SharedPreferences prefs) async {
    final restaurantJson = prefs.getString('restaurant_records');
    if (restaurantJson != null) {
      _restaurants = RestaurantData.fromJson(
        jsonDecode(restaurantJson) as Map<String, dynamic>,
      );
    }
    final mealJson = prefs.getString('meal_menus');
    if (mealJson != null) {
      final saved = jsonDecode(mealJson) as Map<String, dynamic>;
      _meals = MealData.fromJson(saved);
      for (final raw in saved['recentlyDeleted'] as List? ?? const []) {
        try {
          final deletedAt = DateTime.parse(raw['deletedAt'] as String);
          final parentId = raw['parentId'] as String;
          final item = MealDish.fromJson(
            Map<String, dynamic>.from(raw['item'] as Map),
          );
          if (_recoverable(deletedAt) &&
              _meals.menus.any(
                (p) =>
                    p.id == parentId &&
                    !p.dishes.any((live) => live.id == item.id),
              )) {
            _recentMealDeletions.add((
              parentId: parentId,
              item: item,
              index: raw['index'] as int,
              deletedAt: deletedAt,
            ));
          }
        } catch (_) {
          // Invalid recovery copies must not prevent loading live data.
        }
      }
    }
    final projectUpdatesJson = prefs.getString('project_updates');
    if (projectUpdatesJson != null) {
      final saved = jsonDecode(projectUpdatesJson) as Map<String, dynamic>;
      _projectUpdates = ProjectUpdatesData.fromJson(saved);
      for (final raw in saved['recentlyDeleted'] as List? ?? const []) {
        try {
          final deletedAt = DateTime.parse(raw['deletedAt'] as String);
          final parentId = raw['parentId'] as String;
          final item = ProjectUpdate.fromJson(
            Map<String, dynamic>.from(raw['item'] as Map),
          );
          if (_recoverable(deletedAt) &&
              _projectUpdates.projects.any(
                (p) =>
                    p.id == parentId &&
                    !p.updates.any((live) => live.id == item.id),
              )) {
            _recentProjectUpdateDeletions.add((
              parentId: parentId,
              item: item,
              index: raw['index'] as int,
              deletedAt: deletedAt,
            ));
          }
        } catch (_) {
          // Invalid recovery copies must not prevent loading live data.
        }
      }
    }
    // The user requested clearing all pre-3.21 update records once. Persist
    // the marker only after the cleared data, so retries stay idempotent.
    if (prefs.getBool('project_updates_321_reset') != true) {
      final cleared = ProjectUpdatesData(
        projects: _projectUpdates.projects
            .map((p) => p.withUpdates([]))
            .toList(),
        selectedId: _projectUpdates.selectedId,
      );
      if (!await prefs.setString(
        'project_updates',
        jsonEncode(cleared.toJson()),
      )) {
        throw StateError('清空旧更新记录失败');
      }
      _projectUpdates = cleared;
      if (!await prefs.setBool('project_updates_321_reset', true)) {
        throw StateError('保存更新迁移状态失败');
      }
    }
    final academicPeersJson = prefs.getString('academic_peers');
    if (academicPeersJson != null) {
      _academicPeers = AcademicPeersData.fromJson(
        jsonDecode(academicPeersJson) as Map<String, dynamic>,
      );
    }
    final lastTimeJson = prefs.getString('last_time');
    if (lastTimeJson != null) {
      _lastTime = LastTimeData.fromJson(
        jsonDecode(lastTimeJson) as Map<String, dynamic>,
      );
    }
    final workLogJson = prefs.getString('work_log');
    if (workLogJson != null) {
      final saved = jsonDecode(workLogJson) as Map<String, dynamic>;
      _workLog = WorkLogData.fromJson(saved);
      for (final raw in saved['recentlyDeleted'] as List? ?? const []) {
        try {
          final deletedAt = DateTime.parse(raw['deletedAt'] as String);
          if (_recoverable(deletedAt)) {
            _recentWorkLogDeletions.add((
              day: raw['day'] as String,
              item: WorkLogItem.fromJson(
                Map<String, dynamic>.from(raw['item'] as Map),
              ),
              index: raw['index'] as int,
              deletedAt: deletedAt,
            ));
          }
        } catch (_) {
          // An invalid recovery copy must not block loading live items.
        }
      }
    }
  }
}
