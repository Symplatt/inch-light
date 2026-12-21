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
    final tasks = [...app.dailyTasks, ...app.normalTasks];
    final completedTasks = tasks.where((item) => item.isCompleted).length;
    final notes = app.journalEntries;
    final dishes = app.meals.menus.expand((menu) => menu.dishes).toList();
    final logs = app.workLog.days.values.expand((items) => items).toList();
    final projects = app.projectUpdates.projects;
    final updates = projects.expand((project) => project.updates).toList();
    final modules = projects.expand((project) => project.modules).toList();
    final lastItems = app.lastTime.items;
    final peers = app.academicPeers.peers;
    final restaurantLists = app.restaurants.lists;
    final restaurants = restaurantLists
        .expand((list) => list.restaurants)
        .toList();
    // These are current stored records, not lifetime activity counters. No new
    // telemetry or persistence is needed, so importing/deleting data stays exact.
    final toolSections = sortedByJournalName<_StatisticsSection>([
      _StatisticsSection('吃什么', [
        ('菜单', '${app.meals.menus.length}'),
        ('菜品', '${dishes.length}'),
        (
          '食用记录',
          '${dishes.fold<int>(0, (sum, dish) => sum + dish.eaten.length)}',
        ),
      ]),
      _StatisticsSection('工作日志', [
        (
          '有内容的天数',
          '${app.workLog.days.values.where((items) => items.isNotEmpty).length}',
        ),
        ('事项', '${logs.length}'),
        for (final column in app.workLog.columns)
          (
            column.name,
            '${logs.where((item) => item.columnId == column.id).length}',
          ),
      ]),
      _StatisticsSection('歪脖扣腚', [
        ('项目', '${projects.length}'),
        ('更新记录', '${updates.length}'),
        ('已完成更新', '${updates.where((update) => update.completed).length}'),
        ('模块', '${modules.length}'),
        (
          '子模块',
          '${modules.fold<int>(0, (sum, module) => sum + module.children.length)}',
        ),
        (
          '分组事项',
          '${updates.fold<int>(0, (sum, update) => sum + update.items.length)}',
        ),
      ]),
      _StatisticsSection('上一次', [
        ('事项', '${lastItems.length}'),
        ('已设周期', '${lastItems.where((item) => item.period != null).length}'),
        for (final category in lastTimeCategories)
          (
            category,
            '${lastItems.where((item) => item.category == category).length}',
          ),
      ]),
      _StatisticsSection('我的同门', [
        ('人数', '${peers.length}'),
        for (final degree in academicDegrees)
          (
            degree,
            '${peers.where((peer) => peer.profile.degree == degree).length}',
          ),
      ]),
      _StatisticsSection('盘飧记', [
        ('名单', '${restaurantLists.length}'),
        ('饭店', '${restaurants.length}'),
        (
          '菜品',
          '${restaurants.fold<int>(0, (sum, restaurant) => sum + restaurant.dishes.length)}',
        ),
      ]),
    ], (section) => section.title);
    final sections = [
      _StatisticsSection('待办', [
        ('事项', '${tasks.length}'),
        ('日常事项', '${app.dailyTasks.length}'),
        ('普通事项', '${app.normalTasks.length}'),
        ('已完成', '$completedTasks'),
        ('未完成', '${tasks.length - completedTasks}'),
        (
          '当前完成率',
          tasks.isEmpty
              ? '—'
              : '${(completedTasks * 100 / tasks.length).toStringAsFixed(1)}%',
        ),
        ('合集', '${app.collections.length}'),
      ]),
      _StatisticsSection('记录', [
        ('笔记', '${notes.length}'),
        ('合集', '${app.journalCollections.length}'),
        ('正文字数', '${notes.fold<int>(0, (sum, note) => sum + note.wordCount)}'),
        ('标签种数', '${notes.expand((note) => note.tags).toSet().length}'),
      ]),
      _StatisticsSection('时历', [
        ('倒计时', '${app.countdowns.length}'),
        ('周期事项', '${app.cycleTasks.length}'),
      ]),
      ...toolSections,
    ];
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
