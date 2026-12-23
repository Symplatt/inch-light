/// Log dates follow local calendar days, with the boundary at 04:00.
DateTime workLogDay(DateTime now) =>
    DateTime(now.year, now.month, now.day - (now.hour < 4 ? 1 : 0));

String workLogDateKey(DateTime date) =>
    '${date.year.toString().padLeft(4, '0')}-'
    '${date.month.toString().padLeft(2, '0')}-'
    '${date.day.toString().padLeft(2, '0')}';

class WorkLogColumn {
  const WorkLogColumn({required this.id, required this.name});
  final String id;
  final String name;

  bool get isFixed =>
      const {'study', 'work', 'other'}.contains(id) ||
      const {'学习', '工作', '其他'}.contains(name);

  Map<String, dynamic> toJson() => {'id': id, 'name': name};

  factory WorkLogColumn.fromJson(Map<String, dynamic> json) {
    final id = json['id'] as String;
    final name = json['name'] as String;
    if (id.isEmpty || name.trim().isEmpty) {
      throw const FormatException('Invalid work log column');
    }
    return WorkLogColumn(id: id, name: name);
  }
}

class WorkLogItem {
  const WorkLogItem({
    required this.id,
    required this.columnId,
    required this.text,
  });
  final String id;
  final String columnId;
  final String text;

  WorkLogItem withColumn(String value) =>
      WorkLogItem(id: id, columnId: value, text: text);

  Map<String, dynamic> toJson() => {
    'id': id,
    'columnId': columnId,
    'text': text,
  };

  factory WorkLogItem.fromJson(Map<String, dynamic> json) {
    final item = WorkLogItem(
      id: json['id'] as String,
      columnId: json['columnId'] as String,
      text: json['text'] as String,
    );
    if (item.id.isEmpty || item.text.trim().isEmpty) {
      throw const FormatException('Invalid work log item');
    }
    return item;
  }
}

class WorkLogData {
  static const defaultColumns = [
    WorkLogColumn(id: 'study', name: '学习'),
    WorkLogColumn(id: 'work', name: '工作'),
    WorkLogColumn(id: 'other', name: '其他'),
  ];

  factory WorkLogData({
    required List<WorkLogColumn> columns,
    required Map<String, List<WorkLogItem>> days,
  }) {
    // Normalize old data and imported backups through the same migration.
    final normalized = columns.where((c) => c.id != 'skill').toList();
    final migrateSkill = normalized.length != columns.length;
    for (final column in defaultColumns) {
      if (!normalized.any((c) => c.id == column.id || c.name == column.name)) {
        normalized.add(column);
      }
    }
    final study = normalized.firstWhere(
      (c) => c.id == 'study' || c.name == '学习',
    );
    return WorkLogData._(
      columns: List.unmodifiable(normalized),
      days: Map.unmodifiable({
        for (final day in days.entries)
          day.key: List<WorkLogItem>.unmodifiable(
            migrateSkill
                ? day.value.map(
                    (item) => item.columnId == 'skill'
                        ? item.withColumn(study.id)
                        : item,
                  )
                : day.value,
          ),
      }),
    );
  }

  // Internal edits can share previously frozen columns and unaffected days.
  WorkLogData._({required this.columns, required this.days});

  factory WorkLogData.empty() =>
      WorkLogData(columns: defaultColumns, days: const {});

  final List<WorkLogColumn> columns;
  // Empty dates are derived by the UI, so daily cards also appear after offline use.
  final Map<String, List<WorkLogItem>> days;

  WorkLogData _withColumns(List<WorkLogColumn> next) =>
      WorkLogData._(columns: List.unmodifiable(next), days: days);

  /// Replace only the changed days. An empty list removes the date.
  WorkLogData withDayChanges(Map<String, List<WorkLogItem>> changes) {
    if (changes.isEmpty) return this;
    final next = {...days};
    for (final entry in changes.entries) {
      if (entry.value.isEmpty) {
        next.remove(entry.key);
      } else {
        next[entry.key] = List.unmodifiable(entry.value);
      }
    }
    return WorkLogData._(columns: columns, days: Map.unmodifiable(next));
  }

  WorkLogData addColumn(WorkLogColumn column) {
    if (columns.any(
      (c) => c.name.trim().toLowerCase() == column.name.trim().toLowerCase(),
    )) {
      throw StateError('栏目名称已存在');
    }
    final next = [...columns];
    // Keep Other last by default while respecting an explicitly reordered list.
    final otherIsLast =
        next.isNotEmpty && (next.last.id == 'other' || next.last.name == '其他');
    next.insert(otherIsLast ? next.length - 1 : next.length, column);
    if (column.id == 'skill') return WorkLogData(columns: next, days: days);
    return _withColumns(next);
  }

  WorkLogData renameColumn(String id, String name) {
    final column = columns.firstWhere((c) => c.id == id);
    if (column.isFixed) throw StateError('基础栏目不可改名');
    final trimmed = name.trim();
    if (trimmed.isEmpty) throw StateError('请输入栏目名称');
    if (columns.any(
      (c) => c.id != id && c.name.toLowerCase() == trimmed.toLowerCase(),
    )) {
      throw StateError('栏目名称已存在');
    }
    return _withColumns(
      columns
          .map((c) => c.id == id ? WorkLogColumn(id: id, name: trimmed) : c)
          .toList(),
    );
  }

  WorkLogData removeColumn(String id) {
    final column = columns.firstWhere((c) => c.id == id);
    if (column.isFixed) throw StateError('固定栏目不可删除');
    final other = columns.firstWhere((c) => c.id == 'other' || c.name == '其他');
    final changes = <String, List<WorkLogItem>>{};
    for (final day in days.entries) {
      if (!day.value.any((item) => item.columnId == id)) continue;
      changes[day.key] = [
        for (final item in day.value)
          item.columnId == id ? item.withColumn(other.id) : item,
      ];
    }
    final next = columns.where((c) => c.id != id).toList();
    return withDayChanges(changes)._withColumns(next);
  }

  WorkLogData moveColumn(String id, String? beforeId) {
    final next = [...columns];
    final index = next.indexWhere((c) => c.id == id);
    if (index < 0) return this;
    final moving = next.removeAt(index);
    final target = next.indexWhere((c) => c.id == beforeId);
    next.insert(target < 0 ? next.length : target, moving);
    return _withColumns(next);
  }

  WorkLogData saveItem(String day, WorkLogItem item) {
    if (!columns.any((c) => c.id == item.columnId)) throw StateError('栏目不存在');
    final items = [...?days[day]];
    final index = items.indexWhere((e) => e.id == item.id);
    if (index < 0) {
      items.add(item);
    } else {
      items[index] = item;
    }
    return withDayChanges({day: items});
  }

  WorkLogData removeItem(String day, String id) {
    final items = [...?days[day]]..removeWhere((e) => e.id == id);
    return withDayChanges({day: items});
  }

  Map<String, dynamic> toJson() => {
    'columns': columns.map((c) => c.toJson()).toList(),
    'days': {
      for (final day in days.entries)
        day.key: day.value.map((e) => e.toJson()).toList(),
    },
  };

  factory WorkLogData.fromJson(Map<String, dynamic> json) {
    final columns = (json['columns'] as List)
        .map((e) => WorkLogColumn.fromJson(Map<String, dynamic>.from(e)))
        .toList();
    final columnIds = columns.map((c) => c.id).toSet();
    if (columns.isEmpty ||
        columnIds.length != columns.length ||
        columns.map((c) => c.name.trim().toLowerCase()).toSet().length !=
            columns.length) {
      throw const FormatException('Invalid work log columns');
    }
    final ids = <String>{};
    final days = <String, List<WorkLogItem>>{};
    for (final day in (json['days'] as Map).entries) {
      final key = day.key as String;
      if (workLogDateKey(DateTime.parse(key)) != key) {
        throw const FormatException('Invalid work log date');
      }
      days[key] = (day.value as List).map((raw) {
        final item = WorkLogItem.fromJson(Map<String, dynamic>.from(raw));
        if (!columnIds.contains(item.columnId) || !ids.add(item.id)) {
          throw const FormatException('Invalid work log item reference');
        }
        return item;
      }).toList();
    }
    return WorkLogData(columns: columns, days: days);
  }
}
