enum TaskType { daily, normal }

enum CycleFrequency { daily, weekly, monthly, yearly }

class TaskCollection {
  String id;
  String title;
  bool isExpanded;
  bool isFixed;

  TaskCollection({
    required this.id,
    required this.title,
    this.isExpanded = true,
    this.isFixed = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'isExpanded': isExpanded,
    'isFixed': isFixed,
  };

  factory TaskCollection.fromJson(Map<String, dynamic> json) {
    return TaskCollection(
      id: json['id'],
      title: json['title'],
      isExpanded: json['isExpanded'] ?? true,
      isFixed: json['isFixed'] == true,
    );
  }
}

class TaskItem {
  String id;
  String title;
  TaskType type;

  // 事项专用属性
  bool isCompleted;
  DateTime? deadline;
  bool deadlineBlue;
  List<String> tags;
  DateTime? finishedAt;
  bool isPinned;
  bool isBottom;
  DateTime createdAt;
  String? collectionId;

  TaskItem({
    required this.id,
    required this.title,
    required this.type,
    this.isCompleted = false,
    this.deadline,
    this.deadlineBlue = false,
    this.tags = const [],
    this.finishedAt,
    this.isPinned = false,
    this.isBottom = false,
    DateTime? createdAt,
    this.collectionId,
  }) : createdAt = createdAt ?? DateTime.now();

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'type': type == TaskType.daily ? 1 : 2, // 保持已有数据的类型编号
    'isCompleted': isCompleted,
    'deadline': deadline?.toIso8601String(),
    'deadlineBlue': deadlineBlue,
    'tags': tags,
    'finishedAt': finishedAt?.toIso8601String(),
    'isPinned': isPinned,
    'isBottom': isBottom,
    'createdAt': createdAt.toIso8601String(),
    'collectionId': collectionId,
  };

  // The containing list is authoritative for legacy backups with missing or
  // inconsistent type IDs. Future edits must write back to that same list.
  factory TaskItem.fromJson(Map<String, dynamic> json, {TaskType? section}) {
    return TaskItem(
      id: json['id'],
      title: json['title'],
      type: section ?? (json['type'] == 1 ? TaskType.daily : TaskType.normal),
      isCompleted: json['isCompleted'] ?? false,
      deadline: json['deadline'] != null
          ? DateTime.parse(json['deadline'])
          : null,
      deadlineBlue: json['deadlineBlue'] == true,
      tags: List<String>.from(json['tags'] ?? []),
      finishedAt: json['finishedAt'] != null
          ? DateTime.parse(json['finishedAt'])
          : null,
      isPinned: json['isPinned'] ?? false,
      isBottom: json['isBottom'] ?? false,
      createdAt: json['createdAt'] != null
          ? DateTime.parse(json['createdAt'])
          : DateTime.now(),
      collectionId: json['collectionId'],
    );
  }
}

class CycleTask {
  String id;
  String title;
  CycleFrequency frequency;
  DateTime time;
  DateTime nextRunTime;
  bool allDay;

  CycleTask({
    required this.id,
    required this.title,
    required this.frequency,
    required this.time,
    required this.nextRunTime,
    this.allDay = false,
  });

  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'frequency': frequency.index,
    'time': time.toIso8601String(),
    'nextRunTime': nextRunTime.toIso8601String(),
    'allDay': allDay,
  };

  factory CycleTask.fromJson(Map<String, dynamic> json) {
    return CycleTask(
      id: json['id'],
      title: json['title'],
      frequency: CycleFrequency.values[json['frequency']],
      time: DateTime.parse(json['time']),
      nextRunTime: DateTime.parse(json['nextRunTime']),
      allDay: json['allDay'] ?? false,
    );
  }
}

class CalendarCountdown {
  final String id;
  final String title;
  final DateTime deadline;
  final bool allDay;
  CalendarCountdown({
    required this.id,
    required this.title,
    required this.deadline,
    this.allDay = false,
  });
  Map<String, dynamic> toJson() => {
    'id': id,
    'title': title,
    'deadline': deadline.toIso8601String(),
    'allDay': allDay,
  };
  factory CalendarCountdown.fromJson(Map<String, dynamic> json) =>
      CalendarCountdown(
        id: json['id'],
        title: json['title'],
        deadline: DateTime.parse(json['deadline']),
        allDay: json['allDay'] ?? false,
      );
}
