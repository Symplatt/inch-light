import 'package:flutter/material.dart';

import '../constants/app_colors.dart';
import '../constants/shortcut_guide.dart';
import 'app_dialog.dart';

class ShortcutGuideDialog extends StatelessWidget {
  const ShortcutGuideDialog({super.key});

  @override
  Widget build(BuildContext context) => DefaultTabController(
    length: shortcutGuideSections.length,
    child: AppAlertDialog(
      constraints: appListDialogConstraints,
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      title: const Text('快捷操作说明'),
      contentPadding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
      content: SizedBox(
        width: 320,
        height: 326,
        child: Column(
          children: [
            TabBar(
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
              labelPadding: EdgeInsets.zero,
              indicatorSize: TabBarIndicatorSize.label,
              indicatorColor: AppColors.textDark,
              dividerColor: AppColors.divider,
              tabs: [
                for (final section in shortcutGuideSections)
                  Tab(height: 44, text: section.title),
              ],
            ),
            const SizedBox(height: 12),
            Expanded(
              child: TabBarView(
                children: [
                  for (final section in shortcutGuideSections)
                    _ShortcutGuideSection(
                      key: PageStorageKey(section.title),
                      items: section.items,
                    ),
                ],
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
    ),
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
    child: ListView.separated(
      controller: _scroll,
      padding: const EdgeInsets.only(bottom: 12),
      itemCount: widget.items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (_, index) => Text(
        widget.items[index],
        style: const TextStyle(
          color: AppColors.textGrey,
          fontSize: 14,
          height: 1.55,
          fontWeight: FontWeight.w400,
        ),
      ),
    ),
  );
}
