import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/shortcut_guide.dart';
import 'app_dialog.dart';

class ShortcutGuideDialog extends StatefulWidget {
  const ShortcutGuideDialog({super.key});

  @override
  State<ShortcutGuideDialog> createState() => _ShortcutGuideDialogState();
}

class _ShortcutGuideDialogState extends State<ShortcutGuideDialog>
    with SingleTickerProviderStateMixin {
  late final _tabs = TabController(
    length: shortcutGuideSections.length,
    vsync: this,
  );
  final _pointers = <int>{};
  Offset? _start;
  bool _vertical = false;

  void _pointerDown(PointerDownEvent event) {
    _pointers.add(event.pointer);
    if (_pointers.length != 1) {
      _start = null;
      return;
    }
    _start = event.position;
    _vertical = false;
  }

  void _pointerMove(PointerMoveEvent event) {
    final start = _start;
    if (start == null) return;
    final delta = event.position - start;
    // Once scrolling is vertical, a sideways drift must not change pages.
    if (delta.dy.abs() > 12 && delta.dy.abs() >= delta.dx.abs()) {
      _vertical = true;
    }
  }

  void _pointerUp(PointerUpEvent event) {
    final start = _start;
    _pointers.remove(event.pointer);
    _start = null;
    if (start == null || _vertical) return;
    final delta = event.position - start;
    if (delta.dx.abs() < 56 || delta.dx.abs() < delta.dy.abs() * 2) return;
    final next = (_tabs.index + (delta.dx < 0 ? 1 : -1)).clamp(
      0,
      _tabs.length - 1,
    );
    if (next != _tabs.index) _tabs.animateTo(next);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AppAlertDialog(
    constraints: appListDialogConstraints,
    titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
    title: const Text('快捷操作说明'),
    contentPadding: const EdgeInsets.fromLTRB(12, 12, 24, 0),
    content: SizedBox(
      width: 320,
      height: 326,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: TabBar(
              controller: _tabs,
              isScrollable: true,
              tabAlignment: TabAlignment.start,
              padding: EdgeInsets.zero,
              overlayColor: const WidgetStatePropertyAll(Colors.transparent),
              splashFactory: NoSplash.splashFactory,
              labelColor: AppColors.textDark,
              unselectedLabelColor: AppColors.textGrey,
              labelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
              unselectedLabelStyle: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w400,
              ),
              labelPadding: const EdgeInsets.only(right: 24),
              indicatorSize: TabBarIndicatorSize.label,
              indicatorColor: AppColors.textDark,
              dividerColor: AppColors.divider,
              tabs: [
                for (final section in shortcutGuideSections)
                  Tab(
                    height:
                        (MediaQuery.textScalerOf(context).scale(14) * 1.4 + 16)
                            .clamp(48.0, double.infinity),
                    text: section.title,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: Listener(
              onPointerDown: _pointerDown,
              onPointerMove: _pointerMove,
              onPointerUp: _pointerUp,
              onPointerCancel: (event) {
                _pointers.remove(event.pointer);
                _start = null;
              },
              child: TabBarView(
                controller: _tabs,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (final section in shortcutGuideSections)
                    _ShortcutGuideSection(
                      key: PageStorageKey(section.title),
                      items: section.items,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
    actionsPadding: const EdgeInsets.fromLTRB(12, 4, 16, 8),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('关闭'),
      ),
    ],
  );
}

class _ShortcutGuideSection extends StatefulWidget {
  const _ShortcutGuideSection({super.key, required this.items});

  final List<String> items;

  @override
  State<_ShortcutGuideSection> createState() => _ShortcutGuideSectionState();
}

class _ShortcutGuideSectionState extends State<_ShortcutGuideSection> {
  final _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scrollbar(
    controller: _scroll,
    thickness: 3,
    child: ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.only(right: 12, bottom: 12),
      itemCount: widget.items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, index) => Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 12,
            child: Padding(
              padding: EdgeInsets.only(
                top:
                    (MediaQuery.textScalerOf(context).scale(14) * 1.55 - 4) / 2,
              ),
              child: const Align(
                alignment: Alignment.centerLeft,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: AppColors.textGrey,
                    shape: BoxShape.circle,
                  ),
                  child: SizedBox(width: 4, height: 4),
                ),
              ),
            ),
          ),
          Expanded(
            child: Text(
              widget.items[index],
              style: const TextStyle(
                color: AppColors.textGrey,
                fontSize: 14,
                height: 1.55,
                fontWeight: FontWeight.w400,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
