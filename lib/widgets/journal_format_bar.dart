import 'package:flutter/material.dart';
import 'package:flutter_quill/flutter_quill.dart' as quill;

import '../constants/app_colors.dart';
import '../constants/journal_colors.dart';
import '../utils/journal_controller.dart';
import 'journal_format_icon.dart';
import 'journal_table.dart';

class JournalFormatBar extends StatelessWidget {
  const JournalFormatBar({
    super.key,
    required this.controller,
    required this.onFormat,
    required this.onTable,
    this.titleBold,
    this.onTitleBold,
    this.projectMode = false,
    this.alignToBody = false,
  });
  final quill.QuillController controller;
  final VoidCallback onFormat;
  final VoidCallback onTable;
  final bool projectMode;
  final bool alignToBody;
  final bool? titleBold;
  final VoidCallback? onTitleBold;

  bool _active(quill.Attribute attribute, [quill.Style? selectionStyle]) {
    if (attribute == quill.Attribute.bold && titleBold != null) {
      return titleBold!;
    }
    final value = (selectionStyle ?? controller.getSelectionStyle())
        .attributes[attribute.key]
        ?.value;
    if (attribute == quill.Attribute.leftAlignment) {
      return value == null || value == 'left';
    }
    if (attribute.key == quill.Attribute.background.key) return value != null;
    return value == attribute.value;
  }

  void _format(quill.Attribute attribute) {
    if (attribute.scope == quill.AttributeScope.inline &&
        controller is JournalController &&
        (controller as JournalController).clearInlineAtCaret(attribute)) {
      onFormat();
      return;
    }
    if (controller is JournalController) {
      final editor = controller as JournalController;
      if (attribute.key == quill.Attribute.blockQuote.key) {
        editor.toggleQuote();
        onFormat();
        return;
      }
      if (attribute.key == quill.Attribute.list.key) {
        editor.formatList(attribute);
        onFormat();
        return;
      }
      if (attribute.key == quill.Attribute.header.key && !_active(attribute)) {
        editor.clearHeadingEmphasis();
      }
    }
    final isAlignment = attribute.key == quill.Attribute.align.key;
    controller.formatSelection(
      !isAlignment && _active(attribute)
          ? quill.Attribute.clone(attribute, null)
          : attribute,
    );
    onFormat();
  }

  void _divider() {
    (controller as JournalController).insertDivider();
    onFormat();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth / 7;
      final selectionStyle = controller.getSelectionStyle();
      var buttonIndex = 0;
      Widget button(
        String label,
        Widget icon, {
        quill.Attribute? attribute,
        VoidCallback? action,
        bool? selectedOverride,
      }) {
        final selected =
            selectedOverride ??
            (attribute != null && _active(attribute, selectionStyle));
        final index = buttonIndex++;
        // Keep equal hit areas while distributing the seven glyphs between
        // the painted left and right edges shared with the editor.
        const glyphInset = 11.0;
        final glyphCenter =
            glyphInset + index * (constraints.maxWidth - 2 * glyphInset) / 6;
        final slotCenter = (index + 0.5) * width;
        final glyph = SizedBox.square(
          dimension: 26,
          child: Center(child: icon),
        );
        return SizedBox(
          width: width,
          height: 54,
          child: Semantics(
            selected: selected,
            child: IconButton(
              key: ValueKey('format-$label'),
              tooltip: label,
              onPressed: () {
                // Cells are plain-text editors with an independent selection.
                // The saved Quill selection still points into the prose.
                if (JournalTable.hasFocusedCell) return;
                (action ?? () => _format(attribute!))();
              },
              style: IconButton.styleFrom(
                overlayColor: Colors.transparent,
                iconSize: 24,
                backgroundColor: selected
                    ? const Color(0xFFEDEDED)
                    : Colors.transparent,
                foregroundColor: AppColors.textDark,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
                padding: EdgeInsets.zero,
              ),
              alignment:
                  !alignToBody &&
                      projectMode &&
                      attribute == quill.Attribute.inlineCode
                  ? Alignment.centerRight
                  : Alignment.center,
              icon: alignToBody
                  ? Transform.translate(
                      offset: Offset(glyphCenter - slotCenter, 0),
                      transformHitTests: false,
                      child: glyph,
                    )
                  : projectMode && attribute == quill.Attribute.inlineCode
                  ? Transform.translate(
                      offset: const Offset(2, 0),
                      child: glyph,
                    )
                  : glyph,
            ),
          ),
        );
      }

      return Material(
        color: Colors.white,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: Color(0xFFEBEBEB))),
          ),
          child: SingleChildScrollView(
            key: const ValueKey('record-format-scroll'),
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                button(
                  '一级标题',
                  const JournalFormatIcon(JournalFormatSymbol.h1),
                  attribute: quill.Attribute.h1,
                ),
                button(
                  '二级标题',
                  const JournalFormatIcon(JournalFormatSymbol.h2),
                  attribute: quill.Attribute.h2,
                ),
                button(
                  '三级标题',
                  const JournalFormatIcon(JournalFormatSymbol.h3),
                  attribute: quill.Attribute.h3,
                ),
                button(
                  '加粗',
                  const JournalFormatIcon(JournalFormatSymbol.bold),
                  attribute: quill.Attribute.bold,
                  action: titleBold == null ? null : onTitleBold,
                ),
                if (!projectMode)
                  button(
                    '引用',
                    const Icon(Icons.format_quote),
                    attribute: quill.Attribute.blockQuote,
                  ),
                button(
                  '有序列表',
                  const Icon(Icons.format_list_numbered),
                  attribute: quill.Attribute.ol,
                ),
                button(
                  '无序列表',
                  const JournalFormatIcon(JournalFormatSymbol.bullet),
                  attribute: quill.Attribute.ul,
                ),
                if (!projectMode)
                  button(
                    '复选框列表',
                    const Icon(Icons.checklist),
                    attribute: quill.Attribute.unchecked,
                    selectedOverride: ['checked', 'unchecked'].contains(
                      selectionStyle
                          .attributes[quill.Attribute.list.key]
                          ?.value,
                    ),
                  ),
                if (!projectMode)
                  button(
                    '倾斜',
                    const JournalFormatIcon(JournalFormatSymbol.italic),
                    attribute: quill.Attribute.italic,
                  ),
                if (!projectMode)
                  button(
                    '删除线',
                    const JournalFormatIcon(JournalFormatSymbol.strike),
                    attribute: quill.Attribute.strikeThrough,
                  ),
                if (!projectMode)
                  button(
                    '下划线',
                    const JournalFormatIcon(JournalFormatSymbol.underline),
                    attribute: quill.Attribute.underline,
                  ),
                if (!projectMode)
                  button(
                    '高亮',
                    const JournalFormatIcon(JournalFormatSymbol.highlight),
                    attribute: const quill.BackgroundAttribute(
                      journalHighlightHex,
                    ),
                  ),
                if (!projectMode)
                  button(
                    '分隔线',
                    const JournalFormatIcon(JournalFormatSymbol.divider),
                    action: _divider,
                  ),
                if (!projectMode)
                  button(
                    '上标',
                    const JournalFormatIcon(JournalFormatSymbol.superscript),
                    attribute: quill.Attribute.superscript,
                  ),
                if (!projectMode)
                  button(
                    '下标',
                    const JournalFormatIcon(JournalFormatSymbol.subscript),
                    attribute: quill.Attribute.subscript,
                  ),
                button(
                  '行内代码',
                  const JournalFormatIcon(JournalFormatSymbol.code),
                  attribute: quill.Attribute.inlineCode,
                ),
                if (!projectMode)
                  button(
                    '表格',
                    const JournalFormatIcon(JournalFormatSymbol.table),
                    action: onTable,
                  ),
                if (!projectMode)
                  button(
                    '居中对齐',
                    const JournalFormatIcon(JournalFormatSymbol.alignCenter),
                    attribute: quill.Attribute.centerAlignment,
                  ),
                if (!projectMode)
                  button(
                    '左对齐',
                    const JournalFormatIcon(JournalFormatSymbol.alignLeft),
                    attribute: quill.Attribute.leftAlignment,
                  ),
                if (!projectMode)
                  button(
                    '右对齐',
                    const JournalFormatIcon(JournalFormatSymbol.alignRight),
                    attribute: quill.Attribute.rightAlignment,
                  ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
