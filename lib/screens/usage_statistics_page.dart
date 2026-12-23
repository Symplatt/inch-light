import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../models/academic_peers.dart';
import '../models/last_time.dart';
import '../providers/app_provider.dart';
import '../utils/journal_sort.dart';

class UsageStatisticsPage extends StatelessWidget {
  const UsageStatisticsPage({super.key, required this.onBack});

  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppProvider>();
    final sections = _statistics(app);
    return Scaffold(
      backgroundColor: const Color(0xFFF7F7F7),
      appBar: AppBar(
        leading: BackButton(onPressed: onBack),
        title: const Text('使用统计'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemCount: sections.length,
            separatorBuilder: (_, _) => const SizedBox(height: 16),
            itemBuilder: (context, index) =>
                _StatisticsCard(section: sections[index]),
          ),
        ),
      ),
    );
  }
}

class _StatisticsSection {
  const _StatisticsSection(this.title, this.values);

  final String title;
  final List<(String, String)> values;
}

Map<String, int> _countsBy<T>(Iterable<T> items, String Function(T) keyOf) {
  final counts = <String, int>{};
  for (final item in items) {
    final key = keyOf(item);
    counts[key] = (counts[key] ?? 0) + 1;
  }
  return counts;
}

// Derive totals from the current data. No persisted counters to migrate or
// synchronize when the user imports a backup, deletes or restores items.
List<_StatisticsSection> _statistics(AppProvider app) {
  final total = app.dailyTasks.length + app.normalTasks.length;
  final completed = app.dailyTasks
      .followedBy(app.normalTasks)
      .where((item) => item.isCompleted)
      .length;
  final notes = app.journalStatistics;
  final lastItems = app.lastTime.items;
  final categories = _countsBy(lastItems, (item) => item.category);
  final peers = app.academicPeers.peers;
  final degrees = _countsBy(peers, (peer) => peer.profile.degree);

  final menus = app.meals.menus;
  var dishes = 0;
  var eaten = 0;
  for (final menu in menus) {
    dishes += menu.dishes.length;
    for (final dish in menu.dishes) {
      eaten += dish.eaten.length;
    }
  }

  final logs = app.workLog.days.values;
  final columns = _countsBy(logs.expand((day) => day), (item) => item.columnId);
  final lists = app.restaurants.lists;
  var restaurants = 0;
  var recommendations = 0;
  for (final list in lists) {
    restaurants += list.restaurants.length;
    for (final restaurant in list.restaurants) {
      recommendations += restaurant.dishes.length;
    }
  }

  final toolSections = sortedByJournalName<_StatisticsSection>([
    _StatisticsSection('吃什么', [
      ('菜单', '${menus.length}'),
      ('菜品', '$dishes'),
      ('食用记录', '$eaten'),
    ]),
    _StatisticsSection('工作日志', [
      ('有内容的天数', '${logs.where((day) => day.isNotEmpty).length}'),
      ('事项', '${logs.fold<int>(0, (sum, day) => sum + day.length)}'),
      for (final column in app.workLog.columns)
        (column.name, '${columns[column.id] ?? 0}'),
    ]),
    _projectStatistics(app),
    _StatisticsSection('上一次', [
      ('事项', '${lastItems.length}'),
      ('已设周期', '${lastItems.where((item) => item.period != null).length}'),
      for (final category in lastTimeCategories)
        (category, '${categories[category] ?? 0}'),
    ]),
    _StatisticsSection('我的同门', [
      ('人数', '${peers.length}'),
      for (final degree in academicDegrees) (degree, '${degrees[degree] ?? 0}'),
    ]),
    _StatisticsSection('盘飧记', [
      ('名单', '${lists.length}'),
      ('饭店', '$restaurants'),
      ('菜品', '$recommendations'),
    ]),
  ], (section) => section.title);
  return [
    _StatisticsSection('待办', [
      ('事项', '$total'),
      ('日常事项', '${app.dailyTasks.length}'),
      ('普通事项', '${app.normalTasks.length}'),
      ('已完成', '$completed'),
      ('未完成', '${total - completed}'),
      (
        '当前完成率',
        total == 0 ? '—' : '${(completed * 100 / total).toStringAsFixed(1)}%',
      ),
      ('合集', '${app.collections.length}'),
    ]),
    _StatisticsSection('记录', [
      ('笔记', '${notes.entries}'),
      ('合集', '${notes.collections}'),
      ('正文字数', '${notes.words}'),
      ('标签种数', '${notes.tags}'),
    ]),
    _StatisticsSection('时历', [
      ('倒计时', '${app.countdownCount}'),
      ('周期事项', '${app.cycleTasks.length}'),
    ]),
    ...toolSections,
  ];
}

_StatisticsSection _projectStatistics(AppProvider app) {
  final projects = app.projectUpdates.projects;
  var updates = 0;
  var completed = 0;
  var modules = 0;
  var children = 0;
  var items = 0;
  for (final project in projects) {
    updates += project.updates.length;
    modules += project.modules.length;
    for (final update in project.updates) {
      if (update.completed) completed++;
      items += update.items.length;
    }
    for (final module in project.modules) {
      children += module.children.length;
    }
  }
  return _StatisticsSection('歪脖扣腚', [
    ('项目', '${projects.length}'),
    ('更新记录', '$updates'),
    ('已完成更新', '$completed'),
    ('模块', '$modules'),
    ('子模块', '$children'),
    ('分组事项', '$items'),
  ]);
}

class _StatisticsCard extends StatelessWidget {
  const _StatisticsCard({required this.section});

  final _StatisticsSection section;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      border: Border.all(color: const Color(0xFFE4E4E4)),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            section.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w400),
          ),
          const SizedBox(height: 12),
          for (var index = 0; index < section.values.length; index++) ...[
            if (index > 0) const Divider(height: 1, color: Color(0xFFEEEEEE)),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Expanded(
                    child: Text(
                      section.values[index].$1,
                      style: const TextStyle(
                        fontSize: 14,
                        color: Color(0xFF606060),
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Text(
                    section.values[index].$2,
                    textAlign: TextAlign.right,
                    style: const TextStyle(
                      fontSize: 16,
                      color: Color(0xFF252525),
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}
