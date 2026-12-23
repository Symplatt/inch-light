part of 'app_provider.dart';

typedef _ToolDeletion<T> = ({
  String parentId,
  T item,
  int index,
  DateTime deletedAt,
});

typedef _ToolGroups<T> = Iterable<(String, List<T>)>;

_ToolGroups<MealDish> _dishesByMenu(MealData data) =>
    data.menus.map((m) => (m.id, m.dishes));

_ToolGroups<ProjectUpdate> _updatesByProject(ProjectUpdatesData data) =>
    data.projects.map((p) => (p.id, p.updates));

_ToolGroups<WorkLogItem> _logsByDay(WorkLogData data) =>
    data.days.entries.map((day) => (day.key, day.value));

// Unchanged days share a list. Text edits and appends preserve the ID prefix,
// so none of these common writes needs a global deletion scan.
bool _mayHaveRemovals(List<WorkLogItem> before, List<WorkLogItem>? after) {
  if (identical(before, after)) return false;
  if (after == null || after.length < before.length) return true;
  for (var i = 0; i < before.length; i++) {
    if (before[i].id != after[i].id) return true;
  }
  return false;
}

mixin _ToolState on _ProviderState {
  bool _expireToolDeletions() {
    var changed = false;
    void expire<T>(List<_ToolDeletion<T>> recent) {
      if (recent.isEmpty) return;
      final before = recent.length;
      recent.removeWhere((entry) => !_recoverable(entry.deletedAt));
      if (before != recent.length) changed = true;
    }

    expire(_recentMealDeletions);
    expire(_recentProjectUpdateDeletions);
    expire(_recentWorkLogDeletions);
    return changed;
  }

  // Track removals only when requested. Most writes have no recovery history,
  // so editing a single item need not build an index of the whole library.
  List<_ToolDeletion<T>> _nextDeletions<T>(
    List<_ToolDeletion<T>> previous,
    _ToolGroups<T> before,
    _ToolGroups<T> after,
    String Function(T) idOf, {
    required bool rememberDeletions,
    required bool clearRecovery,
    bool keepMissingParents = false,
  }) {
    if ((clearRecovery || previous.isEmpty) &&
        (!rememberDeletions || before.isEmpty)) {
      return [];
    }
    final parents = <String>{};
    final live = <String>{};
    for (final (parentId, items) in after) {
      if (!keepMissingParents) parents.add(parentId);
      live.addAll(items.map(idOf));
    }

    // Removing a menu or project drops its recovery entries. A work log day
    // disappears when its last item is removed and must still be recoverable.
    bool retained(String id) => keepMissingParents || parents.contains(id);
    final recent = <_ToolDeletion<T>>[
      if (!clearRecovery)
        for (final entry in previous)
          if (_recoverable(entry.deletedAt) &&
              retained(entry.parentId) &&
              !live.contains(idOf(entry.item)))
            entry,
    ];
    if (rememberDeletions) {
      for (final (parentId, items) in before) {
        if (!retained(parentId)) continue;
        // Restore in reverse deletion order to preserve the original indices.
        for (var i = items.length - 1; i >= 0; i--) {
          if (!live.contains(idOf(items[i]))) {
            recent.add((
              parentId: parentId,
              item: items[i],
              index: i,
              deletedAt: _journalNow(),
            ));
          }
        }
      }
    }
    return recent;
  }

  Future<void> _saveTool(
    String key,
    Map<String, dynamic> data,
    String failure, {
    List<_ToolDeletion<Object>>? recent,
    String parentKey = 'parentId',
  }) async {
    // Save recovery copies and live items together. jsonEncode calls each
    // item's toJson, using exactly the same format as the live collection.
    final encoded = jsonEncode({
      ...data,
      if (recent != null)
        'recentlyDeleted': [
          for (final entry in recent)
            {
              parentKey: entry.parentId,
              'item': entry.item,
              'index': entry.index,
              'deletedAt': entry.deletedAt.toIso8601String(),
            },
        ],
    });
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(key, encoded)) throw StateError(failure);
  }

  List<_ToolDeletion<T>> _readDeletions<T>(
    Map<String, dynamic> data,
    T Function(Map<String, dynamic>) decode, {
    String parentKey = 'parentId',
    bool Function(String, T)? accept,
  }) {
    final recent = <_ToolDeletion<T>>[];
    final copies = data['recentlyDeleted'];
    if (copies is! List) return recent;
    for (final raw in copies) {
      try {
        final deletedAt = DateTime.parse(raw['deletedAt'] as String);
        if (!_recoverable(deletedAt)) continue;
        final parentId = raw[parentKey] as String;
        final item = decode(Map<String, dynamic>.from(raw['item'] as Map));
        if (accept != null && !accept(parentId, item)) continue;
        recent.add((
          parentId: parentId,
          item: item,
          index: raw['index'] as int,
          deletedAt: deletedAt,
        ));
      } catch (_) {
        // A corrupt recovery copy must not block loading live data.
      }
    }
    return recent;
  }

  ({List<P> parents, int count}) _restoreGroupedItems<P, T>(
    List<P> parents,
    List<_ToolDeletion<T>> recent, {
    required String Function(P) parentId,
    required List<T> Function(P) itemsOf,
    required String Function(T) itemId,
    required P Function(P, List<T>) withItems,
  }) {
    final positions = {for (final (i, p) in parents.indexed) parentId(p): i};
    final changed = <int, List<T>>{};
    final ids = <int, Set<String>>{};
    var count = 0;
    for (final entry in recent.reversed) {
      final index = positions[entry.parentId];
      if (index == null || !_recoverable(entry.deletedAt)) continue;
      final original = itemsOf(parents[index]);
      final live = ids[index] ??= original.map(itemId).toSet();
      if (!live.add(itemId(entry.item))) continue;
      // Preserve the last edit order when withUpdates stamps each project.
      final items = changed.remove(index) ?? [...original];
      items.insert(entry.index.clamp(0, items.length), entry.item);
      changed[index] = items;
      count++;
    }
    final next = [...parents];
    for (final entry in changed.entries) {
      next[entry.key] = withItems(parents[entry.key], entry.value);
    }
    return (parents: next, count: count);
  }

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

  List<_ToolDeletion<MealDish>> _recentMealDeletions = [];

  int get recoverableMealCount => _recentMealDeletions
      .where((entry) => _recoverable(entry.deletedAt))
      .length;

  Future<int> restoreRecentMealItems() async {
    var count = 0;
    await updateMeals((data) {
      final result = _restoreGroupedItems(
        data.menus,
        _recentMealDeletions,
        parentId: (p) => p.id,
        itemsOf: (p) => p.dishes,
        itemId: (item) => item.id,
        withItems: (p, items) => p.withDishes(items),
      );
      count = result.count;
      if (count == 0) return data;
      return MealData(menus: result.parents, selectedId: data.selectedId);
    });
    return count;
  }

  Future<void> updateMeals(
    MealData Function(MealData) update, {
    bool rememberDeletions = false,
    bool clearRecovery = false,
  }) {
    return _mealWrite.run(() async {
      await ready;
      final next = update(_meals);
      final recent = _nextDeletions(
        _recentMealDeletions,
        _dishesByMenu(_meals),
        _dishesByMenu(next),
        (item) => item.id,
        rememberDeletions: rememberDeletions,
        clearRecovery: clearRecovery,
      );
      await _saveTool(
        'meal_menus',
        next.toJson(),
        '菜单保存失败，请重试',
        recent: recent,
      );
      _meals = next;
      _recentMealDeletions = recent;
      _notifyIfActive();
    });
  }

  ProjectUpdatesData _projectUpdates = ProjectUpdatesData.empty();
  ProjectUpdatesData get projectUpdates => _projectUpdates;
  final _projectUpdatesWrite = _WriteQueue();

  List<_ToolDeletion<ProjectUpdate>> _recentProjectUpdateDeletions = [];

  int get recoverableProjectUpdateCount => _recentProjectUpdateDeletions
      .where((entry) => _recoverable(entry.deletedAt))
      .length;

  Future<int> restoreRecentProjectUpdateItems() async {
    var count = 0;
    await updateProjectUpdates((data) {
      final result = _restoreGroupedItems(
        data.projects,
        _recentProjectUpdateDeletions,
        parentId: (p) => p.id,
        itemsOf: (p) => p.updates,
        itemId: (item) => item.id,
        withItems: (p, items) => p.withUpdates(items),
      );
      count = result.count;
      if (count == 0) return data;
      return ProjectUpdatesData(
        projects: result.parents,
        selectedId: data.selectedId,
      );
    });
    return count;
  }

  Future<void> updateProjectUpdates(
    ProjectUpdatesData Function(ProjectUpdatesData) update, {
    bool rememberDeletions = false,
    bool clearRecovery = false,
  }) {
    return _projectUpdatesWrite.run(() async {
      await ready;
      final next = update(_projectUpdates);
      final recent = _nextDeletions(
        _recentProjectUpdateDeletions,
        _updatesByProject(_projectUpdates),
        _updatesByProject(next),
        (item) => item.id,
        rememberDeletions: rememberDeletions,
        clearRecovery: clearRecovery,
      );
      await _saveTool(
        'project_updates',
        next.toJson(),
        '项目更新保存失败，请重试',
        recent: recent,
      );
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
      await _saveTool('academic_peers', next.toJson(), '同门资料保存失败，请重试');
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
      await _saveTool('last_time', next.toJson(), '事项保存失败，请重试');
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
      await _saveTool('restaurant_records', next.toJson(), '盘飧记保存失败，请重试');
      _restaurants = next;
      _notifyIfActive();
    });
  }

  WorkLogData _workLog = WorkLogData.empty();
  WorkLogData get workLog => _workLog;
  final _workLogWrite = _WriteQueue();

  List<_ToolDeletion<WorkLogItem>> _recentWorkLogDeletions = [];

  int get recoverableWorkLogCount =>
      _recentWorkLogDeletions.where((e) => _recoverable(e.deletedAt)).length;

  Future<int> restoreRecentWorkLogItems() async {
    var count = 0;
    await updateWorkLog((data) {
      final changes = <String, List<WorkLogItem>>{};
      final liveIds = {
        for (final items in data.days.values)
          for (final item in items) item.id,
      };
      final columnIds = data.columns.map((column) => column.id).toSet();
      for (final entry in _recentWorkLogDeletions.reversed) {
        if (!_recoverable(entry.deletedAt) || !liveIds.add(entry.item.id)) {
          continue;
        }
        var item = entry.item;
        if (!columnIds.contains(item.columnId)) {
          final target = data.columns.firstWhere(
            (c) => item.columnId == 'skill'
                ? c.id == 'study' || c.name == '学习'
                : c.id == 'other' || c.name == '其他',
          );
          item = item.withColumn(target.id);
        }
        final day = entry.parentId;
        final items = changes.putIfAbsent(day, () => [...?data.days[day]]);
        items.insert(entry.index.clamp(0, items.length), item);
        count++;
      }
      return data.withDayChanges(changes);
    });
    return count;
  }

  Future<void> updateWorkLog(
    WorkLogData Function(WorkLogData) update, {
    bool rememberDeletions = true,
  }) {
    return _workLogWrite.run(() async {
      await ready;
      final next = update(_workLog);
      final recent = _nextDeletions(
        _recentWorkLogDeletions,
        _logsByDay(
          _workLog,
        ).where((day) => _mayHaveRemovals(day.$2, next.days[day.$1])),
        _logsByDay(next),
        (item) => item.id,
        rememberDeletions: rememberDeletions,
        clearRecovery: !rememberDeletions,
        keepMissingParents: true,
      );
      await _saveTool(
        'work_log',
        next.toJson(),
        '工作日志保存失败，请重试',
        recent: recent,
        parentKey: 'day',
      );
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
      late final live = {
        for (final menu in _meals.menus)
          menu.id: menu.dishes.map((dish) => dish.id).toSet(),
      };
      _recentMealDeletions = _readDeletions(
        saved,
        MealDish.fromJson,
        accept: (id, dish) => live[id]?.contains(dish.id) == false,
      );
    }
    final projectUpdatesJson = prefs.getString('project_updates');
    if (projectUpdatesJson != null) {
      final saved = jsonDecode(projectUpdatesJson) as Map<String, dynamic>;
      _projectUpdates = ProjectUpdatesData.fromJson(saved);
      late final live = {
        for (final project in _projectUpdates.projects)
          project.id: project.updates.map((update) => update.id).toSet(),
      };
      _recentProjectUpdateDeletions = _readDeletions(
        saved,
        ProjectUpdate.fromJson,
        accept: (id, update) => live[id]?.contains(update.id) == false,
      );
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
      _recentWorkLogDeletions = _readDeletions(
        saved,
        WorkLogItem.fromJson,
        parentKey: 'day',
      );
    }
  }
}
