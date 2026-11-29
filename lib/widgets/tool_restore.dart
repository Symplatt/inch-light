import 'package:flutter/material.dart';
import 'app_dialog.dart';

Future<void> restoreToolItems(
  BuildContext context, {
  required int count,
  required String noun,
  required Future<int> Function() restore,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (ctx) => AppAlertDialog(
      title: Text('恢复最近删除的$noun？'),
      content: Text('恢复过去一分钟内滑动删除的 $count 条$noun，已超过一分钟的不会恢复。'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('取消'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('恢复'),
        ),
      ],
    ),
  );
  if (confirmed != true) return;
  String message;
  try {
    final restored = await restore();
    message = restored == 0 ? '可恢复的$noun已超过一分钟' : '已恢复 $restored 条$noun';
  } catch (_) {
    message = '恢复失败，请重试';
  }
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(SnackBar(content: Text(message)));
}
