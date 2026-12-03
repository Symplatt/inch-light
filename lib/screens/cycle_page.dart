import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../constants/app_colors.dart';
import '../models/task_model.dart';
import '../providers/app_provider.dart';
import '../utils/countdown.dart';
import '../widgets/app_dialog.dart';
import '../widgets/date_time_sheet.dart';
import '../widgets/section_heading.dart';
import '../widgets/swipe_delete_card.dart';
import '../widgets/tool_edit_dialog.dart';

const _frequencyLabels = ['每天', '每周', '每月', '每年'];

class CyclePage extends StatefulWidget {
  const CyclePage({super.key});
  @override
  State<CyclePage> createState() => _CyclePageState();
}

class _CyclePageState extends State<CyclePage> {
  bool _countdownsExpanded = true;
  bool _cyclesExpanded = true;

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<AppProvider>();
    final now = provider.now;
    final countdowns = provider.countdowns.toList()
      ..sort((a, b) => a.deadline.compareTo(b.deadline));
    final cycles = provider.cycleTasks.toList()
      ..sort((a, b) => a.nextRunTime.compareTo(b.nextRunTime));
    final countdownWidgets = <Widget>[
      _header(
        '倒计时',
        countdowns.length,
        _countdownsExpanded,
        () => setState(() => _countdownsExpanded = !_countdownsExpanded),
      ),
      if (_countdownsExpanded) ...[
        if (countdowns.isEmpty) _empty(Icons.hourglass_empty_rounded),
        for (final task in countdowns)
          _card(
            title: task.title,
            subtitle: task.allDay
                ? '${DateFormat('yyyy.MM.dd').format(task.deadline)} · 全天'
                : DateFormat('yyyy.MM.dd  HH:mm').format(task.deadline),
            deadline: task.deadline,
            completed:
                task.deadline.difference(now) <= const Duration(hours: 24),
            now: now,
            id: task.id,
            onDelete: () => provider.removeCountdown(task),
            onEdit: () => showDialog(
              context: context,
              builder: (_) =>
                  _CalendarEditor(provider: provider, countdown: task),
            ),
          ),
      ],
    ];
    final cycleWidgets = <Widget>[
      _header(
        '周期',
        cycles.length,
        _cyclesExpanded,
        () => setState(() => _cyclesExpanded = !_cyclesExpanded),
      ),
      if (_cyclesExpanded) ...[
        if (cycles.isEmpty) _empty(Icons.event_repeat_outlined),
        for (final task in cycles)
          _card(
            title: task.title,
            subtitle:
                '${_frequencyLabels[task.frequency.index]} ${task.allDay ? '全天' : DateFormat('HH:mm').format(task.time)}',
            nextRun: '下次 ${DateFormat('yyyy.MM.dd').format(task.nextRunTime)}',
            completed:
                task.nextRunTime.difference(now) <= const Duration(hours: 24),
            deadline: task.nextRunTime,
            now: now,
            id: task.id,
            onDelete: () => provider.removeCycleTask(task),
            onEdit: () => showDialog(
              context: context,
              builder: (_) => _CalendarEditor(provider: provider, cycle: task),
            ),
          ),
      ],
    ];
    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(title: const Text('时历')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
            children: provider.countdownsFirst
                ? [
                    ...countdownWidgets,
                    const SizedBox(height: 24),
                    ...cycleWidgets,
                  ]
                : [
                    ...cycleWidgets,
                    const SizedBox(height: 24),
                    ...countdownWidgets,
                  ],
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        heroTag: 'calendar-add',
        backgroundColor: AppColors.primary,
        onPressed: () => showDialog(
          context: context,
          builder: (_) => _CalendarEditor(provider: provider),
        ),
        child: const Icon(Icons.add, color: Colors.white),
      ),
    );
  }

  Widget _header(String title, int count, bool expanded, VoidCallback onTap) =>
      SectionHeading(
        title: title,
        count: count,
        expanded: expanded,
        onTap: onTap,
      );

  Widget _card({
    required String id,
    required String title,
    required String subtitle,
    String? nextRun,
    bool completed = false,
    required DateTime deadline,
    required DateTime now,
    required VoidCallback onDelete,
    required VoidCallback onEdit,
  }) => SwipeDeleteCard(
    key: ValueKey(id),
    id: id,
    bottomMargin: 8,
    direction: DismissDirection.endToStart,
    onDeleted: onDelete,
    child: Card(
      margin: EdgeInsets.zero,
      borderOnForeground: false,
      color: AppColors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: AppColors.divider),
      ),
      child: InkWell(
        onLongPress: onEdit,
        borderRadius: BorderRadius.circular(16),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
              child: Row(
                children: [
                  Expanded(
                    flex: 1,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w400,
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          subtitle,
                          style: const TextStyle(
                            fontSize: 12,
                            color: AppColors.textGrey,
                          ),
                        ),
                        if (nextRun != null) ...[
                          const SizedBox(height: 4),
                          Text(
                            nextRun,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textGrey,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: ValueListenableBuilder<DateTime>(
                      valueListenable: context.read<AppProvider>().clock,
                      builder: (_, instant, _) => _countdown(deadline, instant),
                    ),
                  ),
                ],
              ),
            ),
            if (completed)
              Positioned(
                top: 0,
                right: 0,
                child: Semantics(
                  label: '24 小时内到期',
                  child: Container(
                    key: ValueKey('completed-$id'),
                    width: 8,
                    height: 8,
                    decoration: const BoxDecoration(
                      color: Color(0xFFF5222D),
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );

  Widget _empty(IconData icon) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 20),
    child: Icon(icon, size: 26, color: AppColors.textGrey),
  );

  Widget _countdown(DateTime deadline, DateTime now) {
    if (!deadline.isAfter(now)) {
      return const Text(
        '已到时间',
        style: TextStyle(fontSize: 20, fontWeight: FontWeight.w400),
      );
    }
    final parts = countdownParts(deadline, now);
    return Row(
      children: [
        for (var i = 0; i < parts.length; i++) ...[
          if (i > 0)
            const SizedBox(
              height: 32,
              child: VerticalDivider(
                width: 12,
                thickness: 0.5,
                color: Color(0xFFDADDE3),
              ),
            ),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${parts[i].value}',
                    style: const TextStyle(
                      fontSize: 29,
                      height: 1.2,
                      fontWeight: FontWeight.w400,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  parts[i].unit,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textGrey,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _CalendarEditor extends StatefulWidget {
  final AppProvider provider;
  final CalendarCountdown? countdown;
  final CycleTask? cycle;
  const _CalendarEditor({required this.provider, this.countdown, this.cycle});
  @override
  State<_CalendarEditor> createState() => _CalendarEditorState();
}

class _CalendarEditorState extends State<_CalendarEditor> {
  final _title = TextEditingController();
  bool _cycle = false;
  bool _allDay = false;
  CycleFrequency _frequency = CycleFrequency.weekly;
  DateTime _date = DateTime.now().add(const Duration(days: 1));
  String? _error;
  bool get _editing => widget.countdown != null || widget.cycle != null;

  BoxConstraints? _dialogConstraints(BuildContext context) {
    if (_editing) return null;
    final view = View.of(context);
    final height = MediaQuery.sizeOf(context).height;
    final safeTop = view.viewPadding.top / view.devicePixelRatio;
    // Reserve the same space for the keyboard even while it is hidden.
    final keyboardHeight = height * 0.367;
    final dialogHeight = (height - safeTop - keyboardHeight - 48).clamp(
      0.0,
      appListDialogMaxHeight,
    );
    return BoxConstraints(
      minWidth: 280,
      minHeight: dialogHeight,
      maxHeight: dialogHeight,
    );
  }

  @override
  void initState() {
    super.initState();
    final cycle = widget.cycle;
    final countdown = widget.countdown;
    if (cycle != null) {
      _cycle = true;
      _title.text = cycle.title;
      _allDay = cycle.allDay;
      _frequency = cycle.frequency;
      _date = cycle.time;
    } else if (countdown != null) {
      _title.text = countdown.title;
      _date = countdown.deadline;
      _allDay = countdown.allDay;
    }
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    constraints: _dialogConstraints(context),
    title: Text(_editing ? '编辑事项' : '新建时历'),
    titleTextStyle: const TextStyle(
      fontSize: 20,
      color: AppColors.textDark,
      fontWeight: FontWeight.w400,
    ),
    content: SizedBox(
      width: 320,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: _title,
              decoration: toolInputDecoration('事项名称').copyWith(counterText: ''),
              maxLength: 100,
            ),
            const SizedBox(height: 12),
            LayoutBuilder(
              builder: (context, constraints) {
                final typeField = ToolSelectField<bool>(
                  label: '类型',
                  value: _cycle,
                  items: const [
                    DropdownMenuItem(value: false, child: Text('倒计时')),
                    DropdownMenuItem(value: true, child: Text('周期')),
                  ],
                  onChanged: _editing
                      ? null
                      : (value) => setState(() => _cycle = value!),
                );
                if (!_cycle) return typeField;
                final frequencyField = ToolSelectField<CycleFrequency>(
                  label: '频率',
                  value: _frequency,
                  items: [
                    for (final frequency in CycleFrequency.values)
                      DropdownMenuItem(
                        value: frequency,
                        child: Text(_frequencyLabels[frequency.index]),
                      ),
                  ],
                  onChanged: (value) => setState(() => _frequency = value!),
                );
                if (constraints.maxWidth <
                    260 * MediaQuery.textScalerOf(context).scale(1)) {
                  return Column(
                    children: [
                      typeField,
                      const SizedBox(height: 12),
                      frequencyField,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: typeField),
                    const SizedBox(width: 12),
                    Expanded(child: frequencyField),
                  ],
                );
              },
            ),
            const SizedBox(height: 12),
            SwitchListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              tileColor: const Color(0xFFF3F4F6),
              title: const Text('全天', style: TextStyle(fontSize: 14)),
              value: _allDay,
              onChanged: (value) => setState(() => _allDay = value),
            ),
            const SizedBox(height: 12),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: () async {
                final picked = await showDateTimeSheet(
                  context,
                  initialDate: _date,
                  dateOnly: _allDay,
                  autoAdvanceDate: true,
                );
                if (picked != null && mounted) setState(() => _date = picked);
              },
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFFF3F4F6),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            _allDay ? '日期' : '日期与时间',
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppColors.textGrey,
                            ),
                          ),
                        ),
                        const Icon(
                          Icons.calendar_today_outlined,
                          size: 16,
                          color: AppColors.textGrey,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      DateFormat(
                        _allDay ? 'yyyy-MM-dd' : 'yyyy-MM-dd HH:mm',
                      ).format(_date),
                      style: const TextStyle(fontSize: 14),
                    ),
                  ],
                ),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: const TextStyle(color: AppColors.danger),
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(onPressed: _save, child: const Text('保存')),
    ],
  );
  void _save() {
    final date = _allDay
        ? DateTime(_date.year, _date.month, _date.day)
        : !_cycle && _date == widget.countdown?.deadline
        ? _date
        : DateTime(
            _date.year,
            _date.month,
            _date.day,
            _date.hour,
            _date.minute,
          );
    final now = DateTime.now();
    final invalidDate = _allDay
        ? date.isBefore(DateTime(now.year, now.month, now.day))
        : !date.isAfter(now);
    if (_title.text.trim().isEmpty ||
        (!_cycle && invalidDate && date != widget.countdown?.deadline)) {
      setState(
        () => _error = _title.text.trim().isEmpty ? '请输入事项名称' : '请选择未来的时间',
      );
      return;
    }
    if (widget.cycle != null) {
      widget.provider.updateCycleTask(
        widget.cycle!,
        _title.text.trim(),
        _frequency,
        date,
        allDay: _allDay,
      );
    } else if (widget.countdown != null) {
      widget.provider.updateCountdown(
        widget.countdown!,
        _title.text.trim(),
        date,
        allDay: _allDay,
      );
    } else if (_cycle) {
      widget.provider.addCycleTask(
        _title.text.trim(),
        _frequency,
        date,
        allDay: _allDay,
      );
    } else {
      widget.provider.addCountdown(_title.text.trim(), date, allDay: _allDay);
    }
    Navigator.pop(context);
  }
}
