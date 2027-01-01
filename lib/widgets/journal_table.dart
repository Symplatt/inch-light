import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/journal_table.dart';
import '../utils/clipboard.dart';
import '../utils/journal_markdown.dart';
import 'app_dialog.dart';

final _lineBreak = RegExp(r'[\r\n\u2028\u2029]');

String _cellText(JournalTableData data, JournalTableRow row, int column) {
  final text = row.cells[column];
  // Imported Markdown cells may contain explicit breaks. Keep them in the
  // document when toggling the layout, but measure and display a single line.
  return data.singleLineColumns.contains(column)
      ? text.replaceAll(_lineBreak, ' ')
      : text;
}

List<double> journalTableWidths(
  JournalTableData data,
  double available,
  TextScaler scaler, {
  double fontSize = 18,
  double letterSpacing = .5,
  TextStyle baseStyle = const TextStyle(),
}) {
  // Match the actual TextField letter spacing; otherwise a measured line can
  // wrap before the column receives the spare width from its neighbours.
  final char = scaler.scale(fontSize) + letterSpacing;
  final initial = char * 5 + 16;
  final maximum = char * 10 + 16;
  final natural = List.generate(data.columns, (c) {
    var width = char * (c == 0 ? 4 : 1) + 16;
    for (var r = 0; r < data.rows.length; r++) {
      final painter = TextPainter(
        text: TextSpan(
          text: _cellText(data, data.rows[r], c),
          style: baseStyle.copyWith(
            fontSize: r == 0 ? fontSize : fontSize * 17 / 18,
            letterSpacing: letterSpacing,
            fontWeight: r == 0 && data.headerBold
                ? FontWeight.w600
                : FontWeight.w400,
          ),
        ),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
      )..layout();
      // EditableText reserves space for the caret even at the end of a line.
      final padding = data.singleLineColumns.contains(c) ? 20 : 16;
      if (painter.width + padding > width) width = painter.width + padding;
      painter.dispose();
    }
    return width;
  });
  if (data.singleLineColumns.isEmpty) {
    return _distributeWidths(natural, available, initial, maximum);
  }
  // Reserve the full measured widths before sharing space among wrapping cells.
  final flexible = <int>[];
  var remaining = available;
  for (var c = 0; c < data.columns; c++) {
    if (data.singleLineColumns.contains(c)) {
      natural[c] = natural[c].ceilToDouble();
      remaining -= natural[c];
    } else {
      flexible.add(c);
    }
  }
  if (flexible.isEmpty) {
    final extra = remaining > 0 ? remaining / data.columns : 0.0;
    return natural.map((width) => width + extra).toList();
  }
  final widths = _distributeWidths(
    [for (final c in flexible) natural[c]],
    remaining,
    initial,
    maximum,
  );
  for (final (index, c) in flexible.indexed) {
    natural[c] = widths[index];
  }
  return natural;
}

List<double> _distributeWidths(
  List<double> natural,
  double available,
  double initial,
  double maximum,
) {
  if (initial * natural.length > available) {
    return natural.map((w) => w.clamp(initial, maximum)).toList();
  }
  final equal = available / natural.length;
  if (natural.every((w) => w <= equal) || natural.every((w) => w >= equal)) {
    return List.filled(natural.length, equal);
  }
  // Redistribute only the spare width in short columns; total table width stays
  // fixed on screen. Once every column needs its share, use equal widths again.
  final spare = natural.fold<double>(
    0,
    (sum, w) => sum + (w < equal ? equal - w : 0),
  );
  final demand = natural.fold<double>(
    0,
    (sum, w) => sum + (w > equal ? w - equal : 0),
  );
  final transfer = demand < spare ? demand : spare;
  return natural
      .map(
        (w) => w > equal
            ? equal + transfer * (w - equal) / demand
            : equal - transfer * (equal - w) / spare,
      )
      .toList();
}

Future<JournalTableData?> showJournalTableDialog(BuildContext context) =>
    showDialog<JournalTableData>(
      context: context,
      builder: (_) => const _TableSizeDialog(),
    );

class _TableSizeDialog extends StatefulWidget {
  const _TableSizeDialog();
  @override
  State<_TableSizeDialog> createState() => _TableSizeDialogState();
}

class _TableSizeDialogState extends State<_TableSizeDialog> {
  final _rows = TextEditingController(text: '3');
  final _columns = TextEditingController(text: '2');
  String? _error;
  @override
  void dispose() {
    _rows.dispose();
    _columns.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    title: const Text('插入表格'),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          key: const ValueKey('table-rows'),
          controller: _rows,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: '行数（含表头）',
            helperText: '1–50 行',
          ),
        ),
        TextField(
          key: const ValueKey('table-columns'),
          controller: _columns,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration: const InputDecoration(
            labelText: '列数',
            helperText: '1–12 列',
          ),
        ),
        if (_error != null)
          Text(_error!, style: const TextStyle(color: Color(0xFF606060))),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      TextButton(
        onPressed: () {
          final rows = int.tryParse(_rows.text) ?? 0;
          final columns = int.tryParse(_columns.text) ?? 0;
          if (rows < 1 || rows > 50 || columns < 1 || columns > 12) {
            setState(() => _error = '请输入范围内的行数和列数');
            return;
          }
          Navigator.pop(context, JournalTableData.empty(rows, columns));
        },
        child: const Text('确定'),
      ),
    ],
  );
}

class JournalTable extends StatefulWidget {
  // Keep document shortcuts and formatting away from the active table cell.
  static bool get hasFocusedCell =>
      FocusManager.instance.primaryFocus?.context
          ?.findAncestorWidgetOfExactType<JournalTable>() !=
      null;

  const JournalTable({
    super.key,
    required this.data,
    required this.onChanged,
    this.autofocus = false,
    this.readOnly = false,
    this.onDelete,
    this.onMoveDown,
    this.onCopy,
    this.fontSize = 18,
    this.letterSpacing = .5,
    this.lineHeight = 1.5,
  });
  final JournalTableData data;
  final ValueChanged<JournalTableData> onChanged;
  final bool autofocus;
  final bool readOnly;
  final VoidCallback? onDelete;
  final VoidCallback? onMoveDown;
  final VoidCallback? onCopy;
  final double fontSize;
  final double letterSpacing;
  final double lineHeight;
  @override
  State<JournalTable> createState() => _JournalTableState();
}

class _JournalTableState extends State<JournalTable> {
  late JournalTableData _data;
  bool _menuOpen = false;
  final Map<String, TextEditingController> _controllers = {};
  final Map<String, FocusNode> _focus = {};
  Object? _widthConfiguration;
  List<double>? _widths;
  String _key(String row, int column) => '$row:$column';

  @override
  void initState() {
    super.initState();
    _data = widget.data;
    _sync();
  }

  void _sync() {
    final keys = {
      for (final row in _data.rows)
        for (var c = 0; c < _data.columns; c++) _key(row.id, c),
    };
    // Removed cells must release their input connections and focus listeners.
    for (final key
        in _controllers.keys.where((key) => !keys.contains(key)).toList()) {
      _controllers.remove(key)!.dispose();
      _focus.remove(key)!.dispose();
    }
    for (final row in _data.rows) {
      for (var c = 0; c < _data.columns; c++) {
        final key = _key(row.id, c);
        final text = _cellText(_data, row, c);
        final controller = _controllers.putIfAbsent(
          key,
          () => TextEditingController(text: text),
        );
        _focus.putIfAbsent(key, () => FocusNode()..addListener(_focusChanged));
        if (controller.text != text) {
          controller.value = TextEditingValue(
            text: text,
            selection: TextSelection.collapsed(
              offset: controller.selection.extentOffset.clamp(0, text.length),
            ),
          );
        }
      }
    }
  }

  void _focusChanged() {
    if (mounted) setState(() {});
  }

  bool get _headerFocused => List.generate(
    _data.columns,
    (column) => _focus[_key(_data.rows.first.id, column)]?.hasFocus ?? false,
  ).any((focused) => focused);

  @override
  void didUpdateWidget(JournalTable oldWidget) {
    super.didUpdateWidget(oldWidget);
    _data = widget.data;
    _sync();
  }

  void _newRow(String rowId, {String firstText = ''}) {
    final index = _data.rows.indexWhere((r) => r.id == rowId);
    setState(() {
      _data = _data.insertAfter(rowId, firstText: firstText);
      _sync();
    });
    final nextId = _data.rows[index + 1].id;
    widget.onChanged(_data);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus[_key(nextId, 0)]?.requestFocus();
    });
  }

  void _edit(String rowId, int column, String value) {
    final newline = value.indexOf('\n');
    if (newline >= 0) {
      _data = _data.edit(rowId, column, value.substring(0, newline));
      _newRow(
        rowId,
        firstText: value.substring(newline + 1).replaceAll('\n', ' '),
      );
    } else {
      setState(() => _data = _data.edit(rowId, column, value));
      widget.onChanged(_data);
    }
  }

  void _cellAction(String rowId, int column, {required bool insert}) {
    if (!insert && _data.rows.length == 1 && widget.onDelete != null) {
      widget.onDelete!();
      return;
    }
    final rowIndex = _data.rows.indexWhere((row) => row.id == rowId);
    if (rowIndex < 0) return;
    setState(() {
      _data = insert ? _data.insertColumnAfter(column) : _data.removeRow(rowId);
      _sync();
    });
    widget.onChanged(_data);
    final targetRow = _data.rows[rowIndex.clamp(0, _data.rows.length - 1)].id;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focus[_key(
              targetRow,
              insert ? (column + 1).clamp(0, _data.columns - 1) : column,
            )]
            ?.requestFocus();
      }
    });
  }

  void _deleteColumn(String rowId, int column) {
    if (_data.columns == 1) {
      widget.onDelete?.call();
      return;
    }
    setState(() {
      _data = _data.removeColumn(column);
      _sync();
    });
    widget.onChanged(_data);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _focus[_key(rowId, column.clamp(0, _data.columns - 1))]?.requestFocus();
      }
    });
  }

  void _toggleSingleLine(int column) {
    setState(() {
      _data = _data.toggleSingleLine(column);
      _sync();
    });
    widget.onChanged(_data);
  }

  Future<void> _tableAction(String action) async {
    setState(() => _menuOpen = false);
    if (action == 'delete') {
      widget.onDelete?.call();
      return;
    }
    if (action == 'moveDown') {
      widget.onMoveDown?.call();
      return;
    }
    widget.onCopy?.call();
    var message = '表格 Markdown 已复制';
    try {
      await copyText(journalTableToMarkdown(_data));
    } catch (_) {
      message = '复制失败，请重试';
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          duration: const Duration(milliseconds: 1500),
        ),
      );
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    for (final focus in _focus.values) {
      focus.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final baseStyle = Theme.of(context).textTheme.bodyLarge!;
      final configuration = (
        _data.encode(),
        constraints.maxWidth,
        scaler,
        widget.fontSize,
        widget.letterSpacing,
        baseStyle,
      );
      if (configuration != _widthConfiguration) {
        _widthConfiguration = configuration;
        _widths = journalTableWidths(
          _data,
          constraints.maxWidth,
          scaler,
          fontSize: widget.fontSize,
          letterSpacing: widget.letterSpacing,
          baseStyle: baseStyle,
        );
      }
      final widths = _widths!;
      return Stack(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SizedBox(
                width: widths.reduce((a, b) => a + b),
                child: Table(
                  columnWidths: {
                    for (var c = 0; c < widths.length; c++)
                      c: FixedColumnWidth(widths[c]),
                  },
                  defaultVerticalAlignment: TableCellVerticalAlignment.middle,
                  border: TableBorder.all(color: const Color(0xFFDDDDDD)),
                  children: [
                    for (var r = 0; r < _data.rows.length; r++)
                      TableRow(
                        key: ValueKey(_data.rows[r].id),
                        decoration: r == 0
                            ? const BoxDecoration(color: Color(0xFFF5F5F5))
                            : null,
                        children: [
                          for (var c = 0; c < _data.columns; c++)
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              child: Focus(
                                onKeyEvent: (_, event) {
                                  final controller =
                                      _controllers[_key(_data.rows[r].id, c)]!;
                                  if (event is KeyDownEvent &&
                                      event.logicalKey ==
                                          LogicalKeyboardKey.enter &&
                                      controller.value.composing.isCollapsed) {
                                    _newRow(_data.rows[r].id);
                                    return KeyEventResult.handled;
                                  }
                                  return KeyEventResult.ignored;
                                },
                                child: TextField(
                                  key: ValueKey(
                                    'table-cell-${_data.rows[r].id}-$c',
                                  ),
                                  contextMenuBuilder: (context, state) =>
                                      AdaptiveTextSelectionToolbar.buttonItems(
                                        anchors: state.contextMenuAnchors,
                                        buttonItems: [
                                          ...state.contextMenuButtonItems,
                                          ContextMenuButtonItem(
                                            label:
                                                _data.singleLineColumns
                                                    .contains(c)
                                                ? '本列单行 ✓'
                                                : '本列单行',
                                            onPressed: () {
                                              state.hideToolbar();
                                              _toggleSingleLine(c);
                                            },
                                          ),
                                          ContextMenuButtonItem(
                                            label: '删除该行',
                                            onPressed: () {
                                              state.hideToolbar();
                                              _cellAction(
                                                _data.rows[r].id,
                                                c,
                                                insert: false,
                                              );
                                            },
                                          ),
                                          ContextMenuButtonItem(
                                            label: '删除该列',
                                            onPressed: () {
                                              state.hideToolbar();
                                              _deleteColumn(
                                                _data.rows[r].id,
                                                c,
                                              );
                                            },
                                          ),
                                          if (_data.columns < 12)
                                            ContextMenuButtonItem(
                                              label: '右侧增列',
                                              onPressed: () {
                                                state.hideToolbar();
                                                _cellAction(
                                                  _data.rows[r].id,
                                                  c,
                                                  insert: true,
                                                );
                                              },
                                            ),
                                        ],
                                      ),
                                  readOnly: widget.readOnly,
                                  showCursor: !widget.readOnly,
                                  enableInteractiveSelection: !widget.readOnly,
                                  controller:
                                      _controllers[_key(_data.rows[r].id, c)],
                                  focusNode: _focus[_key(_data.rows[r].id, c)],
                                  autofocus:
                                      widget.autofocus && r == 0 && c == 0,
                                  textAlign: TextAlign.left,
                                  cursorHeight: r == 0
                                      ? widget.fontSize
                                      : widget.fontSize * 17 / 18,
                                  style: TextStyle(
                                    fontSize: r == 0
                                        ? widget.fontSize
                                        : widget.fontSize * 17 / 18,
                                    letterSpacing: widget.letterSpacing,
                                    fontWeight: r == 0 && _data.headerBold
                                        ? FontWeight.w600
                                        : FontWeight.w400,
                                    color: const Color(0xFF3D3D3D),
                                    height: widget.lineHeight,
                                  ),
                                  maxLines: _data.singleLineColumns.contains(c)
                                      ? 1
                                      : null,
                                  textInputAction:
                                      _data.singleLineColumns.contains(c)
                                      ? TextInputAction.next
                                      : TextInputAction.newline,
                                  onSubmitted:
                                      _data.singleLineColumns.contains(c)
                                      ? (_) => _newRow(_data.rows[r].id)
                                      : null,
                                  decoration: const InputDecoration(
                                    isDense: true,
                                    border: InputBorder.none,
                                    contentPadding: EdgeInsets.symmetric(
                                      vertical: 8,
                                    ),
                                  ),
                                  onChanged: (value) =>
                                      _edit(_data.rows[r].id, c, value),
                                ),
                              ),
                            ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (!widget.readOnly &&
              widget.onDelete != null &&
              (_headerFocused || _menuOpen))
            Positioned(
              top: 0,
              right: 0,
              child: PopupMenuButton<String>(
                tooltip: '表格操作',
                constraints: const BoxConstraints(
                  minWidth: 112,
                  maxWidth: 280,
                  maxHeight: appListDialogMaxHeight,
                ),
                requestFocus: false,
                onOpened: () {
                  setState(() => _menuOpen = true);
                  if (_headerFocused) {
                    FocusManager.instance.primaryFocus?.unfocus();
                  }
                },
                onCanceled: () => setState(() => _menuOpen = false),
                onSelected: _tableAction,
                itemBuilder: (_) => [
                  const PopupMenuItem(value: 'copy', child: Text('复制表格')),
                  const PopupMenuItem(value: 'delete', child: Text('删除表格')),
                  const PopupMenuItem(value: 'moveDown', child: Text('下移一行')),
                ],
                child: const Material(
                  elevation: 2,
                  color: Colors.white,
                  shape: CircleBorder(),
                  child: Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(Icons.more_horiz, size: 20),
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}
