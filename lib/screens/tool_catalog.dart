import 'package:flutter/material.dart';

import '../utils/journal_sort.dart';
import '../widgets/tool_icon.dart';
import 'academic_peers_page.dart';
import 'last_time_page.dart';
import 'meal_page.dart';
import 'project_updates_page.dart';
import 'restaurant_page.dart';
import 'usage_statistics_page.dart';
import 'work_log_page.dart';

enum AppTool {
  meals('meals', '吃什么', ToolIcon.meals, MealPage.new),
  workLog('work_log', '工作日志', ToolIcon.workLog, WorkLogPage.new),
  projectUpdates(
    'project_updates',
    '歪脖扣腚',
    ToolIcon.projectUpdates,
    ProjectUpdatesPage.new,
  ),
  academicPeers(
    'academic_peers',
    '我的同门',
    ToolIcon.academicPeers,
    AcademicPeersPage.new,
  ),
  lastTime('last_time', '上一次', ToolIcon.lastTime, LastTimePage.new),
  restaurantRecords(
    'restaurant_records',
    '盘飧记',
    Icon(Icons.restaurant_menu_rounded, size: 32, color: Color(0xFF454545)),
    RestaurantPage.new,
  ),
  usageStatistics(
    'usage_statistics',
    '使用统计',
    Icon(Icons.bar_chart_rounded, size: 32, color: Color(0xFF454545)),
    UsageStatisticsPage.new,
  );

  const AppTool(this.id, this.label, this.icon, this.buildPage);

  final String id;
  final String label;
  final Widget icon;
  final Widget Function({required VoidCallback onBack}) buildPage;

  static final sorted = List<AppTool>.unmodifiable(
    sortedByJournalName(values, (tool) => tool.label),
  );

  static AppTool? fromId(String? id) =>
      values.where((tool) => tool.id == id).firstOrNull;
}
