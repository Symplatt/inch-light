import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import 'box.dart';
import 'inline_code_padding.dart';

class BaselineProxy extends SingleChildRenderObjectWidget {
  const BaselineProxy({super.key, super.child, this.textStyle, this.padding});

  final TextStyle? textStyle;
  final EdgeInsets? padding;

  @override
  RenderBaselineProxy createRenderObject(BuildContext context) {
    return RenderBaselineProxy(null, textStyle!, padding);
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderBaselineProxy renderObject,
  ) {
    renderObject
      ..textStyle = textStyle!
      ..padding = padding!;
  }
}

class RenderBaselineProxy extends RenderProxyBox {
  RenderBaselineProxy(
    RenderParagraph? super.child,
    TextStyle textStyle,
    EdgeInsets? padding,
  ) : _prototypePainter = TextPainter(
        text: TextSpan(text: ' ', style: textStyle),
        textDirection: TextDirection.ltr,
        strutStyle: StrutStyle.fromTextStyle(textStyle, forceStrutHeight: true),
      );

  final TextPainter _prototypePainter;

  set textStyle(TextStyle value) {
    if (_prototypePainter.text!.style == value) {
      return;
    }
    _prototypePainter.text = TextSpan(text: ' ', style: value);
    markNeedsLayout();
  }

  EdgeInsets? _padding;

  set padding(EdgeInsets value) {
    if (_padding == value) {
      return;
    }
    _padding = value;
    markNeedsLayout();
  }

  @override
  double computeDistanceToActualBaseline(TextBaseline baseline) =>
      _prototypePainter.computeDistanceToActualBaseline(baseline);
  // SEE What happens + _padding?.top;

  @override
  void performLayout() {
    super.performLayout();
    _prototypePainter.layout();
  }

  @override
  void dispose() {
    super.dispose();
    _prototypePainter.dispose();
  }
}

class EmbedProxy extends SingleChildRenderObjectWidget {
  const EmbedProxy(Widget child, {super.key}) : super(child: child);

  @override
  RenderEmbedProxy createRenderObject(BuildContext context) =>
      RenderEmbedProxy(null);
}

class RenderEmbedProxy extends RenderProxyBox implements RenderContentProxyBox {
  RenderEmbedProxy(super.child);

  @override
  List<TextBox> getBoxesForSelection(TextSelection selection) {
    if (!selection.isCollapsed) {
      return <TextBox>[
        TextBox.fromLTRBD(0, 0, size.width, size.height, TextDirection.ltr),
      ];
    }

    final left = selection.extentOffset == 0 ? 0.0 : size.width;
    final right = selection.extentOffset == 0 ? 0.0 : size.width;
    return <TextBox>[
      TextBox.fromLTRBD(left, 0, right, size.height, TextDirection.ltr),
    ];
  }

  @override
  double getFullHeightForCaret(TextPosition position) => size.height;

  @override
  Offset getOffsetForCaret(TextPosition position, Rect caretPrototype) {
    assert(
      position.offset == 1 || position.offset == 0 || position.offset == -1,
    );
    return position.offset <= 0
        ? Offset.zero
        : Offset(size.width - caretPrototype.width, 0);
  }

  @override
  TextPosition getPositionForOffset(Offset offset) =>
      TextPosition(offset: offset.dx > size.width / 2 ? 1 : 0);

  @override
  TextRange getWordBoundary(TextPosition position) =>
      const TextRange(start: 0, end: 1);

  @override
  double get preferredLineHeight => size.height;
}

class RichTextProxy extends SingleChildRenderObjectWidget {
  /// Child argument should be an instance of RichText widget.
  const RichTextProxy({
    required RichText super.child,
    required this.textStyle,
    required this.textAlign,
    required this.textDirection,
    required this.locale,
    required this.strutStyle,
    required this.textScaler,
    this.textWidthBasis = TextWidthBasis.parent,
    this.textHeightBehavior,
    this.inlineCodeOffsets = const InlineCodeOffsetMapping(),
    required this.reserveCodeInset,
    super.key,
  });

  final TextStyle textStyle;
  final TextAlign textAlign;
  final TextDirection textDirection;
  final TextScaler textScaler;
  final Locale locale;
  final StrutStyle strutStyle;
  final TextWidthBasis textWidthBasis;
  final TextHeightBehavior? textHeightBehavior;
  final InlineCodeOffsetMapping inlineCodeOffsets;
  final bool reserveCodeInset;

  @override
  RenderParagraphProxy createRenderObject(BuildContext context) {
    return RenderParagraphProxy(
        null,
        textStyle,
        textAlign,
        textDirection,
        textScaler,
        strutStyle,
        locale,
        textWidthBasis,
        textHeightBehavior,
      )
      ..inlineCodeOffsets = inlineCodeOffsets
      ..reserveCodeInset = reserveCodeInset;
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderParagraphProxy renderObject,
  ) {
    renderObject
      ..textStyle = textStyle
      ..textAlign = textAlign
      ..textDirection = textDirection
      ..textScaler = textScaler
      ..locale = locale
      ..strutStyle = strutStyle
      ..textWidthBasis = textWidthBasis
      ..textHeightBehavior = textHeightBehavior
      ..inlineCodeOffsets = inlineCodeOffsets
      ..reserveCodeInset = reserveCodeInset;
  }
}

class RenderParagraphProxy extends RenderProxyBox
    implements RenderContentProxyBox {
  InlineCodeOffsetMapping inlineCodeOffsets = const InlineCodeOffsetMapping();
  RenderParagraphProxy(
    RenderParagraph? super.child,
    TextStyle textStyle,
    TextAlign textAlign,
    TextDirection textDirection,
    TextScaler textScaler,
    StrutStyle strutStyle,
    Locale locale,
    TextWidthBasis textWidthBasis,
    TextHeightBehavior? textHeightBehavior,
  ) : _prototypePainter = TextPainter(
        text: TextSpan(text: ' ', style: textStyle),
        textAlign: textAlign,
        textDirection: textDirection,
        textScaler: textScaler,
        strutStyle: strutStyle,
        locale: locale,
        textWidthBasis: textWidthBasis,
        textHeightBehavior: textHeightBehavior,
      );

  final TextPainter _prototypePainter;

  bool _reserveCodeInset = false;
  set reserveCodeInset(bool value) {
    if (_reserveCodeInset == value) return;
    _reserveCodeInset = value;
    markNeedsLayout();
  }

  set textStyle(TextStyle value) {
    if (_prototypePainter.text!.style == value) {
      return;
    }
    _prototypePainter.text = TextSpan(text: ' ', style: value);
    markNeedsLayout();
  }

  set textAlign(TextAlign value) {
    if (_prototypePainter.textAlign == value) {
      return;
    }
    _prototypePainter.textAlign = value;
    markNeedsLayout();
  }

  set textDirection(TextDirection value) {
    if (_prototypePainter.textDirection == value) {
      return;
    }
    _prototypePainter.textDirection = value;
    markNeedsLayout();
  }

  set textScaler(TextScaler value) {
    if (_prototypePainter.textScaler == value) {
      return;
    }
    _prototypePainter.textScaler = value;
    markNeedsLayout();
  }

  set strutStyle(StrutStyle value) {
    if (_prototypePainter.strutStyle == value) {
      return;
    }
    _prototypePainter.strutStyle = value;
    markNeedsLayout();
  }

  set locale(Locale value) {
    if (_prototypePainter.locale == value) {
      return;
    }
    _prototypePainter.locale = value;
    markNeedsLayout();
  }

  set textWidthBasis(TextWidthBasis value) {
    if (_prototypePainter.textWidthBasis == value) {
      return;
    }
    _prototypePainter.textWidthBasis = value;
    markNeedsLayout();
  }

  set textHeightBehavior(TextHeightBehavior? value) {
    if (_prototypePainter.textHeightBehavior == value) {
      return;
    }
    _prototypePainter.textHeightBehavior = value;
    markNeedsLayout();
  }

  @override
  RenderParagraph? get child => super.child as RenderParagraph?;

  @override
  double get preferredLineHeight => _prototypePainter.preferredLineHeight;

  double get _codeInset {
    if (!_reserveCodeInset) return 0;
    final size = child?.text.style?.fontSize ?? 18;
    return 5 * _prototypePainter.textScaler.scale(size) / size;
  }

  List<TextBox> _shiftBoxes(List<TextBox> boxes) => boxes
      .map(
        (box) => TextBox.fromLTRBD(
          box.left + _codeInset,
          box.top,
          box.right + _codeInset,
          box.bottom,
          box.direction,
        ),
      )
      .toList();

  @override
  void paint(PaintingContext context, Offset offset) {
    if (child != null)
      context.paintChild(child!, offset + Offset(_codeInset, 0));
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      child != null &&
      result.addWithPaintOffset(
        offset: Offset(_codeInset, 0),
        position: position,
        hitTest: (result, position) =>
            child!.hitTest(result, position: position),
      );

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    transform.translateByDouble(_codeInset, 0, 0, 1);
  }

  @override
  Offset getOffsetForCaret(TextPosition position, Rect caretPrototype) =>
      child!.getOffsetForCaret(
        inlineCodeOffsets.layoutPosition(position),
        caretPrototype,
      ) +
      Offset(_codeInset, 0);

  @override
  TextPosition getPositionForOffset(Offset offset) =>
      inlineCodeOffsets.documentPosition(
        child!.getPositionForOffset(offset - Offset(_codeInset, 0)),
      );

  @override
  double? getFullHeightForCaret(TextPosition position) =>
      child!.getFullHeightForCaret(inlineCodeOffsets.layoutPosition(position));

  @override
  TextRange getWordBoundary(TextPosition position) {
    final range = child!.getWordBoundary(
      inlineCodeOffsets.layoutPosition(position),
    );
    return TextRange(
      start: inlineCodeOffsets.toDocument(range.start),
      end: inlineCodeOffsets.toDocument(range.end),
    );
  }

  @override
  List<TextBox> getBoxesForSelection(TextSelection selection) => _shiftBoxes(
    child!.getBoxesForSelection(
      inlineCodeOffsets.layoutSelection(selection),
      boxHeightStyle: BoxHeightStyle.max,
    ),
  );

  List<TextBox> getInlineCodeBoxes(TextRange range) => _shiftBoxes(
    child!.getBoxesForSelection(
      TextSelection(
        baseOffset: inlineCodeOffsets.toLayout(
          range.start,
          includePadding: true,
        ),
        extentOffset: inlineCodeOffsets.toLayout(
          range.end,
          includePadding: false,
        ),
      ),
      boxHeightStyle: BoxHeightStyle.max,
    ),
  );

  @override
  void performLayout() {
    final inset = _codeInset;
    child!.layout(
      constraints.deflate(EdgeInsets.symmetric(horizontal: inset)),
      parentUsesSize: true,
    );
    size = constraints.constrain(
      Size(child!.size.width + inset * 2, child!.size.height),
    );
    _prototypePainter.layout(
      minWidth: constraints.minWidth,
      maxWidth: constraints.maxWidth,
    );
  }

  @override
  void dispose() {
    super.dispose();
    _prototypePainter.dispose();
  }
}
