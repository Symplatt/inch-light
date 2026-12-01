import 'task_model.dart';

/// A snapshot for one list build. Tasks themselves remain editable in the provider.
class TodoTaskGroups {
  TodoTaskGroups(Iterable<TaskItem> tasks) {
    for (final task in tasks) {
      final id = task.collectionId;
      (_tasks[id] ??= []).add(task);
      final deadline = task.deadline;
      if (id == null || task.isCompleted || deadline == null) continue;
      final previous = _deadlines[id];
      if (previous == null || deadline.isBefore(previous)) {
        _deadlines[id] = deadline;
      }
    }
  }

  final _tasks = <String?, List<TaskItem>>{};
  final _deadlines = <String, DateTime>{};

  DateTime? nearestDeadline(String collectionId) => _deadlines[collectionId];

  // Keep the user's collection order within each deadline group.
  List<TaskCollection> orderCollections(List<TaskCollection> collections) => [
    for (final c in collections)
      if (_deadlines.containsKey(c.id)) c,
    for (final c in collections)
      if (!_deadlines.containsKey(c.id)) c,
  ];

  List<TaskItem> tasksIn(String? collectionId, {required bool isCompleted}) {
    final tasks = _tasks[collectionId];
    if (tasks == null) return [];
    return tasks.where((t) => t.isCompleted == isCompleted).toList()
      ..sort(_compare);
  }

  static int _compare(TaskItem a, TaskItem b) {
    if (a.isPinned != b.isPinned) return a.isPinned ? -1 : 1;
    if (a.isBottom != b.isBottom) return a.isBottom ? 1 : -1;
    final aDeadline = a.deadline;
    final bDeadline = b.deadline;
    if (aDeadline == null && bDeadline == null) {
      return a.createdAt.compareTo(b.createdAt);
    }
    if (aDeadline == null) return 1;
    if (bDeadline == null) return -1;
    return aDeadline.compareTo(bDeadline);
  }
}
