part of 'app_provider.dart';

enum TodoSection {
  daily('日常打卡'),
  collections('事项合集'),
  loose('零散事项');

  const TodoSection(this.label);
  final String label;
}

TaskItem _dailyItem(Map<String, dynamic> data) =>
    TaskItem.fromJson(data, section: TaskType.daily);

TaskItem _normalItem(Map<String, dynamic> data) =>
    TaskItem.fromJson(data, section: TaskType.normal);

enum _TaskPart {
  daily,
  normal,
  cycles,
  collections,
  countdowns,
  hidden;

  static _TaskPart of(TaskItem task) =>
      task.type == TaskType.daily ? daily : normal;
}

const _collectionRemoval = {
  _TaskPart.normal,
  _TaskPart.collections,
  _TaskPart.hidden,
};

typedef _CalendarWindow = ({
  DateTime start,
  DateTime? end,
  int count,
  bool hasDueItems,
  Set<String> ids,
});

mixin _TaskCalendarState on _ProviderState {
  final List<TaskItem> _dailyTasks = [];
  final List<TaskItem> _normalTasks = [];
  final List<CycleTask> _cycleTasks = [];
  final List<TaskCollection> _collections = [];
  Set<String> _hiddenTodoCollections = {};
  bool isTodoCollectionVisible(String id) =>
      !_hiddenTodoCollections.contains(id);

  Future<void> setVisibleTodoCollections(Set<String> ids) async {
    final hidden = _collections
        .where((c) => !ids.contains(c.id))
        .map((c) => c.id)
        .toSet();
    if (setEquals(hidden, _hiddenTodoCollections)) return;
    _hiddenTodoCollections = hidden;
    await _saveData({_TaskPart.hidden});
    _notifyIfActive();
  }

  final List<CalendarCountdown> _countdowns = [];

  Set<String> _seenCalendarAlerts = {};

  List<TodoSection> _todoOrder = const [
    TodoSection.daily,
    TodoSection.loose,
    TodoSection.collections,
  ];
  bool _countdownsFirst = true;

  List<CalendarCountdown> get countdowns => List.unmodifiable(_countdowns);
  int get countdownCount => _countdowns.length;

  bool get countdownsFirst => _countdownsFirst;

  Future<void> setCountdownsFirst(bool value) async {
    await ready;
    if (_disposed || _countdownsFirst == value) return;
    _countdownsFirst = value;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('countdowns_first', value);
  }

  bool _hasTodoOrder = false;
  bool get hasTodoOrder => _hasTodoOrder;
  List<TodoSection> get todoOrder => _todoOrder;
  bool get looseTasksFirst =>
      _todoOrder.indexOf(TodoSection.loose) <
      _todoOrder.indexOf(TodoSection.collections);

  Future<void> setTodoOrder(List<TodoSection> order) async {
    await ready;
    if (_disposed ||
        order.length != TodoSection.values.length ||
        order.toSet().length != order.length ||
        (_hasTodoOrder && listEquals(order, _todoOrder))) {
      return;
    }
    _hasTodoOrder = true;
    _todoOrder = List.unmodifiable(order);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'todo_order',
      order.map((item) => item.name).toList(),
    );
    await prefs.setBool('loose_tasks_first', looseTasksFirst);
  }

  List<TaskItem> get dailyTasks => _dailyTasks;
  List<TaskItem> get normalTasks => _normalTasks;
  List<CycleTask> get cycleTasks => _cycleTasks;
  List<TaskCollection> get collections => _collections;

  TodoTaskGroups get todoTaskGroups => TodoTaskGroups(_normalTasks);

  List<TaskCollection> get orderedCollections =>
      todoTaskGroups.orderCollections(_collections);

  // 按待办页面显示的完成状态筛选日常打卡。
  List<TaskItem> getDailyTasks({required bool isCompleted}) {
    return _dailyTasks.where((t) => t.isCompleted == isCompleted).toList();
  }

  List<TaskItem> getTasksInCollection(
    String collectionId, {
    required bool isCompleted,
  }) => todoTaskGroups.tasksIn(collectionId, isCompleted: isCompleted);

  List<TaskItem> getLooseTasks({required bool isCompleted}) =>
      todoTaskGroups.tasksIn(null, isCompleted: isCompleted);

  _CalendarWindow? _calendarWindow;

  // 提醒集合只在进入 24 小时窗口、到期或编辑时改变。时钟回拨也要重算。
  _CalendarWindow _calendarAt(DateTime time) {
    final cached = _calendarWindow;
    final count = _countdowns.length + _cycleTasks.length;
    if (cached != null &&
        cached.count == count &&
        !time.isBefore(cached.start) &&
        (cached.end == null || time.isBefore(cached.end!))) {
      return cached;
    }

    const warning = Duration(hours: 24);
    final ids = <String>{};
    DateTime? end;
    var hasDueItems = false;
    void check(String kind, String id, DateTime due) {
      if (!due.isAfter(time)) {
        hasDueItems = true;
        return;
      }
      final urgent = due.difference(time) <= warning;
      if (urgent) ids.add('$kind:$id:${due.millisecondsSinceEpoch}');
      final change = urgent ? due : due.subtract(warning);
      if (end == null || change.isBefore(end!)) end = change;
    }

    for (final task in _countdowns) {
      check('countdown', task.id, task.deadline);
    }
    for (final task in _cycleTasks) {
      check('cycle', task.id, task.nextRunTime);
    }
    return _calendarWindow = (
      start: time,
      end: end,
      count: count,
      hasDueItems: hasDueItems,
      ids: ids,
    );
  }

  Set<String> _calendarAlertIdsAt(DateTime time) => _calendarAt(time).ids;
  Set<String> get calendarAlertIds => _calendarAlertIdsAt(now).toSet();
  bool get hasCalendarAlerts => _calendarAlertIdsAt(now).isNotEmpty;
  bool get hasNewCalendarAlerts => calendarAlertStatus.hasNew;

  ({bool hasAlerts, bool hasNew}) get calendarAlertStatus {
    final ids = _calendarAlertIdsAt(now);
    return (
      hasAlerts: ids.isNotEmpty,
      hasNew: ids.any((id) => !_seenCalendarAlerts.contains(id)),
    );
  }

  Future<void> markCalendarAlertsSeen() async {
    final ids = _calendarAlertIdsAt(now);
    if (setEquals(ids, _seenCalendarAlerts)) return;
    _seenCalendarAlerts = ids;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'calendar_seen_alerts',
      _seenCalendarAlerts.toList(),
    );
    _notifyIfActive();
  }

  final _taskWrite = _WriteQueue();
  Future<void> _saveData([Iterable<_TaskPart> parts = _TaskPart.values]) {
    // 入队前只对变动分区取快照，避免排队期间的编辑改变本次写入内容。
    final sections = <String, String>{
      if (parts.contains(_TaskPart.daily))
        'daily_tasks': jsonEncode(_dailyTasks),
      if (parts.contains(_TaskPart.normal))
        'normal_tasks': jsonEncode(_normalTasks),
      if (parts.contains(_TaskPart.cycles))
        'cycle_tasks': jsonEncode(_cycleTasks),
      if (parts.contains(_TaskPart.collections))
        'collections_data': jsonEncode(_collections),
      if (parts.contains(_TaskPart.countdowns))
        'calendar_countdowns': jsonEncode(_countdowns),
    };
    final hidden = parts.contains(_TaskPart.hidden)
        ? _hiddenTodoCollections.toList()
        : null;
    return _taskWrite.run(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final section in sections.entries) {
        if (prefs.getString(section.key) != section.value &&
            !await prefs.setString(section.key, section.value)) {
          throw StateError('事项保存失败');
        }
      }
      if (hidden != null &&
          !listEquals(prefs.getStringList('hidden_todo_collections'), hidden) &&
          !await prefs.setStringList('hidden_todo_collections', hidden)) {
        throw StateError('隐藏合集保存失败');
      }
    });
  }

  void _tasksChanged(Set<_TaskPart> parts, {bool checkCollections = false}) {
    if (checkCollections && _removeCompletedCollections()) {
      parts = {...parts, ..._collectionRemoval};
    }
    if (parts.contains(_TaskPart.normal)) _checkedNormalCount = null;
    if (parts.contains(_TaskPart.countdowns) ||
        parts.contains(_TaskPart.cycles)) {
      _calendarWindow = null;
    }
    _saveData(parts);
    notifyListeners();
  }

  int? _checkedNormalCount;
  int? _nextExpiryMicros;

  bool _maintainTasks(DateTime now, {bool force = false}) {
    // 导入可替换等长列表，必须清掉旧窗口。写入由导入流程统一等待。
    if (force) _calendarWindow = null;
    final micros = now.microsecondsSinceEpoch;
    final checkNormal =
        force ||
        _checkedNormalCount != _normalTasks.length ||
        (_nextExpiryMicros != null && micros >= _nextExpiryMicros!);
    final checkCalendar = _calendarAt(now).hasDueItems;
    if (!checkNormal && !checkCalendar) return false;

    final changed = <_TaskPart>{};
    if (checkNormal) {
      final before = _normalTasks.length;
      _nextExpiryMicros = null;
      _normalTasks.removeWhere((task) {
        final finished = task.finishedAt;
        if (!task.isCompleted || finished == null) return false;
        final expiry =
            finished.microsecondsSinceEpoch +
            const Duration(days: 7).inMicroseconds;
        if (expiry <= micros) return true;
        if (_nextExpiryMicros == null || expiry < _nextExpiryMicros!) {
          _nextExpiryMicros = expiry;
        }
        return false;
      });
      _checkedNormalCount = _normalTasks.length;
      if (before != _normalTasks.length) changed.add(_TaskPart.normal);
      if (_removeCompletedCollections()) changed.addAll(_collectionRemoval);
    }
    if (checkCalendar) {
      final before = _countdowns.length;
      _countdowns.removeWhere((task) => !task.deadline.isAfter(now));
      if (before != _countdowns.length) changed.add(_TaskPart.countdowns);
      for (final task in _cycleTasks) {
        if (!task.nextRunTime.isAfter(now)) {
          task.nextRunTime = nextOccurrence(task.time, task.frequency, now);
          changed.add(_TaskPart.cycles);
        }
      }
      _calendarWindow = null;
    }
    if (changed.isEmpty) return false;
    if (!force) _saveData(changed);
    return true;
  }

  Future<void> _checkAndResetDailyTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final String lastResetDateStr =
        prefs.getString('last_daily_reset_date') ?? '';
    final todayStr = now.toIso8601String().split('T').first;
    if (lastResetDateStr != todayStr) {
      bool hasChanges = false;
      for (var task in _dailyTasks) {
        if (task.isCompleted) {
          task.isCompleted = false;
          task.finishedAt = null;
          hasChanges = true;
        }
      }
      await prefs.setString('last_daily_reset_date', todayStr);
      if (hasChanges && !_disposed) {
        _tasksChanged({_TaskPart.daily});
      }
    }
  }

  void addCollection(String title) {
    _collections.add(TaskCollection(id: const Uuid().v4(), title: title));
    _tasksChanged({_TaskPart.collections});
  }

  void removeCollection(String collectionId) {
    _normalTasks.removeWhere((task) => task.collectionId == collectionId);
    _collections.removeWhere((c) => c.id == collectionId);
    _hiddenTodoCollections.remove(collectionId);
    _tasksChanged(_collectionRemoval);
  }

  void toggleCollectionFixed(String id) {
    final index = _collections.indexWhere((collection) => collection.id == id);
    if (index < 0) return;
    _collections[index].isFixed = !_collections[index].isFixed;
    _tasksChanged({_TaskPart.collections}, checkCollections: true);
  }

  void renameCollection(String id, String title) {
    final index = _collections.indexWhere((item) => item.id == id);
    final name = title.trim();
    if (index == -1 || name.isEmpty || _collections[index].title == name) {
      return;
    }
    _collections[index].title = name;
    _tasksChanged({_TaskPart.collections});
  }

  // 清空日常打卡 (根据状态)
  void clearDailyTasks({required bool isCompleted}) {
    _dailyTasks.removeWhere((t) => t.isCompleted == isCompleted);
    _tasksChanged({_TaskPart.daily});
  }

  // 删除所有合集及其中的已完成、未完成事项。
  void clearCollections() {
    _normalTasks.removeWhere((task) => task.collectionId != null);
    _collections.clear();
    _hiddenTodoCollections.clear();
    _tasksChanged(_collectionRemoval);
  }

  // 清空散落事项 (根据状态)
  void clearLooseTasks({required bool isCompleted}) {
    _normalTasks.removeWhere(
      (t) => t.collectionId == null && t.isCompleted == isCompleted,
    );
    _tasksChanged({_TaskPart.normal});
  }

  void toggleCollectionExpand(String id) {
    final index = _collections.indexWhere((c) => c.id == id);
    if (index != -1) {
      _collections[index].isExpanded = !_collections[index].isExpanded;
      _tasksChanged({_TaskPart.collections});
    }
  }

  void addNormalTask(
    String title, {
    DateTime? deadline,
    bool deadlineBlue = false,
    String? collectionId,
    List<String> tags = const [],
    int position = 0,
  }) {
    _normalTasks.add(
      TaskItem(
        id: const Uuid().v4(),
        title: title,
        type: TaskType.normal,
        deadline: deadline,
        deadlineBlue: deadlineBlue,
        collectionId: collectionId,
        tags: tags,
        isPinned: position < 0,
        isBottom: position > 0,
      ),
    );
    _tasksChanged({_TaskPart.normal});
  }

  void addDailyTask(String title) {
    _dailyTasks.add(
      TaskItem(id: const Uuid().v4(), title: title, type: TaskType.daily),
    );
    _tasksChanged({_TaskPart.daily});
  }

  void updateTask(
    TaskItem task,
    String newTitle, {
    DateTime? newDeadline,
    bool? deadlineBlue,
    List<String>? newTags,
  }) {
    task.title = newTitle;
    task.deadline = newDeadline;
    if (deadlineBlue != null) task.deadlineBlue = deadlineBlue;
    if (newTags != null) {
      task.tags = newTags;
    }
    _tasksChanged({_TaskPart.of(task)});
  }

  void moveTask(TaskItem task, String? collectionId) {
    if (task.type != TaskType.normal || !_normalTasks.contains(task)) return;
    if (collectionId != null &&
        !_collections.any((c) => c.id == collectionId)) {
      return;
    }
    task.collectionId = collectionId;
    _tasksChanged({_TaskPart.normal}, checkCollections: true);
  }

  void removeTask(TaskItem task) {
    final tasks = task.type == TaskType.daily ? _dailyTasks : _normalTasks;
    if (tasks.remove(task)) _tasksChanged({_TaskPart.of(task)});
  }

  void addCycleTask(
    String title,
    CycleFrequency frequency,
    DateTime time, {
    bool allDay = false,
  }) {
    _cycleTasks.add(
      CycleTask(
        id: const Uuid().v4(),
        title: title,
        frequency: frequency,
        time: time,
        nextRunTime: nextOccurrence(time, frequency, now),
        allDay: allDay,
      ),
    );
    _tasksChanged({_TaskPart.cycles});
  }

  void updateCycleTask(
    CycleTask task,
    String title,
    CycleFrequency frequency,
    DateTime time, {
    required bool allDay,
  }) {
    task.title = title;
    task.frequency = frequency;
    task.time = time;
    task.allDay = allDay;
    task.nextRunTime = nextOccurrence(time, frequency, now);
    _tasksChanged({_TaskPart.cycles});
  }

  void updateCountdown(
    CalendarCountdown task,
    String title,
    DateTime deadline, {
    bool? allDay,
  }) {
    final index = _countdowns.indexWhere((item) => item.id == task.id);
    if (index == -1) return;
    _countdowns[index] = CalendarCountdown(
      id: task.id,
      title: title,
      deadline: deadline,
      allDay: allDay ?? task.allDay,
    );
    _tasksChanged({_TaskPart.countdowns});
  }

  void removeCycleTask(CycleTask task) {
    if (_cycleTasks.remove(task)) _tasksChanged({_TaskPart.cycles});
  }

  DateTime? nearestDeadline(String collectionId) =>
      todoTaskGroups.nearestDeadline(collectionId);

  void completeCollection(String id) {
    final completedAt = now;
    for (final task in _normalTasks.where(
      (t) => t.collectionId == id && !t.isCompleted,
    )) {
      task.isCompleted = true;
      task.finishedAt = completedAt;
    }
    _tasksChanged({_TaskPart.normal}, checkCollections: true);
  }

  void clearCollectionTasks(String id) {
    _normalTasks.removeWhere((t) => t.collectionId == id);
    _tasksChanged({_TaskPart.normal});
  }

  void setTaskPosition(TaskItem task, int position) {
    task.isPinned = position < 0;
    task.isBottom = position > 0;
    _tasksChanged({_TaskPart.of(task)});
  }

  void addCountdown(String title, DateTime deadline, {bool allDay = false}) {
    _countdowns.add(
      CalendarCountdown(
        id: const Uuid().v4(),
        title: title,
        deadline: deadline,
        allDay: allDay,
      ),
    );
    _tasksChanged({_TaskPart.countdowns});
  }

  void removeCountdown(CalendarCountdown task) {
    if (_countdowns.remove(task)) _tasksChanged({_TaskPart.countdowns});
  }

  // Remove completed groups without discarding their completed task history.
  bool _removeCompletedCollections() {
    if (_collections.isEmpty || _normalTasks.isEmpty) return false;
    final allCompleted = <String, bool>{};
    for (final task in _normalTasks) {
      final id = task.collectionId;
      if (id != null) {
        allCompleted[id] = (allCompleted[id] ?? true) && task.isCompleted;
      }
    }
    final completed = {
      for (final c in _collections)
        if (!c.isFixed && allCompleted[c.id] == true) c.id,
    };
    if (completed.isEmpty) return false;
    for (final task in _normalTasks) {
      if (completed.contains(task.collectionId)) task.collectionId = null;
    }
    _collections.removeWhere((collection) => completed.contains(collection.id));
    _hiddenTodoCollections.removeAll(completed);
    return true;
  }

  void toggleTaskCompletion(TaskItem task) {
    task.isCompleted = !task.isCompleted;
    task.finishedAt = task.isCompleted ? now : null;
    _tasksChanged({
      _TaskPart.of(task),
    }, checkCollections: task.type == TaskType.normal);
  }
}
