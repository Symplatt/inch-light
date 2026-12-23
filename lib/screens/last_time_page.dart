import 'dart:async';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:uuid/uuid.dart';
import '../constants/app_colors.dart';
import '../models/last_time.dart';
import '../providers/app_provider.dart';
import '../utils/journal_sort.dart';
import '../widgets/app_dialog.dart';
import '../widgets/swipe_delete_card.dart';
import '../widgets/tool_edit_dialog.dart';

final _sortedLastTimeCategories = sortedByJournalName(
  lastTimeCategories.where((category) => category != '其他'),
  (category) => category,
)..add('其他');

String _lastDateLabel(LastTimeItem item) => item.startDate == null
    ? toolDateText(item.lastDate)
    : '${toolDateText(item.startDate!)} 至 ${toolDateText(item.lastDate)}';

class LastTimePage extends StatefulWidget {
  const LastTimePage({super.key, required this.onBack});
  final VoidCallback onBack;
  @override
  State<LastTimePage> createState() => _LastTimePageState();
}

class _LastTimePageState extends State<LastTimePage>
    with WidgetsBindingObserver {
  String? _category;
  DateTime _now = DateTime.now();
  Timer? _dayTimer;
  final _movingListKey = GlobalKey<_LastTimeListState>();
  final _pendingToday = <String>{};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshDay();
  }

  void _refreshDay() {
    _dayTimer?.cancel();
    setState(() => _now = DateTime.now());
    final tomorrow = DateTime(_now.year, _now.month, _now.day + 1);
    _dayTimer = Timer(tomorrow.difference(_now), _refreshDay);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshDay();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _dayTimer?.cancel();
    super.dispose();
  }

  void _edit([LastTimeItem? item]) {
    showDialog<void>(
      context: context,
      builder: (_) => _LastTimeDialog(
        provider: context.read<AppProvider>(),
        item: item,
        category: _category,
      ),
    );
  }

  String _remainingLabel(LastTimeItem item) {
    final days = item.remainingDays(_now);
    return days == 0 ? '不足1天' : '距下次还有 $days 天';
  }

  String _periodSummary(LastTimeItem item) {
    final overdue = item.overdueDays(_now);
    return '${item.period!.label} · ${overdue > 0 ? '已推迟 $overdue 天' : _remainingLabel(item)}';
  }

  Future<void> _view(LastTimeItem item) async {
    final details = <(String, String)>[
      if (item.startDate != null) ('开始日期', toolDateText(item.startDate!)),
      (item.startDate == null ? '上次日期' : '结束日期', toolDateText(item.lastDate)),
      if (item.period != null) ...[
        ('预设周期', item.period!.label),
        (
          '周期状态',
          item.overdueDays(_now) > 0
              ? '已推迟 ${item.overdueDays(_now)} 天'
              : _remainingLabel(item),
        ),
      ],
    ];
    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => AppDialog(
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w400,
                              color: AppColors.textDark,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            item.category,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textGrey,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: '关闭',
                      onPressed: () => Navigator.pop(ctx),
                      constraints: const BoxConstraints.tightFor(
                        width: 48,
                        height: 48,
                      ),
                      icon: const Icon(Icons.close, size: 20),
                      color: AppColors.textGrey,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    const Expanded(
                      child: Text(
                        '距上次',
                        style: TextStyle(
                          fontSize: 14,
                          color: AppColors.textGrey,
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text.rich(
                        textAlign: TextAlign.end,
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '${item.elapsedDays(_now)}',
                              style: const TextStyle(
                                fontSize: 28,
                                fontWeight: FontWeight.w400,
                              ),
                            ),
                            const TextSpan(
                              text: ' 天',
                              style: TextStyle(
                                fontSize: 12,
                                color: AppColors.textGrey,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Divider(height: 1, color: AppColors.divider),
                const SizedBox(height: 16),
                Table(
                  columnWidths: const {0: IntrinsicColumnWidth()},
                  defaultVerticalAlignment: TableCellVerticalAlignment.top,
                  children: [
                    for (var index = 0; index < details.length; index++)
                      TableRow(
                        children: [
                          Padding(
                            padding: EdgeInsets.only(
                              right: 16,
                              bottom: index == details.length - 1 ? 0 : 12,
                            ),
                            child: Text(
                              details[index].$1,
                              style: const TextStyle(
                                fontSize: 14,
                                color: AppColors.textGrey,
                              ),
                            ),
                          ),
                          Padding(
                            padding: EdgeInsets.only(
                              bottom: index == details.length - 1 ? 0 : 12,
                            ),
                            child: Text(
                              details[index].$2,
                              textAlign: TextAlign.end,
                              style: const TextStyle(
                                fontSize: 14,
                                color: AppColors.textDark,
                              ),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final edit = OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        overlayColor: Colors.transparent,
                        minimumSize: const Size(0, 48),
                        foregroundColor: AppColors.textDark,
                        side: const BorderSide(color: AppColors.divider),
                        textStyle: const TextStyle(fontWeight: FontWeight.w400),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, 'edit'),
                      child: const Text('编辑'),
                    );
                    final today = FilledButton(
                      style: FilledButton.styleFrom(
                        overlayColor: Colors.transparent,
                        minimumSize: const Size(0, 48),
                        backgroundColor: AppColors.textDark,
                        textStyle: const TextStyle(fontWeight: FontWeight.w400),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () => Navigator.pop(ctx, 'today'),
                      child: const Text('记为今天'),
                    );
                    if (constraints.maxWidth <
                        240 * MediaQuery.textScalerOf(context).scale(1)) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [edit, const SizedBox(height: 12), today],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: edit),
                        const SizedBox(width: 12),
                        Expanded(child: today),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (action == 'edit') {
      _edit(item);
    } else if (action == 'today') {
      await _markToday(item);
    }
  }

  Future<void> _markToday(LastTimeItem item) async {
    if (_movingListKey.currentState?.isMoving(item.id) ?? false) return;
    if (!_pendingToday.add(item.id)) return;
    try {
      await context.read<AppProvider>().updateLastTime(
        (data) => data.copyWith(
          items: data.items
              .map((i) => i.id == item.id ? i.doneOn(DateTime.now()) : i)
              .toList(),
        ),
      );
      if (mounted) _refreshDay();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
      }
    } finally {
      _pendingToday.remove(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    int priority(LastTimeItem item) {
      if (item.period == null) return 1;
      return item.remainingDays(_now) == 0 ? 0 : 2;
    }

    final items = sortedByJournalName(
      [
        for (final item in provider.lastTime.items)
          if (_category == null || item.category == _category)
            (
              item: item,
              priority: priority(item),
              days: item.elapsedDays(_now),
            ),
      ],
      (row) => row.item.name,
      compareFirst: (a, b) {
        final group = a.priority.compareTo(b.priority);
        return group != 0 ? group : b.days.compareTo(a.days);
      },
    );
    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: widget.onBack),
        title: const Text('上一次', style: TextStyle(fontWeight: FontWeight.w400)),
        actions: [
          SizedBox(
            width: 40,
            child: IconButton(
              tooltip: '新增事项',
              onPressed: _edit,
              icon: const Icon(Icons.add),
            ),
          ),
          SizedBox(
            width:
                8 +
                (MediaQuery.sizeOf(context).width - 720).clamp(
                      0.0,
                      double.infinity,
                    ) /
                    2,
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                child: ClipRect(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      spacing: 8,
                      children: [
                        for (final category in <String?>[
                          null,
                          ..._sortedLastTimeCategories,
                        ])
                          ChoiceChip(
                            label: Text(category ?? '全部'),
                            selected: _category == category,
                            showCheckmark: false,
                            selectedColor: const Color(0xFFE8EAED),
                            backgroundColor: AppColors.surface,
                            side: const BorderSide(color: Color(0xFFE7E8EB)),
                            shape: const StadiumBorder(),
                            onSelected: (_) =>
                                setState(() => _category = category),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: items.isEmpty
                    ? const Center(
                        child: Text(
                          '暂无事项',
                          style: TextStyle(color: AppColors.textGrey),
                        ),
                      )
                    : _LastTimeList(
                        key: _movingListKey,
                        category: _category,
                        items: [for (final row in items) row.item],
                        cardBuilder: (item) {
                          return SwipeDeleteCard(
                            key: ValueKey(item.id),
                            id: item.id,
                            bottomMargin: 8,
                            onDeleted: () => provider.updateLastTime(
                              (data) => data.copyWith(
                                items: data.items
                                    .where((i) => i.id != item.id)
                                    .toList(),
                              ),
                            ),
                            child: Material(
                              color: AppColors.surface,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                                side: const BorderSide(
                                  color: Color(0xFFE7E8EB),
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(16),
                                onTap: () => _view(item),
                                onDoubleTap: () => _markToday(item),
                                onLongPress: () => _edit(item),
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              item.name,
                                              style: const TextStyle(
                                                fontSize: 16,
                                              ),
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              '${item.category} · ${_lastDateLabel(item)}',
                                              style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textGrey,
                                              ),
                                            ),
                                            if (item.period != null) ...[
                                              const SizedBox(height: 6),
                                              Text(
                                                _periodSummary(item),
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color:
                                                      item.overdueDays(_now) > 0
                                                      ? const Color(0xFF986B5E)
                                                      : AppColors.textGrey,
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 16),
                                      Text.rich(
                                        TextSpan(
                                          children: [
                                            TextSpan(
                                              text: '${item.elapsedDays(_now)}',
                                              style: const TextStyle(
                                                fontSize: 26,
                                              ),
                                            ),
                                            const TextSpan(
                                              text: ' 天',
                                              style: TextStyle(
                                                fontSize: 12,
                                                color: AppColors.textGrey,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Keeps the list scroll position while a reset card moves to its sorted place.
class _LastTimeList extends StatefulWidget {
  const _LastTimeList({
    super.key,
    required this.category,
    required this.items,
    required this.cardBuilder,
  });
  final String? category;
  final List<LastTimeItem> items;
  final Widget Function(LastTimeItem) cardBuilder;

  @override
  State<_LastTimeList> createState() => _LastTimeListState();
}

class _LastTimeListState extends State<_LastTimeList>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 280);
  final _viewportKey = GlobalKey();
  final _rowKeys = <String, GlobalKey>{};
  final _scroll = ScrollController();
  GlobalKey<AnimatedListState> _listKey = GlobalKey();
  late List<LastTimeItem> _items = [...widget.items];
  late final _motion = AnimationController(vsync: this, duration: _duration)
    ..addStatusListener((status) {
      if (status == AnimationStatus.completed && mounted) {
        setState(() => _moving = null);
      }
    });
  LastTimeItem? _moving;
  Rect? _from;
  double _toTop = 0;

  bool isMoving(String id) => _moving?.id == id;

  Rect? _rect(String id) {
    final row = _rowKeys[id]?.currentContext?.findRenderObject();
    final viewport = _viewportKey.currentContext?.findRenderObject();
    if (row is! RenderBox || viewport is! RenderBox || !row.hasSize) {
      return null;
    }
    return row.localToGlobal(Offset.zero, ancestor: viewport) & row.size;
  }

  void _replace() {
    _motion.stop();
    _moving = null;
    _items = [...widget.items];
    _listKey = GlobalKey();
    final ids = {for (final item in _items) item.id};
    _rowKeys.removeWhere((id, _) => !ids.contains(id));
  }

  bool _sameOrder(List<LastTimeItem> items) {
    for (var i = 0; i < items.length; i++) {
      if (items[i].id != widget.items[i].id) return false;
    }
    return true;
  }

  @override
  void didUpdateWidget(covariant _LastTimeList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final target = widget.items;
    if (oldWidget.category != widget.category ||
        target.length != _items.length) {
      _replace();
      return;
    }
    if (_sameOrder(_items)) {
      _items = [...target];
      return;
    }
    if (_moving != null || MediaQuery.disableAnimationsOf(context)) {
      _replace();
      return;
    }
    // Only a single date reset can animate. A different set of IDs or
    // multiple changed dates require rebuilding the list at its new order.
    final oldIndices = {for (final (i, item) in _items.indexed) item.id: i};
    int? from;
    int? to;
    for (final (i, item) in target.indexed) {
      final index = oldIndices[item.id];
      if (index == null) {
        _replace();
        return;
      }
      if (_items[index].lastDate == item.lastDate) continue;
      if (from != null) {
        _replace();
        return;
      }
      from = index;
      to = i;
    }
    if (from == null || to == null) {
      _replace();
      return;
    }
    final moved = target[to];
    final reordered = [..._items]
      ..removeAt(from)
      ..insert(to, moved);
    if (!_sameOrder(reordered)) {
      _replace();
      return;
    }
    final source = _rect(moved.id);
    final destination = _rect(_items[to].id);
    final viewport = _viewportKey.currentContext?.findRenderObject();
    final list = _listKey.currentState;
    if (source == null || viewport is! RenderBox || list == null) {
      _replace();
      return;
    }
    _from = source;
    // Screen-external destinations exit through the viewport edge without
    // scrolling the user's reading position or laying out the full list.
    _toTop = destination == null
        ? (to > from ? viewport.size.height : -source.height)
        : (to > from ? destination.bottom - source.height : destination.top);
    _moving = moved;
    _items.removeAt(from);
    list.removeItem(
      from,
      (_, animation) => SizeTransition(
        sizeFactor: CurvedAnimation(
          parent: animation,
          curve: Curves.easeInOutCubic,
        ),
        child: SizedBox(height: source.height),
      ),
      duration: _duration,
    );
    _items.insert(to, moved);
    for (var i = 0; i < target.length; i++) {
      _items[i] = target[i];
    }
    list.insertItem(to, duration: _duration);
    _motion.forward(from: 0);
  }

  @override
  void dispose() {
    _motion.dispose();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ClipRect(
    child: Stack(
      key: _viewportKey,
      children: [
        NotificationListener<ScrollStartNotification>(
          onNotification: (notification) {
            // A user scroll takes precedence over the decorative overlay.
            if (notification.dragDetails != null && _moving != null) {
              setState(_replace);
            }
            return false;
          },
          child: AnimatedList(
            key: _listKey,
            controller: _scroll,
            initialItemCount: _items.length,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            itemBuilder: (_, index, animation) {
              final item = _items[index];
              return SizeTransition(
                key: ValueKey(item.id),
                sizeFactor: CurvedAnimation(
                  parent: animation,
                  curve: Curves.easeInOutCubic,
                ),
                child: KeyedSubtree(
                  key: _rowKeys.putIfAbsent(item.id, GlobalKey.new),
                  child: IgnorePointer(
                    ignoring: _moving?.id == item.id,
                    child: Opacity(
                      opacity: _moving?.id == item.id ? 0 : 1,
                      child: widget.cardBuilder(item),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        if (_moving != null && _from != null)
          AnimatedBuilder(
            animation: _motion,
            builder: (_, child) => Positioned(
              left: _from!.left,
              width: _from!.width,
              top:
                  _from!.top +
                  (_toTop - _from!.top) *
                      Curves.easeInOutCubic.transform(_motion.value),
              child: child!,
            ),
            child: IgnorePointer(child: widget.cardBuilder(_moving!)),
          ),
      ],
    ),
  );
}

class _LastTimeDialog extends StatefulWidget {
  const _LastTimeDialog({required this.provider, this.item, this.category});
  final AppProvider provider;
  final LastTimeItem? item;
  final String? category;
  @override
  State<_LastTimeDialog> createState() => _LastTimeDialogState();
}

class _LastTimeDialogState extends State<_LastTimeDialog> {
  late final _name = TextEditingController(text: widget.item?.name);
  late String _category =
      widget.item?.category ??
      widget.provider.lastTime.lastCategory ??
      widget.category ??
      '家务';
  late DateTime _date = widget.item?.lastDate ?? DateTime.now();
  late DateTime _start = widget.item?.startDate ?? _date;
  late bool _range = widget.item == null
      ? widget.provider.lastTime.lastRange
      : widget.item!.startDate != null;
  late LastTimePeriodType? _periodType = widget.item?.period?.type;
  late final _periodDays = TextEditingController(
    text: widget.item?.period?.type == LastTimePeriodType.days
        ? '${widget.item!.period!.value}'
        : '',
  );
  late int _weekday = widget.item?.period?.type == LastTimePeriodType.weekly
      ? widget.item!.period!.value
      : DateTime.now().weekday;
  late int _monthDay = widget.item?.period?.type == LastTimePeriodType.monthly
      ? widget.item!.period!.value
      : DateTime.now().day;

  @override
  void dispose() {
    _periodDays.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ToolEditDialog(
    title: widget.item == null ? '新增事项' : '编辑事项',
    fields: (enabled) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextFormField(
          controller: _name,
          enabled: enabled,
          decoration: toolInputDecoration('事项名称'),
          validator: requiredToolText,
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: DropdownButtonFormField<String>(
                menuMaxHeight: appListDialogMaxHeight,
                initialValue: _category,
                isExpanded: true,
                decoration: toolInputDecoration('分类'),
                items: [
                  for (final category in _sortedLastTimeCategories)
                    DropdownMenuItem(value: category, child: Text(category)),
                ],
                onChanged: enabled ? (value) => _category = value! : null,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: DropdownButtonFormField<bool>(
                menuMaxHeight: appListDialogMaxHeight,
                initialValue: _range,
                isExpanded: true,
                decoration: toolInputDecoration('日期模式'),
                items: const [
                  DropdownMenuItem(value: false, child: Text('单个日期')),
                  DropdownMenuItem(value: true, child: Text('起止日期')),
                ],
                onChanged: enabled
                    ? (value) => setState(() => _range = value!)
                    : null,
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        LayoutBuilder(
          builder: (context, constraints) {
            final end = ToolDateField(
              key: ValueKey('end-$_range'),
              label: _range ? '结束日期' : '上次日期',
              initialDate: _date,
              lastDate: DateTime.now(),
              enabled: enabled,
              filled: true,
              onChanged: (date) => _date = date,
            );
            if (!_range) return end;
            final start = ToolDateField(
              key: const ValueKey('start'),
              label: '开始日期',
              initialDate: _start,
              lastDate: DateTime.now(),
              enabled: enabled,
              filled: true,
              onChanged: (date) => _start = date,
            );
            if (constraints.maxWidth <
                260 * MediaQuery.textScalerOf(context).scale(1)) {
              return Column(children: [start, const SizedBox(height: 12), end]);
            }
            return Row(
              children: [
                Expanded(child: start),
                const SizedBox(width: 12),
                Expanded(child: end),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        ToolSelectField<String>(
          label: '预设周期（选填）',
          selectionTitle: '预设周期',
          value: _periodType?.name ?? 'none',
          items: const [
            DropdownMenuItem(value: 'none', child: Text('不设置')),
            DropdownMenuItem(value: 'days', child: Text('每几天')),
            DropdownMenuItem(value: 'weekly', child: Text('每周')),
            DropdownMenuItem(value: 'monthly', child: Text('每月')),
          ],
          onChanged: enabled
              ? (value) => setState(() {
                  _periodType = value == 'none'
                      ? null
                      : LastTimePeriodType.values.byName(value!);
                })
              : null,
        ),
        if (_periodType != null) ...[
          const SizedBox(height: 12),
          if (_periodType == LastTimePeriodType.days)
            TextFormField(
              controller: _periodDays,
              enabled: enabled,
              keyboardType: TextInputType.number,
              decoration: toolInputDecoration('间隔天数').copyWith(suffixText: '天'),
              validator: (value) {
                final days = int.tryParse(value?.trim() ?? '');
                return days == null || days < 1 || days > 3652059
                    ? '请输入有效的正整数天数'
                    : null;
              },
            ),
          if (_periodType == LastTimePeriodType.weekly)
            ToolSelectField<int>(
              label: '星期',
              value: _weekday,
              items: [
                for (var day = 1; day <= 7; day++)
                  DropdownMenuItem(
                    value: day,
                    child: Text(
                      '周${['一', '二', '三', '四', '五', '六', '日'][day - 1]}',
                    ),
                  ),
              ],
              onChanged: enabled
                  ? (value) => setState(() => _weekday = value!)
                  : null,
            ),
          if (_periodType == LastTimePeriodType.monthly)
            ToolSelectField<int>(
              label: '日期',
              value: _monthDay,
              items: [
                for (var day = 1; day <= 31; day++)
                  DropdownMenuItem(value: day, child: Text('$day 日')),
              ],
              onChanged: enabled
                  ? (value) => setState(() => _monthDay = value!)
                  : null,
            ),
        ],
      ],
    ),
    save: () => widget.provider.updateLastTime((data) {
      if (_range &&
          DateUtils.dateOnly(_start).isAfter(DateUtils.dateOnly(_date))) {
        throw StateError('结束日期须不早于开始日期');
      }
      final item = LastTimeItem(
        id: widget.item?.id ?? const Uuid().v4(),
        name: _name.text.trim(),
        category: _category,
        lastDate: DateUtils.dateOnly(_date),
        startDate: _range ? DateUtils.dateOnly(_start) : null,
        period: _periodType == null
            ? null
            : LastTimePeriod(
                type: _periodType!,
                value: switch (_periodType!) {
                  LastTimePeriodType.days => int.parse(_periodDays.text.trim()),
                  LastTimePeriodType.weekly => _weekday,
                  LastTimePeriodType.monthly => _monthDay,
                },
              ),
      );
      final items = [...data.items];
      final index = items.indexWhere((i) => i.id == item.id);
      if (index < 0) {
        items.add(item);
      } else {
        items[index] = item;
      }
      return data.copyWith(
        items: items,
        lastCategory: widget.item == null ? _category : null,
        lastRange: widget.item == null ? _range : null,
      );
    }),
  );
}
