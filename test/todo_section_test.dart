import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:inch_light/main.dart';
import 'package:inch_light/providers/app_provider.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets(
    'Daily check-ins use the same rows as loose tasks without bulk delete',
    (tester) async {
      final provider = AppProvider();
      await tester.runAsync(() => provider.ready);
      provider.addCollection('保留合集');
      provider.addNormalTask('零散');
      provider.addDailyTask('已完成日常');
      provider.toggleTaskCompletion(provider.dailyTasks.single);
      provider.addDailyTask('日常');
      await tester.pumpWidget(
        ChangeNotifierProvider.value(value: provider, child: const MyApp()),
      );
      await tester.pumpAndSettle();
      Finder rowFor(String title) =>
          find.ancestor(of: find.text(title), matching: find.byType(ListTile));
      expect(find.text('日常打卡'), findsOneWidget);
      expect(find.byIcon(Icons.delete_sweep), findsNothing);
      final dailyRow = tester.getRect(rowFor('日常'));
      final looseRow = tester.getRect(rowFor('零散'));
      expect(dailyRow.left, looseRow.left);
      expect(dailyRow.size, looseRow.size);
      await tester.tap(find.byTooltip('查看已完成'));
      await tester.pumpAndSettle();
      expect(find.text('日常打卡'), findsOneWidget);
      expect(rowFor('已完成日常'), findsOneWidget);
      expect(find.byIcon(Icons.delete_sweep), findsNothing);
      await tester.tap(find.text('设置').last);
      await tester.pumpAndSettle();
      expect(find.text('事项顺序'), findsOneWidget);
      await tester.drag(find.byType(ListView).last, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(find.text('导出备份'), findsOneWidget);
      expect(find.text('粘贴导入'), findsOneWidget);
      for (final label in ['本地备份', '每日自动备份', '读取本地备份']) {
        expect(find.text(label), findsNothing);
      }
      await tester.pumpWidget(const SizedBox());
      provider.dispose();
    },
  );

  test(
    'Withdrawn backup cache is removed while live data is retained',
    () async {
      final tasks = jsonEncode([
        {'id': 'live-task', 'title': '保留事项', 'type': 2},
      ]);
      SharedPreferences.setMockInitialValues({
        'normal_tasks': tasks,
        'local_backup_snapshot': '{"normal_tasks":[]}',
        'loose_tasks_first': false,
      });
      final provider = AppProvider();
      await provider.ready;
      addTearDown(provider.dispose);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('local_backup_snapshot'), isFalse);
      expect(prefs.getString('normal_tasks'), tasks);
      expect(provider.normalTasks.single.id, 'live-task');
      expect(provider.looseTasksFirst, isFalse);
    },
  );
}
