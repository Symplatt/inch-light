import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../constants/app_colors.dart';
import '../providers/app_provider.dart';
import '../utils/clipboard.dart';
import '../utils/platform_channels.dart';
import '../widgets/app_dialog.dart';
import '../widgets/section_heading.dart';
import '../widgets/shortcut_guide_dialog.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});
  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const _version = '3.27.5';
  static const _buildNumber = 183;
  static const _orderCircleSize = 14.0;
  static const _orderLabelStyle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w400,
  );
  bool _busy = false;
  final _pendingOrder = <TodoSection>[];

  void _rankSection(AppProvider provider, TodoSection section) {
    if (_pendingOrder.length == 2 && _pendingOrder.last == section) {
      setState(() => _pendingOrder.removeAt(0));
      return;
    }
    if (_pendingOrder.contains(section)) return;
    setState(() {
      _pendingOrder.add(section);
      if (_pendingOrder.length == TodoSection.values.length) {
        provider.setTodoOrder(List.of(_pendingOrder));
        _pendingOrder.clear();
      }
    });
  }

  Widget _todoOrderOptions(AppProvider provider) {
    final order = _pendingOrder.isEmpty && provider.hasTodoOrder
        ? provider.todoOrder
        : _pendingOrder;
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: constraints.maxWidth),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              spacing: 6,
              children: [
                for (final section in TodoSection.values)
                  InkWell(
                    key: ValueKey('todo-order-${section.name}'),
                    onTap: () => _rankSection(provider, section),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 48),
                      child: Row(
                        children: [
                          Container(
                            width: _orderCircleSize,
                            height: _orderCircleSize,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: order.contains(section)
                                  ? Colors.black
                                  : null,
                              border: Border.all(
                                color: order.contains(section)
                                    ? Colors.black
                                    : AppColors.textGrey,
                                width: 1.2,
                              ),
                            ),
                            child: order.contains(section)
                                ? Text(
                                    '${order.indexOf(section) + 1}',
                                    textScaler: TextScaler.noScaling,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 10,
                                      height: 1,
                                    ),
                                  )
                                : null,
                          ),
                          const SizedBox(width: 8),
                          Text(section.label, style: _orderLabelStyle),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  static final _infoButtonStyle = TextButton.styleFrom(
    overlayColor: Colors.transparent,
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
    minimumSize: Size.zero,
    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400),
  );

  void _showMessage(BuildContext context, String message) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1500),
        ),
      );
  }

  Future<void> _exportData(BuildContext context, AppProvider provider) async {
    final data = provider.exportData();
    try {
      await copyText(data);
    } catch (_) {
      if (context.mounted) _showMessage(context, '复制失败，请重试');
      return;
    }
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      if (context.mounted) _showMessage(context, '数据已复制');
      return;
    }
    try {
      final path = await AppChannels.dataExport.invokeMethod<String>(
        'exportData',
        {'data': data},
      );
      if (context.mounted) {
        _showMessage(context, path == null ? '已复制；文件未保存，请重试' : '已复制并保存到 $path');
      }
    } on PlatformException catch (error) {
      if (context.mounted) {
        _showMessage(context, '已复制；${error.message ?? '文件未保存，请重试'}');
      }
    } catch (_) {
      if (context.mounted) _showMessage(context, '已复制；文件未保存，请重试');
    }
  }

  Future<void> _readImport({required bool file}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
    });
    try {
      final text = file
          ? await AppChannels.dataExport.invokeMethod<String>('importFile')
          : (await Clipboard.getData(Clipboard.kTextPlain))?.text;
      if (!mounted) return;
      if (text == null || text.trim().isEmpty) {
        if (!file) _showMessage(context, '剪贴板为空');
      } else {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => AppAlertDialog(
            title: const Text('导入备份'),
            content: const Text('将覆盖备份中包含的数据，请先导出当前数据。'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: const Text('取消'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                child: const Text(
                  '确认导入',
                  style: TextStyle(color: AppColors.danger),
                ),
              ),
            ],
          ),
        );
        if (confirmed == true && mounted) {
          await _confirmImport(context.read<AppProvider>(), text);
        }
      }
    } catch (_) {
      if (mounted) _showMessage(context, file ? '文件读取失败，请重试' : '剪贴板读取失败，请重试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmImport(AppProvider provider, String text) async {
    try {
      final success = await provider.importData(text);
      if (mounted) {
        _showMessage(context, success ? '导入成功' : '数据格式错误');
      }
    } catch (_) {
      if (mounted) _showMessage(context, '导入失败，请重试');
    }
  }

  Widget _dataAction(
    IconData icon,
    String label,
    String description,
    VoidCallback action,
  ) => ListTile(
    enabled: !_busy,
    onTap: action,
    contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 6),
    leading: Icon(icon, size: 26, color: AppColors.textDark),
    title: Text(label, style: const TextStyle(fontWeight: FontWeight.w400)),
    subtitle: Text(
      description,
      style: const TextStyle(fontSize: 12, color: AppColors.textGrey),
    ),
  );

  Widget _dataDivider() => const Divider(
    height: 1,
    thickness: 1,
    indent: 16,
    endIndent: 16,
    color: Color(0xFFEEF0F3),
  );

  Widget _orderOption(
    String label, {
    required bool selected,
    required VoidCallback onTap,
    Key? circleKey,
  }) => Semantics(
    checked: selected,
    inMutuallyExclusiveGroup: true,
    child: InkWell(
      borderRadius: BorderRadius.circular(8),
      onTap: onTap,
      child: SizedBox(
        height: 44,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              key: circleKey,
              width: _orderCircleSize,
              height: _orderCircleSize,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: selected ? AppColors.primary : AppColors.textGrey,
                  width: 1.2,
                ),
              ),
              child: selected
                  ? Center(
                      child: Container(
                        width: 8,
                        height: 8,
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: AppColors.primary,
                        ),
                      ),
                    )
                  : null,
            ),
            const SizedBox(width: 8),
            Text(label, style: _orderLabelStyle),
          ],
        ),
      ),
    ),
  );

  Widget _journalSortOptions(
    AppProvider provider,
    String title, {
    required bool collections,
  }) {
    final selected = collections
        ? provider.journalCollectionSort
        : provider.journalEntrySort;
    Widget option(JournalSort value, String label) => _orderOption(
      label,
      selected: selected == value,
      circleKey: ValueKey(
        'journal-sort-circle-${collections ? 'collections' : 'entries'}-${value.name}',
      ),
      onTap: () async {
        try {
          await provider.setJournalSort(value, collections: collections);
        } catch (_) {
          if (mounted) _showMessage(context, '排序保存失败，请重试');
        }
      },
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            key: ValueKey(
              'journal-sort-title-${collections ? 'collections' : 'entries'}',
            ),
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Wrap(
            spacing: 24,
            children: [
              option(JournalSort.edited, '最近编辑时间'),
              option(JournalSort.name, '名称'),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: const Text('设置'),
        actionsPadding: const EdgeInsets.only(right: 8),
        actions: [
          IconButton(
            tooltip: '软件信息',
            icon: const Icon(Icons.help_outline, color: AppColors.textGrey),
            onPressed: () => showDialog<void>(
              context: context,
              builder: (dialogContext) => AppAlertDialog(
                title: const Text('一日千录'),
                content: const SizedBox(
                  width: double.maxFinite,
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '版本 $_version（构建 $_buildNumber）',
                          style: TextStyle(color: AppColors.textGrey),
                        ),
                        SizedBox(height: 16),
                        Text('版权所有 © Symplatt'),
                        SizedBox(height: 16),
                        Text('数据保存在本机，可在设置中导出备份。'),
                      ],
                    ),
                  ),
                ),
                actionsPadding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                actions: [
                  TextButton(
                    style: _infoButtonStyle,
                    onPressed: () => showDialog<void>(
                      context: dialogContext,
                      builder: (_) => const ShortcutGuideDialog(),
                    ),
                    child: const Text('快捷操作说明'),
                  ),
                  TextButton(
                    style: _infoButtonStyle,
                    onPressed: () => showLicensePage(
                      context: dialogContext,
                      applicationName: '一日千录',
                      applicationVersion: _version,
                      applicationLegalese: '版权所有 © Symplatt',
                    ),
                    child: const Text('开源许可'),
                  ),
                  TextButton(
                    style: _infoButtonStyle,
                    onPressed: () => Navigator.pop(dialogContext),
                    child: const Text('关闭'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: [
              const SectionHeading(title: '事项顺序', fontSize: 16),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xFFE7E8EB)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: _todoOrderOptions(provider),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeading(title: '记录排序', fontSize: 16),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xFFE7E8EB)),
                ),
                child: Column(
                  key: const ValueKey('journal-sort-card'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _journalSortOptions(provider, '合集横滚栏', collections: true),
                    _dataDivider(),
                    _journalSortOptions(provider, '合集内笔记', collections: false),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeading(title: '时历顺序', fontSize: 16),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xFFE7E8EB)),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 20,
                    vertical: 8,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _orderOption(
                        '倒计时在上',
                        selected: provider.countdownsFirst,
                        circleKey: const ValueKey('calendar-order-countdowns'),
                        onTap: () => provider.setCountdownsFirst(true),
                      ),
                      _orderOption(
                        '周期在上',
                        selected: !provider.countdownsFirst,
                        circleKey: const ValueKey('calendar-order-cycles'),
                        onTap: () => provider.setCountdownsFirst(false),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeading(title: '工具', fontSize: 16),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: AppColors.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xFFE7E7E7)),
                ),
                child: Semantics(
                  label: '进入模块自动跳转上次使用工具',
                  checked: provider.autoOpenLastTool,
                  excludeSemantics: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(16),
                    splashColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                    onTap: () async {
                      try {
                        await provider.setAutoOpenLastTool(
                          !provider.autoOpenLastTool,
                        );
                      } catch (_) {
                        if (context.mounted) _showMessage(context, '保存失败，请重试');
                      }
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 20,
                        vertical: 8,
                      ),
                      child: SizedBox(
                        height: 44,
                        child: Row(
                          children: [
                            Container(
                              width: 14,
                              height: 14,
                              decoration: BoxDecoration(
                                color: provider.autoOpenLastTool
                                    ? Colors.black
                                    : Colors.white,
                                borderRadius: BorderRadius.circular(4),
                                border: Border.all(
                                  color: Colors.black,
                                  width: 1.2,
                                ),
                              ),
                              child: provider.autoOpenLastTool
                                  ? const Icon(
                                      Icons.check,
                                      size: 10,
                                      color: Colors.white,
                                    )
                                  : null,
                            ),
                            const SizedBox(width: 8),
                            const Expanded(
                              child: Text(
                                '进入模块自动跳转上次使用工具',
                                style: TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w400,
                                  color: Colors.black,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              const SectionHeading(title: '数据管理', fontSize: 16),
              Card(
                margin: EdgeInsets.zero,
                elevation: 0,
                color: AppColors.surface,
                clipBehavior: Clip.antiAlias,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: const BorderSide(color: Color(0xFFE7E8EB)),
                ),
                child: Column(
                  children: [
                    _dataAction(
                      Icons.save_alt_outlined,
                      '导出备份',
                      '导出全部数据到本地',
                      () => _exportData(context, provider),
                    ),
                    _dataDivider(),
                    if (!kIsWeb &&
                        defaultTargetPlatform == TargetPlatform.android) ...[
                      _dataAction(
                        Icons.insert_drive_file_outlined,
                        '文件导入',
                        '从备份文件恢复数据',
                        () => _readImport(file: true),
                      ),
                      _dataDivider(),
                    ],
                    _dataAction(
                      Icons.content_paste_outlined,
                      '粘贴导入',
                      '从剪贴板文本导入数据',
                      () => _readImport(file: false),
                    ),
                    _dataDivider(),
                    const Padding(
                      padding: EdgeInsets.fromLTRB(20, 14, 20, 16),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '导出的本地备份文件将在 7 天后自动删除',
                          style: TextStyle(
                            fontSize: 12,
                            color: AppColors.textGrey,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
