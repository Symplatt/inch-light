part of 'app_provider.dart';

enum TodoSection {
  daily('日常打卡'),
  collections('事项合集'),
  loose('零散事项');

  const TodoSection(this.label);
  final String label;
}

mixin _TaskCalendarState on _ProviderState {
  final List<TaskItem> _dailyTasks = [];
  final List<TaskItem> _normalTasks = [];
  final List<CycleTask> _cycleTasks = [];
  List<TaskCollection> _collections = [];
  Set<String> _hiddenTodoCollections = {};
  bool isTodoCollectionVisible(String id) =>
      !_hiddenTodoCollections.contains(id);

  Future<void> setVisibleTodoCollections(Set<String> ids) async {
    final hidden = _collections
        .where((c) => !ids.contains(c.id))
        .map((c) => c.id)
        .toSet();
    _hiddenTodoCollections = hidden;
    await _saveData();
    notifyListeners();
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

  Set<String> get calendarAlertIds => _calendarAlertIdsAt(now);

  Set<String> _calendarAlertIdsAt(DateTime time) {
    bool urgent(DateTime due) =>
        due.isAfter(time) && due.difference(time) <= const Duration(hours: 24);
    return {
      for (final task in _countdowns)
        if (urgent(task.deadline))
          'countdown:${task.id}:${task.deadline.millisecondsSinceEpoch}',
      for (final task in _cycleTasks)
        if (urgent(task.nextRunTime))
          'cycle:${task.id}:${task.nextRunTime.millisecondsSinceEpoch}',
    };
  }

  bool get hasCalendarAlerts => calendarAlertIds.isNotEmpty;
  bool get hasNewCalendarAlerts => calendarAlertStatus.hasNew;

  ({bool hasAlerts, bool hasNew}) get calendarAlertStatus {
    final ids = calendarAlertIds;
    return (
      hasAlerts: ids.isNotEmpty,
      hasNew: ids.any((id) => !_seenCalendarAlerts.contains(id)),
    );
  }

  Future<void> markCalendarAlertsSeen() async {
    _seenCalendarAlerts = calendarAlertIds;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      'calendar_seen_alerts',
      _seenCalendarAlerts.toList(),
    );
    notifyListeners();
  }

  final _taskWrite = _WriteQueue();
  Future<void> _saveData() {
    String encode(List<dynamic> list) =>
        json.encode(list.map((e) => e.toJson()).toList());
    // Capture once before awaiting. Later edits queue behind this snapshot and
    // unchanged sections avoid a platform-channel/disk write altogether.
    final sections = {
      'daily_tasks': encode(_dailyTasks),
      'normal_tasks': encode(_normalTasks),
      'cycle_tasks': encode(_cycleTasks),
      'collections_data': encode(_collections),
      'calendar_countdowns': encode(_countdowns),
    };
    final hidden = _hiddenTodoCollections.toList();
    return _taskWrite.run(() async {
      final prefs = await SharedPreferences.getInstance();
      for (final section in sections.entries) {
        if (prefs.getString(section.key) != section.value &&
            !await prefs.setString(section.key, section.value)) {
          throw StateError('事项保存失败');
        }
      }
      if (!listEquals(prefs.getStringList('hidden_todo_collections'), hidden) &&
          !await prefs.setStringList('hidden_todo_collections', hidden)) {
        throw StateError('隐藏合集保存失败');
      }
    });
  }

  Future<void> _checkAndResetDailyTasks() async {
    final prefs = await SharedPreferences.getInstance();
    final String lastResetDateStr =
        prefs.getString('last_daily_reset_date') ?? '';
    final String todayStr = DateTime.now().toIso8601String().split('T')[0];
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
        notifyListeners();
        _saveData();
      }
    }
  }

  void addCollection(String title) {
    _collections.add(TaskCollection(id: const Uuid().v4(), title: title));
    _saveData();
    notifyListeners();
  }

  void removeCollection(String collectionId) {
    _normalTasks.removeWhere((task) => task.collectionId == collectionId);
    _collections.removeWhere((c) => c.id == collectionId);
    _saveData();
    notifyListeners();
  }

  void toggleCollectionFixed(String id) {
    final index = _collections.indexWhere((collection) => collection.id == id);
    if (index < 0) return;
    _collections[index].isFixed = !_collections[index].isFixed;
    _removeCompletedCollections();
    _saveData();
    notifyListeners();
  }

  void renameCollection(String id, String title) {
    final index = _collections.indexWhere((item) => item.id == id);
    if (index == -1 || title.trim().isEmpty) return;
    _collections[index].title = title.trim();
    _saveData();
    notifyListeners();
  }

  // 清空日常打卡 (根据状态)
  void clearDailyTasks({required bool isCompleted}) {
    _dailyTasks.removeWhere((t) => t.isCompleted == isCompleted);
    _saveData();
    notifyListeners();
  }

  // 删除所有合集及其中的已完成、未完成事项。
  void clearCollections() {
    _normalTasks.removeWhere((task) => task.collectionId != null);
    _collections.clear();
    _saveData();
    notifyListeners();
  }

  // 清空散落事项 (根据状态)
  void clearLooseTasks({required bool isCompleted}) {
    // 注意：只删除 loose tasks (collectionId == null)，且符合状态的
    _normalTasks.removeWhere(
      (t) => t.collectionId == null && t.isCompleted == isCompleted,
    );
    _saveData();
    notifyListeners();
  }

  void toggleCollectionExpand(String id) {
    final index = _collections.indexWhere((c) => c.id == id);
    if (index != -1) {
      _collections[index].isExpanded = !_collections[index].isExpanded;
      _saveData();
      notifyListeners();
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
    _saveData();
    notifyListeners();
  }

  void addDailyTask(String title) {
    _dailyTasks.add(
      TaskItem(id: const Uuid().v4(), title: title, type: TaskType.daily),
    );
    _saveData();
    notifyListeners();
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
    _saveData();
    notifyListeners();
  }

  void moveTask(TaskItem task, String? collectionId) {
    if (task.type != TaskType.normal || !_normalTasks.contains(task)) return;
    if (collectionId != null &&
        !_collections.any((c) => c.id == collectionId)) {
      return;
    }
    task.collectionId = collectionId;
    _removeCompletedCollections();
    _saveData();
    notifyListeners();
  }

  void removeTask(TaskItem task) {
    if (task.type == TaskType.daily) _dailyTasks.remove(task);
    if (task.type == TaskType.normal) _normalTasks.remove(task);
    _saveData();
    notifyListeners();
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
        nextRunTime: nextOccurrence(time, frequency, DateTime.now()),
        allDay: allDay,
      ),
    );
    _saveData();
    notifyListeners();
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
    task.nextRunTime = nextOccurrence(time, frequency, DateTime.now());
    _saveData();
    notifyListeners();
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
    _saveData();
    notifyListeners();
  }

  void removeCycleTask(CycleTask task) {
    _cycleTasks.remove(task);
    _saveData();
    notifyListeners();
  }

  DateTime? nearestDeadline(String collectionId) =>
      todoTaskGroups.nearestDeadline(collectionId);

  void completeCollection(String id) {
    final now = DateTime.now();
    for (final task in _normalTasks.where(
      (t) => t.collectionId == id && !t.isCompleted,
    )) {
      task.isCompleted = true;
      task.finishedAt = now;
    }
    _removeCompletedCollections();
    _saveData();
    notifyListeners();
  }

  void clearCollectionTasks(String id) {
    _normalTasks.removeWhere((t) => t.collectionId == id);
    _saveData();
    notifyListeners();
  }

  void setTaskPosition(TaskItem task, int position) {
    task.isPinned = position < 0;
    task.isBottom = position > 0;
    _saveData();
    notifyListeners();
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
    _saveData();
    notifyListeners();
  }

  void removeCountdown(CalendarCountdown task) {
    _countdowns.remove(task);
    _saveData();
    notifyListeners();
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
    task.finishedAt = task.isCompleted ? DateTime.now() : null;
    _removeCompletedCollections();
    _saveData();
    notifyListeners();
  }
}
