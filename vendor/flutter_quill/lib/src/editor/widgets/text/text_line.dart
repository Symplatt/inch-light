import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb, listEquals;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../flutter_quill.dart';
import '../../../common/utils/color.dart';
import '../../../common/utils/font.dart';
import '../../../common/utils/link_validator.dart';
import '../../../common/utils/platform.dart';
import '../../../document/nodes/container.dart' as container_node;
import '../../../document/nodes/leaf.dart' as leaf;
import '../box.dart';
import '../delegate.dart';
import '../keyboard_listener.dart';
import '../inline_code_padding.dart';
import '../proxy.dart';
import 'text_selection.dart';

class TextLine extends StatefulWidget {
  const TextLine({
    required this.line,
    required this.embedBuilder,
    required this.textSpanBuilder,
    required this.styles,
    required this.readOnly,
    required this.controller,
    required this.onLaunchUrl,
    required this.linkActionPicker,
    required this.composingRange,
    this.textDirection,
    this.customStyleBuilder,
    this.customRecognizerBuilder,
    this.customLinkPrefixes = const <String>[],
    this.transformLink,
    super.key,
  });

  final Line line;
  final TextDirection? textDirection;
  final EmbedsBuilder embedBuilder;
  final TextSpanBuilder textSpanBuilder;
  final DefaultStyles styles;
  final bool readOnly;
  final QuillController controller;
  final CustomStyleBuilder? customStyleBuilder;
  final CustomRecognizerBuilder? customRecognizerBuilder;
  final ValueChanged<String>? onLaunchUrl;
  final LinkActionPicker linkActionPicker;
  final List<String> customLinkPrefixes;
  final String Function(String link)? transformLink;
  final TextRange composingRange;

  @override
  State<TextLine> createState() => _TextLineState();
}

class _TextLineState extends State<TextLine> {
  bool _metaOrControlPressed = false;

  Widget? _cachedText;
  Object? _cachedConfiguration;
  List<Object>? _cachedLeaves;

  UniqueKey _richTextKey = UniqueKey();

  final _linkRecognizers = <Node, GestureRecognizer>{};
  var _inlineCodeOffsets = const InlineCodeOffsetMapping();

  QuillPressedKeys? _pressedKeys;

  void _pressedKeysChanged() {
    final newValue = _pressedKeys!.metaPressed || _pressedKeys!.controlPressed;
    if (_metaOrControlPressed != newValue) {
      setState(() {
        _metaOrControlPressed = newValue;
        _linkRecognizers
          ..forEach((key, value) {
            value.dispose();
          })
          ..clear();
      });
    }
  }

  bool get canLaunchLinks {
    // In readOnly mode users can launch links
    // by simply tapping (clicking) on them
    if (widget.readOnly) return true;

    // In editing mode it depends on the platform:

    // Desktop platforms (macOS, Linux, Windows):
    // only allow Meta (Control) + Click combinations
    if (isDesktopApp) {
      return _metaOrControlPressed;
    }
    // Mobile platforms (ios, android): always allow but we install a
    // long-press handler instead of a tap one. LongPress is followed by a
    // context menu with actions.
    return true;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _cachedText = null;
    if (_pressedKeys == null) {
      _pressedKeys = QuillPressedKeys.of(context);
      _pressedKeys!.addListener(_pressedKeysChanged);
    } else {
      _pressedKeys!.removeListener(_pressedKeysChanged);
      _pressedKeys = QuillPressedKeys.of(context);
      _pressedKeys!.addListener(_pressedKeysChanged);
    }
  }

  @override
  void didUpdateWidget(covariant TextLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.readOnly != widget.readOnly) {
      _richTextKey = UniqueKey();
      _linkRecognizers
        ..forEach((key, value) {
          value.dispose();
        })
        ..clear();
    }
  }

  @override
  void dispose() {
    _pressedKeys?.removeListener(_pressedKeysChanged);
    _linkRecognizers
      ..forEach((key, value) => value.dispose())
      ..clear();
    super.dispose();
  }

  /// Check if this line contains the placeholder attribute
  bool get isPlaceholderLine =>
      widget.line.toDelta().first.attributes?.containsKey('placeholder') ??
      false;

  @override
  Widget build(BuildContext context) {
    assert(debugCheckHasMediaQuery(context));

    // Selection changes rebuild every line. Keep unchanged paragraph text out
    // of span construction and shaping; embeds retain their live build path.
    if (widget.line.hasEmbed) {
      _cachedText = null;
      return _buildText(context);
    }
    final composing = widget.composingRange;
    final lineStart = composing.isValid && !composing.isCollapsed
        ? widget.line.documentOffset
        : 0;
    final localComposing =
        composing.isValid &&
            !composing.isCollapsed &&
            composing.start < lineStart + widget.line.length &&
            composing.end > lineStart
        ? (composing.start - lineStart, composing.end - lineStart)
        : null;
    final configuration = (
      widget.line,
      widget.line.style,
      widget.line.parent?.style,
      widget.styles,
      widget.textDirection,
      widget.readOnly,
      widget.textSpanBuilder,
      widget.customStyleBuilder,
      widget.customRecognizerBuilder,
      widget.controller,
      widget.controller.config.requireScriptFontFeatures,
      _metaOrControlPressed,
      localComposing,
    );
    final leaves = <Object>[
      for (final node in widget.line.children)
        (node, (node as leaf.QuillText).value, node.style),
    ];
    if (_cachedText != null &&
        configuration == _cachedConfiguration &&
        listEquals(leaves, _cachedLeaves)) {
      return _cachedText!;
    }
    _cachedConfiguration = configuration;
    _cachedLeaves = leaves;
    return _cachedText = _buildText(context);
  }

  Widget _buildText(BuildContext context) {
    if (widget.line.hasEmbed && widget.line.childCount == 1) {
      // Single child embeds can be expanded
      var embed = widget.line.children.single as Embed;
      // Creates correct node for custom embed
      if (embed.value.type == BlockEmbed.customType) {
        embed = Embed(CustomBlockEmbed.fromJsonString(embed.value.data));
      }
      final embedBuilder = widget.embedBuilder(embed);
      if (embedBuilder.expanded) {
        // Creates correct node for custom embed
        final lineStyle = _getLineStyle(widget.styles);
        return EmbedProxy(
          embedBuilder.build(
            context,
            EmbedContext(
              controller: widget.controller,
              node: embed,
              readOnly: widget.readOnly,
              inline: false,
              textStyle: lineStyle,
            ),
          ),
        );
      }
    }
    final padding = <InlineCodePadding>[];
    var offset = 0;
    var inCode = false;
    for (final node in widget.line.children) {
      final code =
          node is leaf.QuillText &&
          node.style.attributes[Attribute.inlineCode.key]?.value == true;
      if (code != inCode) {
        if (offset != 0 || !code) {
          padding.add(InlineCodePadding(offset, leading: code));
        }
        inCode = code;
      }
      offset += node.length;
    }
    if (inCode) padding.add(InlineCodePadding(offset, leading: false));
    _inlineCodeOffsets = InlineCodeOffsetMapping(padding);
    final textSpan = _getTextSpanForWholeLine();
    final isList = widget.line.style.attributes.containsKey(Attribute.list.key);
    var strutTextStyle = textSpan.style ?? const TextStyle();
    if (isList) {
      var maximumSize = strutTextStyle.fontSize ?? 18;
      void includeSpan(InlineSpan span, TextStyle inherited) {
        final style = inherited.merge(span.style);
        final size = style.fontSize ?? maximumSize;
        if (size > maximumSize) maximumSize = size;
        if (span is TextSpan) {
          for (final child in span.children ?? const <InlineSpan>[]) {
            includeSpan(child, style);
          }
        }
      }

      includeSpan(textSpan, strutTextStyle);
      strutTextStyle = strutTextStyle.copyWith(fontSize: maximumSize);
    }
    // Font fallback must not move a list row when Latin text joins Han text.
    // Reserve the largest explicit inline size so styled text still fits.
    final strutStyle = StrutStyle.fromTextStyle(
      strutTextStyle,
      forceStrutHeight: isList,
    );
    final textAlign = _getTextAlign();
    final child = RichText(
      key: _richTextKey,
      text: textSpan,
      textAlign: textAlign,
      textDirection: widget.textDirection,
      strutStyle: strutStyle,
      textScaler: MediaQuery.textScalerOf(context),
    );
    return RichTextProxy(
      textStyle: textSpan.style ?? const TextStyle(),
      textAlign: textAlign,
      textDirection: widget.textDirection!,
      strutStyle: strutStyle,
      locale: Localizations.localeOf(context),
      textScaler: MediaQuery.textScalerOf(context),
      inlineCodeOffsets: _inlineCodeOffsets,
      // List items share a marker gutter and must start at the same x position.
      reserveCodeInset: !isList && padding.isNotEmpty,
      child: child,
    );
  }

  InlineSpan _getTextSpanForWholeLine() {
    var lineStyle = _getLineStyle(widget.styles);
    if (!widget.line.hasEmbed) {
      return _buildTextSpan(
        widget.styles,
        widget.line.children,
        lineStyle,
        widget.textSpanBuilder,
      );
    }

    // The line could contain more than one Embed & more than one Text
    final textSpanChildren = <InlineSpan>[];
    var textNodes = LinkedList<Node>();
    var fragmentOffset = 0;
    var nodeOffset = 0;
    for (var child in widget.line.children) {
      if (child is Embed) {
        if (textNodes.isNotEmpty) {
          textSpanChildren.add(
            _buildTextSpan(
              widget.styles,
              textNodes,
              lineStyle,
              widget.textSpanBuilder,
              lineOffset: fragmentOffset,
            ),
          );
          textNodes = LinkedList<Node>();
        }
        // Creates correct node for custom embed
        if (child.value.type == BlockEmbed.customType) {
          child = Embed(CustomBlockEmbed.fromJsonString(child.value.data))
            ..applyStyle(child.style);
        }

        if (child.value.type == BlockEmbed.formulaType) {
          lineStyle = lineStyle.merge(
            _getInlineTextStyle(
              child.style,
              widget.styles,
              widget.line.style,
              false,
            ),
          );
        }

        final embedBuilder = widget.embedBuilder(child);
        final embedWidget = EmbedProxy(
          embedBuilder.build(
            context,
            EmbedContext(
              controller: widget.controller,
              node: child,
              readOnly: widget.readOnly,
              inline: true,
              textStyle: lineStyle,
            ),
          ),
        );
        final embed = embedBuilder.buildWidgetSpan(embedWidget);
        textSpanChildren.add(embed);
        nodeOffset += child.length;
        fragmentOffset = nodeOffset;
        continue;
      }

      // here child is Text node and its value is cloned
      textNodes.add(child.clone());
      nodeOffset += child.length;
    }

    if (textNodes.isNotEmpty) {
      textSpanChildren.add(
        _buildTextSpan(
          widget.styles,
          textNodes,
          lineStyle,
          widget.textSpanBuilder,
          lineOffset: fragmentOffset,
        ),
      );
    }

    return TextSpan(style: lineStyle, children: textSpanChildren);
  }

  TextAlign _getTextAlign() {
    final alignment = widget.line.style.attributes[Attribute.align.key];
    if (alignment == Attribute.leftAlignment) {
      return TextAlign.start;
    } else if (alignment == Attribute.centerAlignment) {
      return TextAlign.center;
    } else if (alignment == Attribute.rightAlignment) {
      return TextAlign.end;
    } else if (alignment == Attribute.justifyAlignment) {
      return TextAlign.justify;
    }
    // Fill wrapped prose lines to both margins without altering stored deltas.
    // Headings, code and explicit alignment retain their original layout.
    final attrs = widget.line.style.attributes;
    return attrs.containsKey(Attribute.header.key) ||
            attrs.containsKey(Attribute.codeBlock.key)
        ? TextAlign.start
        : TextAlign.justify;
  }

  InlineSpan _buildTextSpan(
    DefaultStyles defaultStyles,
    LinkedList<Node> nodes,
    TextStyle lineStyle,
    TextSpanBuilder textSpanBuilder, {
    int lineOffset = 0,
  }) {
    if (nodes.isEmpty && kIsWeb) {
      nodes = LinkedList<Node>()..add(leaf.QuillText());
    }

    final isComposingRangeOutOfLine =
        !widget.composingRange.isValid ||
        widget.composingRange.isCollapsed ||
        (widget.composingRange.start < widget.line.documentOffset ||
            widget.composingRange.end >
                widget.line.documentOffset + widget.line.length);

    final children = <InlineSpan>[];
    var offset = lineOffset;
    void addPadding(int position, bool leading) {
      if (!_inlineCodeOffsets.padding.any(
        (item) => item.offset == position && item.leading == leading,
      ))
        return;
      // At paragraph start reserve only the background inset; other boundaries
      // keep a small outside gap as well as the inset.
      // The proxy maps these decorative glyphs out of all editing
      // coordinates; storage, copying and IME text remain unchanged.
      if (leading && position == 0) return;
      final size = lineStyle.fontSize ?? 18;
      final scale = MediaQuery.textScalerOf(context).scale(size) / size;
      children.add(
        TextSpan(
          text: '\u00a0',
          semanticsLabel: '',
          style: TextStyle(
            fontSize: 0,
            letterSpacing: (leading && position == 0 ? 5 : 8) * scale,
            wordSpacing: 0,
            color: Colors.transparent,
            backgroundColor: Colors.transparent,
            decoration: TextDecoration.none,
          ),
        ),
      );
    }

    for (final node in nodes) {
      addPadding(offset, true);
      final child = _getTextSpanFromNode(
        defaultStyles,
        node,
        lineStyle,
        textSpanBuilder,
      );
      final isNodeInComposingRange =
          !isComposingRangeOutOfLine &&
          node.documentOffset <= widget.composingRange.start &&
          widget.composingRange.end <= node.documentOffset + node.length;
      children.addAll(
        isNodeInComposingRange
            ? _splitAndApplyComposingStyle(node, child, textSpanBuilder)
            : [child],
      );
      offset += node.length;
      addPadding(offset, false);
    }
    return TextSpan(children: children, style: lineStyle);
  }

  // split the text nodes into composing and non-composing nodes
  // and apply the composing style to the composing nodes
  List<InlineSpan> _splitAndApplyComposingStyle(
    Node node,
    InlineSpan child,
    TextSpanBuilder textSpanBuilder,
  ) {
    assert(widget.composingRange.isValid && !widget.composingRange.isCollapsed);

    final composingStart = widget.composingRange.start - node.documentOffset;
    final composingEnd = widget.composingRange.end - node.documentOffset;
    final text = child.toPlainText();

    final textBefore = text.substring(0, composingStart);
    final textComposing = text.substring(composingStart, composingEnd);
    final textAfter = text.substring(composingEnd);

    final composingStyle =
        child.style?.merge(
          const TextStyle(decoration: TextDecoration.underline),
        ) ??
        const TextStyle(decoration: TextDecoration.underline);

    final isLink = node.style.attributes[Attribute.link.key]?.value != null;
    final recognizer = _getRecognizer(node, isLink);

    return [
      textSpanBuilder(context, node, 0, textBefore, child.style, recognizer),
      textSpanBuilder(
        context,
        node,
        composingStart,
        textComposing,
        composingStyle,
        recognizer,
      ),
      textSpanBuilder(
        context,
        node,
        composingEnd,
        textAfter,
        child.style,
        recognizer,
      ),
    ];
  }

  TextStyle _getLineStyle(DefaultStyles defaultStyles) {
    var textStyle = const TextStyle();

    if (widget.line.style.containsKey(Attribute.placeholder.key)) {
      return defaultStyles.placeHolder!.style;
    }

    final header = widget.line.style.attributes[Attribute.header.key];
    final m = <Attribute, TextStyle>{
      Attribute.h1: defaultStyles.h1!.style,
      Attribute.h2: defaultStyles.h2!.style,
      Attribute.h3: defaultStyles.h3!.style,
      Attribute.h4: defaultStyles.h4!.style,
      Attribute.h5: defaultStyles.h5!.style,
      Attribute.h6: defaultStyles.h6!.style,
    };

    textStyle = textStyle.merge(m[header] ?? defaultStyles.paragraph!.style);

    // Only retrieve exclusive block format for the line style purpose
    Attribute? block;
    widget.line.style.getBlocksExceptHeader().forEach((key, value) {
      if (Attribute.exclusiveBlockKeys.contains(key)) {
        block = value;
      }
    });

    TextStyle? toMerge;
    if (block == Attribute.blockQuote) {
      toMerge = defaultStyles.quote!.style;
    } else if (block == Attribute.codeBlock) {
      toMerge = defaultStyles.code!.style;
    } else if (block?.key == Attribute.list.key) {
      toMerge = defaultStyles.lists!.style;
    }

    textStyle = textStyle.merge(toMerge);
    // A list inside a quote keeps the quote color regardless of attribute order.
    if (widget.line.toDelta().last.attributes?[Attribute.blockQuote.key] ==
        true) {
      textStyle = textStyle.copyWith(color: defaultStyles.quote!.style.color);
    }

    final lineHeight = widget.line.style.attributes[Attribute.lineHeight.key];
    final x = <Attribute, TextStyle>{
      LineHeightAttribute.lineHeightNormal:
          defaultStyles.lineHeightNormal!.style,
      LineHeightAttribute.lineHeightTight: defaultStyles.lineHeightTight!.style,
      LineHeightAttribute.lineHeightOneAndHalf:
          defaultStyles.lineHeightOneAndHalf!.style,
      LineHeightAttribute.lineHeightDouble:
          defaultStyles.lineHeightDouble!.style,
    };

    // If the lineHeight attribute isn't null, then get just the height param instead whole TextStyle
    // to avoid modify the current style of the text line
    textStyle = textStyle.merge(
      textStyle.copyWith(height: x[lineHeight]?.height),
    );

    textStyle = _applyCustomAttributes(textStyle, widget.line.style.attributes);

    if (isPlaceholderLine) {
      final oldStyle = textStyle;
      textStyle = defaultStyles.placeHolder!.style;
      textStyle = textStyle.merge(
        oldStyle.copyWith(
          color: textStyle.color,
          backgroundColor: textStyle.backgroundColor,
          background: textStyle.background,
        ),
      );
    }

    return textStyle;
  }

  TextStyle _applyCustomAttributes(
    TextStyle textStyle,
    Map<String, Attribute> attributes,
  ) {
    if (widget.customStyleBuilder == null) {
      return textStyle;
    }
    for (final key in attributes.keys) {
      final attr = attributes[key];
      if (attr != null) {
        /// Custom Attribute
        final customAttr = widget.customStyleBuilder!.call(attr);
        textStyle = textStyle.merge(customAttr);
      }
    }
    return textStyle;
  }

  /// Processes subscript and superscript attributed text.
  ///
  /// Reduces text fontSize and shifts down or up. Increases fontWeight to maintain balance with normal text.
  /// Outputs characters individually to allow correct caret positioning and text selection.
  InlineSpan _scriptSpan(
    String text,
    bool superScript,
    bool isBold,
    TextStyle style,
    DefaultStyles defaultStyles,
  ) {
    assert(text.isNotEmpty);
    //
    final lineStyle = style.fontSize == null || style.fontWeight == null
        ? _getLineStyle(defaultStyles)
        : null;
    final baseWeight =
        style.fontWeight ?? lineStyle?.fontWeight ?? FontWeight.normal;
    // Preserve the configured emphasis weight on explicitly bold text.
    final fontWeight = isBold
        ? baseWeight
        : FontWeight.lerp(baseWeight, FontWeight.w900, 0.25);
    final fontSize = style.fontSize ?? lineStyle?.fontSize ?? 16;
    final y = (superScript ? -0.4 : 0.14) * fontSize;
    final charStyle = style.copyWith(
      fontFeatures: <FontFeature>[],
      fontWeight: fontWeight,
      fontSize: fontSize * 0.7,
    );
    //
    final offset = Offset(0, y);
    final children = <WidgetSpan>[];
    for (final c in text.characters) {
      children.add(
        WidgetSpan(
          child: Transform.translate(
            offset: offset,
            child: Text(c, style: charStyle),
          ),
        ),
      );
    }
    //
    if (children.length > 1) {
      return TextSpan(children: children);
    }
    return children[0];
  }

  InlineSpan _getTextSpanFromNode(
    DefaultStyles defaultStyles,
    Node node,
    TextStyle lineStyle,
    TextSpanBuilder textSpanBuilder,
  ) {
    final textNode = node as leaf.QuillText;
    final nodeStyle = textNode.style;
    final isLink =
        nodeStyle.containsKey(Attribute.link.key) &&
        nodeStyle.attributes[Attribute.link.key]!.value != null;
    var style = _getInlineTextStyle(
      nodeStyle,
      defaultStyles,
      widget.line.style,
      isLink,
    );
    // Keep the editable space and both code insets. Only its advance changes,
    // so selection, composing ranges and clipboard offsets stay unchanged.
    bool isCode(Node? n) =>
        n is leaf.QuillText &&
        n.style.attributes[Attribute.inlineCode.key]?.value == true;
    if (textNode.value == ' ' &&
        !isCode(node) &&
        isCode(node.previous) &&
        isCode(node.next)) {
      final resolved = lineStyle.merge(style);
      final space = TextPainter(
        text: TextSpan(text: ' ', style: resolved),
        textDirection: widget.textDirection,
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      style = style.copyWith(
        letterSpacing: (resolved.letterSpacing ?? 0) - space.width / 2,
      );
      space.dispose();
    }
    if (widget.controller.config.requireScriptFontFeatures == false &&
        textNode.value.isNotEmpty) {
      if (nodeStyle.containsKey(Attribute.script.key)) {
        final attr = nodeStyle.attributes[Attribute.script.key];
        if (attr == Attribute.superscript || attr == Attribute.subscript) {
          return _scriptSpan(
            textNode.value,
            attr == Attribute.superscript,
            nodeStyle.attributes[Attribute.bold.key]?.value == true,
            style,
            defaultStyles,
          );
        }
      }
    }

    final recognizer = _getRecognizer(node, isLink);
    return textSpanBuilder(
      context,
      textNode,
      0,
      textNode.value,
      style,
      recognizer,
    );
  }

  TextStyle _getInlineTextStyle(
    Style nodeStyle,
    DefaultStyles defaultStyles,
    Style lineStyle,
    bool isLink,
  ) {
    var res = const TextStyle(); // This is inline text style
    final color = nodeStyle.attributes[Attribute.color.key];

    <String, TextStyle?>{
      Attribute.bold.key: defaultStyles.bold,
      Attribute.italic.key: defaultStyles.italic,
      Attribute.small.key: defaultStyles.small,
      Attribute.link.key: defaultStyles.link,
      Attribute.underline.key: defaultStyles.underline,
      Attribute.strikeThrough.key: defaultStyles.strikeThrough,
    }.forEach((k, s) {
      if (nodeStyle.values.any((v) => v.key == k)) {
        if (k == Attribute.underline.key || k == Attribute.strikeThrough.key) {
          var textColor = defaultStyles.color;
          if (color?.value is String) {
            textColor = stringToColor(color?.value, textColor, defaultStyles);
          }
          res = _merge(
            res.copyWith(decorationColor: textColor),
            s!.copyWith(decorationColor: textColor),
          );
        } else if (k == Attribute.link.key && !isLink) {
          // null value for link should be ignored
          // i.e. nodeStyle.attributes[Attribute.link.key]!.value == null
        } else {
          res = _merge(res, s!);
        }
      }
    });

    if (nodeStyle.containsKey(Attribute.script.key)) {
      if (nodeStyle.attributes.values.contains(Attribute.subscript)) {
        res = _merge(res, defaultStyles.subscript!);
      } else if (nodeStyle.attributes.values.contains(Attribute.superscript)) {
        res = _merge(res, defaultStyles.superscript!);
      }
    }

    if (nodeStyle.containsKey(Attribute.inlineCode.key)) {
      final codeStyle = defaultStyles.inlineCode!.styleFor(lineStyle);
      final size = codeStyle.fontSize;
      final bodySize = _getLineStyle(defaultStyles).fontSize;
      // Retain the existing adjustment, then compare the displayed sizes.
      final displayedSize =
          size != null && bodySize != null && bodySize - size >= 2
          ? size + 1
          : size;
      res = _merge(
        res,
        displayedSize != null &&
                bodySize != null &&
                bodySize - displayedSize >= 2
            ? codeStyle.copyWith(fontSize: displayedSize + 1)
            : codeStyle.copyWith(fontSize: displayedSize),
      );
    }

    final font = nodeStyle.attributes[Attribute.font.key];
    if (font != null && font.value != null) {
      res = res.merge(TextStyle(fontFamily: font.value));
    }

    final size = nodeStyle.attributes[Attribute.size.key];
    if (size != null && size.value != null) {
      switch (size.value) {
        case 'small':
          res = res.merge(defaultStyles.sizeSmall);
          break;
        case 'large':
          res = res.merge(defaultStyles.sizeLarge);
          break;
        case 'huge':
          res = res.merge(defaultStyles.sizeHuge);
          break;
        default:
          res = res.merge(TextStyle(fontSize: getFontSize(size.value)));
      }
    }

    if (color != null && color.value != null) {
      var textColor = defaultStyles.color;
      if (color.value is String) {
        textColor = stringToColor(color.value, null, defaultStyles);
      }
      if (textColor != null) {
        res = res.merge(TextStyle(color: textColor));
      }
    }

    final background = nodeStyle.attributes[Attribute.background.key];
    if (background != null && background.value != null) {
      final backgroundColor = stringToColor(
        background.value,
        null,
        defaultStyles,
      );
      res = res.merge(TextStyle(backgroundColor: backgroundColor));
    }

    res = _applyCustomAttributes(res, nodeStyle.attributes);
    return res;
  }

  GestureRecognizer? _getRecognizer(Node segment, bool isLink) {
    if (_linkRecognizers.containsKey(segment)) {
      return _linkRecognizers[segment]!;
    }

    if (widget.customRecognizerBuilder != null) {
      final textNode = segment as leaf.QuillText;
      final nodeStyle = textNode.style;

      nodeStyle.attributes.forEach((key, value) {
        final recognizer = widget.customRecognizerBuilder!.call(value, segment);
        if (recognizer != null) {
          _linkRecognizers[segment] = recognizer;
          return;
        }
      });
    }

    if (_linkRecognizers.containsKey(segment)) {
      return _linkRecognizers[segment]!;
    }

    if (isLink && canLaunchLinks) {
      if (isDesktop || widget.readOnly) {
        _linkRecognizers[segment] = TapGestureRecognizer()
          ..onTap = () => _tapNodeLink(segment);
      } else {
        _linkRecognizers[segment] = LongPressGestureRecognizer()
          ..onLongPress = () => _longPressLink(segment);
      }
    }
    return _linkRecognizers[segment];
  }

  Future<void> _launchUrl(String url) async {
    await launchUrl(Uri.parse(url));
  }

  void _tapNodeLink(Node node) {
    final link = node.style.attributes[Attribute.link.key]!.value;

    _tapLink(link);
  }

  String _transformLink(String link) {
    final isValidLink = LinkValidator.validate(
      link,
      legacyAddationalLinkPrefixes: widget.customLinkPrefixes,
    );
    if (!isValidLink) {
      link = 'https://$link';
    }
    return link;
  }

  void _tapLink(final String? inputLink) {
    var link = inputLink?.trim();
    if (link == null) {
      return;
    }

    final transformLink = widget.transformLink ?? _transformLink;
    link = transformLink(link);

    final launchUrl = widget.onLaunchUrl ?? _launchUrl;
    launchUrl(link);
  }

  Future<void> _longPressLink(Node node) async {
    final link = node.style.attributes[Attribute.link.key]!.value!;
    final action = await widget.linkActionPicker(node);
    switch (action) {
      case LinkMenuAction.launch:
        _tapLink(link);
        break;
      case LinkMenuAction.copy:
        Clipboard.setData(ClipboardData(text: link));
        break;
      case LinkMenuAction.remove:
        final range = getLinkRange(node);
        widget.controller.formatText(
          range.start,
          range.end - range.start,
          Attribute.link,
        );
        break;
      case LinkMenuAction.none:
        break;
    }
  }

  TextStyle _merge(TextStyle a, TextStyle b) {
    final decorations = <TextDecoration?>[];
    if (a.decoration != null) {
      decorations.add(a.decoration);
    }
    if (b.decoration != null) {
      decorations.add(b.decoration);
    }
    return a
        .merge(b)
        .apply(
          decoration: TextDecoration.combine(
            List.castFrom<dynamic, TextDecoration>(decorations),
          ),
        );
  }
}

class EditableTextLine extends RenderObjectWidget {
  const EditableTextLine(
    this.line,
    this.leading,
    this.body,
    this.horizontalSpacing,
    this.verticalSpacing,
    this.textDirection,
    this.textSelection,
    this.color,
    this.enableInteractiveSelection,
    this.hasFocus,
    this.devicePixelRatio,
    this.cursorCont,
    this.inlineCodeStyle,
    this.decoration, {
    super.key,
  });

  final Line line;
  final Widget? leading;
  final Widget body;
  final HorizontalSpacing horizontalSpacing;
  final VerticalSpacing verticalSpacing;
  final TextDirection textDirection;
  final TextSelection textSelection;
  final Color color;
  final bool enableInteractiveSelection;
  final bool hasFocus;
  final double devicePixelRatio;
  final CursorCont cursorCont;
  final InlineCodeStyle inlineCodeStyle;
  final BoxDecoration? decoration;

  @override
  RenderObjectElement createElement() {
    return _TextLineElement(this);
  }

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderEditableTextLine(
      line,
      textDirection,
      textSelection,
      enableInteractiveSelection,
      hasFocus,
      devicePixelRatio,
      _getPadding(),
      color,
      cursorCont,
      inlineCodeStyle,
      decoration,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderEditableTextLine renderObject,
  ) {
    renderObject
      ..setLine(line)
      ..setPadding(_getPadding())
      ..setTextDirection(textDirection)
      ..setTextSelection(textSelection)
      ..setColor(color)
      ..setEnableInteractiveSelection(enableInteractiveSelection)
      ..hasFocus = hasFocus
      ..setDevicePixelRatio(devicePixelRatio)
      ..setCursorCont(cursorCont)
      ..setInlineCodeStyle(inlineCodeStyle)
      ..setDecoration(decoration);
  }

  EdgeInsetsGeometry _getPadding() {
    return EdgeInsetsDirectional.only(
      start: horizontalSpacing.left,
      end: horizontalSpacing.right,
      top: verticalSpacing.top,
      bottom: verticalSpacing.bottom,
    );
  }
}

enum TextLineSlot { leading, body }

class RenderEditableTextLine extends RenderEditableBox {
  /// Creates new editable paragraph render box.
  RenderEditableTextLine(
    this.line,
    this.textDirection,
    this.textSelection,
    this.enableInteractiveSelection,
    bool hasFocus,
    this.devicePixelRatio,
    this.padding,
    this.color,
    this.cursorCont,
    this.inlineCodeStyle,
    this.decoration,
  ) : _hasFocus = hasFocus;

  RenderBox? _leading;
  RenderContentProxyBox? _body;
  Line line;
  TextDirection textDirection;
  TextSelection textSelection;
  Color color;
  bool enableInteractiveSelection;
  bool _hasFocus;
  bool get hasFocus => _hasFocus;
  set hasFocus(bool value) {
    if (_hasFocus == value) return;
    _hasFocus = value;
    safeMarkNeedsPaint();
  }

  double devicePixelRatio;
  EdgeInsetsGeometry padding;
  CursorCont cursorCont;
  EdgeInsets? _resolvedPadding;
  bool? _containsCursor;
  List<TextBox>? _selectedRects;
  late Rect _caretPrototype;
  InlineCodeStyle inlineCodeStyle;
  BoxDecoration? decoration;
  final Map<TextLineSlot, RenderBox> children = <TextLineSlot, RenderBox>{};

  Iterable<RenderBox> get _children sync* {
    if (_leading != null) {
      yield _leading!;
    }
    if (_body != null) {
      yield _body!;
    }
  }

  void setCursorCont(CursorCont c) {
    if (cursorCont == c) {
      return;
    }
    cursorCont = c;
    markNeedsLayout();
  }

  void setDevicePixelRatio(double d) {
    if (devicePixelRatio == d) {
      return;
    }
    devicePixelRatio = d;
    markNeedsLayout();
  }

  void setEnableInteractiveSelection(bool val) {
    if (enableInteractiveSelection == val) {
      return;
    }

    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  void setColor(Color c) {
    if (color == c) {
      return;
    }

    color = c;
    if (containsTextSelection()) {
      safeMarkNeedsPaint();
    }
  }

  void setTextSelection(TextSelection t) {
    if (textSelection == t) {
      return;
    }

    final containsSelection = containsTextSelection();
    if (_attachedToCursorController) {
      cursorCont.removeListener(markNeedsLayout);
      cursorCont.color.removeListener(safeMarkNeedsPaint);
      _attachedToCursorController = false;
    }

    textSelection = t;
    _selectedRects = null;
    _containsCursor = null;
    if (attached && containsCursor()) {
      cursorCont.addListener(markNeedsLayout);
      cursorCont.color.addListener(safeMarkNeedsPaint);
      _attachedToCursorController = true;
    }

    if (containsSelection || containsTextSelection()) {
      safeMarkNeedsPaint();
    }
  }

  void setTextDirection(TextDirection t) {
    if (textDirection == t) {
      return;
    }
    textDirection = t;
    _resolvedPadding = null;
    markNeedsLayout();
  }

  void setLine(Line l) {
    if (line == l) {
      return;
    }
    line = l;
    _containsCursor = null;
    markNeedsLayout();
  }

  void setPadding(EdgeInsetsGeometry p) {
    assert(p.isNonNegative);
    if (padding == p) {
      return;
    }
    padding = p;
    _resolvedPadding = null;
    markNeedsLayout();
  }

  void setLeading(RenderBox? l) {
    _leading = _updateChild(_leading, l, TextLineSlot.leading);
  }

  void setBody(RenderContentProxyBox? b) {
    _body = _updateChild(_body, b, TextLineSlot.body) as RenderContentProxyBox?;
  }

  void setInlineCodeStyle(InlineCodeStyle newStyle) {
    if (inlineCodeStyle == newStyle) return;
    inlineCodeStyle = newStyle;
    markNeedsLayout();
  }

  void setDecoration(BoxDecoration? newDecoration) {
    if (decoration == newDecoration) return;
    decoration = newDecoration;
    markNeedsPaint();
  }

  // Start selection implementation

  bool containsTextSelection() {
    return line.documentOffset <= textSelection.end &&
        textSelection.start <= line.documentOffset + line.length - 1;
  }

  bool containsCursor() {
    return _containsCursor ??= cursorCont.isFloatingCursorActive
        ? line.containsOffset(
            cursorCont.floatingCursorTextPosition.value!.offset,
          )
        : textSelection.isCollapsed &&
              line.containsOffset(textSelection.baseOffset);
  }

  RenderBox? _updateChild(
    RenderBox? old,
    RenderBox? newChild,
    TextLineSlot slot,
  ) {
    if (old != null) {
      dropChild(old);
      children.remove(slot);
    }
    if (newChild != null) {
      children[slot] = newChild;
      adoptChild(newChild);
    }
    return newChild;
  }

  List<TextBox> _getBoxes(TextSelection textSelection) {
    final parentData = _body!.parentData as BoxParentData?;
    return _body!
        .getBoxesForSelection(textSelection)
        .map((box) {
          return TextBox.fromLTRBD(
            box.left + parentData!.offset.dx,
            box.top + parentData.offset.dy,
            box.right + parentData.offset.dx,
            box.bottom + parentData.offset.dy,
            box.direction,
          );
        })
        .toList(growable: false);
  }

  void _resolvePadding() {
    if (_resolvedPadding != null) {
      return;
    }
    _resolvedPadding = padding.resolve(textDirection);
    assert(_resolvedPadding!.isNonNegative);
  }

  @override
  TextSelectionPoint getBaseEndpointForSelection(TextSelection textSelection) {
    return _getEndpointForSelection(textSelection, true);
  }

  @override
  TextSelectionPoint getExtentEndpointForSelection(
    TextSelection textSelection,
  ) {
    return _getEndpointForSelection(textSelection, false);
  }

  TextSelectionPoint _getEndpointForSelection(
    TextSelection textSelection,
    bool first,
  ) {
    if (textSelection.isCollapsed) {
      return TextSelectionPoint(
        Offset(0, preferredLineHeight(textSelection.extent)) +
            getOffsetForCaret(textSelection.extent),
        null,
      );
    }
    final boxes = _getBoxes(textSelection);
    assert(boxes.isNotEmpty);
    final targetBox = first ? boxes.first : boxes.last;
    return TextSelectionPoint(
      Offset(first ? targetBox.start : targetBox.end, targetBox.bottom),
      targetBox.direction,
    );
  }

  @override
  TextRange getLineBoundary(TextPosition position) {
    final lineDy = getOffsetForCaret(
      position,
    ).translate(0, 0.5 * preferredLineHeight(position)).dy;
    final lineBoxes =
        _getBoxes(TextSelection(baseOffset: 0, extentOffset: line.length - 1))
            .where((element) => element.top < lineDy && element.bottom > lineDy)
            .toList(growable: false);
    return TextRange(
      start: getPositionForOffset(Offset(lineBoxes.first.left, lineDy)).offset,
      end: getPositionForOffset(Offset(lineBoxes.last.right, lineDy)).offset,
    );
  }

  @override
  Offset getOffsetForCaret(TextPosition position) {
    return _body!.getOffsetForCaret(position, _caretPrototype) +
        (_body!.parentData as BoxParentData).offset;
  }

  @override
  TextPosition? getPositionAbove(TextPosition position) {
    double? maxOffset;
    double limit() => maxOffset ??=
        _body!.semanticBounds.height / preferredLineHeight(position) + 1;
    bool checkLimit(double offset) => offset < 4.0 ? false : offset > limit();

    /// Move up by fraction of the default font height, larger font sizes need larger offset, embed images need larger offset
    for (var offset = 0.5; ; offset += offset < 4 ? 0.25 : 1.0) {
      final pos = _getPosition(position, -offset);
      if (pos?.offset != position.offset || checkLimit(offset)) {
        return pos;
      }
    }
  }

  @override
  TextPosition? getPositionBelow(TextPosition position) {
    return _getPosition(position, 1.5);
  }

  @override
  bool get isRepaintBoundary => true;

  TextPosition? _getPosition(TextPosition textPosition, double dyScale) {
    assert(textPosition.offset < line.length);
    final offset = getOffsetForCaret(
      textPosition,
    ).translate(0, dyScale * preferredLineHeight(textPosition));
    if (_body!.size.contains(
      offset - (_body!.parentData as BoxParentData).offset,
    )) {
      return getPositionForOffset(offset);
    }
    return null;
  }

  @override
  TextPosition getPositionForOffset(Offset offset) {
    return _body!.getPositionForOffset(
      offset - (_body!.parentData as BoxParentData).offset,
    );
  }

  @override
  TextRange getWordBoundary(TextPosition position) {
    return _body!.getWordBoundary(position);
  }

  @override
  double preferredLineHeight(TextPosition position) {
    return _body!.preferredLineHeight;
  }

  @override
  container_node.QuillContainer get container => line;

  double get cursorWidth => cursorCont.style.width;

  double get cursorHeight =>
      cursorCont.style.height ??
      preferredLineHeight(const TextPosition(offset: 0));

  // TODO: This is no longer producing the highest-fidelity caret
  // heights for Android, especially when non-alphabetic languages
  // are involved. The current implementation overrides the height set
  // here with the full measured height of the text on Android which looks
  // superior (subjectively and in terms of fidelity) in _paintCaret. We
  // should rework this properly to once again match the platform. The constant
  // _kCaretHeightOffset scales poorly for small font sizes.
  //
  /// On iOS, the cursor is taller than the cursor on Android. The height
  /// of the cursor for iOS is approximate and obtained through an eyeball
  /// comparison.
  void _computeCaretPrototype() {
    if (isIos) {
      _caretPrototype = Rect.fromLTWH(0, 0, cursorWidth, cursorHeight + 2);
    } else {
      _caretPrototype = Rect.fromLTWH(0, 2, cursorWidth, cursorHeight - 4.0);
    }
  }

  void _onFloatingCursorChange() {
    _containsCursor = null;
    markNeedsPaint();
  }

  // End caret implementation

  //

  // Start render box overrides

  bool _attachedToCursorController = false;

  @override
  void attach(covariant PipelineOwner owner) {
    super.attach(owner);
    for (final child in _children) {
      child.attach(owner);
    }
    cursorCont.floatingCursorTextPosition.addListener(_onFloatingCursorChange);
    if (containsCursor()) {
      cursorCont.addListener(markNeedsLayout);
      cursorCont.color.addListener(safeMarkNeedsPaint);
      _attachedToCursorController = true;
    }
  }

  @override
  void detach() {
    super.detach();
    for (final child in _children) {
      child.detach();
    }
    cursorCont.floatingCursorTextPosition.removeListener(
      _onFloatingCursorChange,
    );
    if (_attachedToCursorController) {
      cursorCont.removeListener(markNeedsLayout);
      cursorCont.color.removeListener(safeMarkNeedsPaint);
      _attachedToCursorController = false;
    }
  }

  @override
  void redepthChildren() {
    _children.forEach(redepthChild);
  }

  @override
  void visitChildren(RenderObjectVisitor visitor) {
    _children.forEach(visitor);
  }

  @override
  List<DiagnosticsNode> debugDescribeChildren() {
    final value = <DiagnosticsNode>[];
    void add(RenderBox? child, String name) {
      if (child != null) {
        value.add(child.toDiagnosticsNode(name: name));
      }
    }

    add(_leading, 'leading');
    add(_body, 'body');
    return value;
  }

  @override
  bool get sizedByParent => false;

  @override
  double computeMinIntrinsicWidth(double height) {
    _resolvePadding();
    final horizontalPadding = _resolvedPadding!.left + _resolvedPadding!.right;
    final verticalPadding = _resolvedPadding!.top + _resolvedPadding!.bottom;
    final leadingWidth = _leading == null
        ? 0
        : _leading!.getMinIntrinsicWidth(height - verticalPadding).ceil();
    final bodyWidth = _body == null
        ? 0
        : _body!
              .getMinIntrinsicWidth(math.max(0, height - verticalPadding))
              .ceil();
    return horizontalPadding + leadingWidth + bodyWidth;
  }

  @override
  double computeMaxIntrinsicWidth(double height) {
    _resolvePadding();
    final horizontalPadding = _resolvedPadding!.left + _resolvedPadding!.right;
    final verticalPadding = _resolvedPadding!.top + _resolvedPadding!.bottom;
    final leadingWidth = _leading == null
        ? 0
        : _leading!.getMaxIntrinsicWidth(height - verticalPadding).ceil();
    final bodyWidth = _body == null
        ? 0
        : _body!
              .getMaxIntrinsicWidth(math.max(0, height - verticalPadding))
              .ceil();
    return horizontalPadding + leadingWidth + bodyWidth;
  }

  @override
  double computeMinIntrinsicHeight(double width) {
    _resolvePadding();
    final horizontalPadding = _resolvedPadding!.left + _resolvedPadding!.right;
    final verticalPadding = _resolvedPadding!.top + _resolvedPadding!.bottom;
    if (_body != null) {
      return _body!.getMinIntrinsicHeight(
            math.max(0, width - horizontalPadding),
          ) +
          verticalPadding;
    }
    return verticalPadding;
  }

  @override
  double computeMaxIntrinsicHeight(double width) {
    _resolvePadding();
    final horizontalPadding = _resolvedPadding!.left + _resolvedPadding!.right;
    final verticalPadding = _resolvedPadding!.top + _resolvedPadding!.bottom;
    if (_body != null) {
      return _body!.getMaxIntrinsicHeight(
            math.max(0, width - horizontalPadding),
          ) +
          verticalPadding;
    }
    return verticalPadding;
  }

  @override
  double computeDistanceToActualBaseline(TextBaseline baseline) {
    _resolvePadding();
    return _body!.getDistanceToActualBaseline(baseline)! +
        _resolvedPadding!.top;
  }

  @override
  void performLayout() {
    final constraints = this.constraints;
    _selectedRects = null;

    _resolvePadding();
    assert(_resolvedPadding != null);

    if (_body == null && _leading == null) {
      size = constraints.constrain(
        Size(
          _resolvedPadding!.left + _resolvedPadding!.right,
          _resolvedPadding!.top + _resolvedPadding!.bottom,
        ),
      );
      return;
    }
    final innerConstraints = constraints.deflate(_resolvedPadding!);

    final indentWidth = textDirection == TextDirection.ltr
        ? _resolvedPadding!.left
        : _resolvedPadding!.right;

    _body!.layout(innerConstraints, parentUsesSize: true);
    final checklist = [
      'checked',
      'unchecked',
    ].contains(line.style.attributes[Attribute.list.key]?.value);
    (_body!.parentData as BoxParentData).offset = Offset(
      _resolvedPadding!.left,
      _resolvedPadding!.top - (checklist ? 2 : 0),
    );

    if (_leading != null) {
      final listKind = line.style.attributes[Attribute.list.key]?.value;
      final leadingConstraints = innerConstraints.copyWith(
        minWidth: indentWidth,
        maxWidth: indentWidth,
        maxHeight: _body!.size.height,
      );
      _leading!.layout(leadingConstraints, parentUsesSize: true);
      // Use the laid-out first line: CJK fallback fonts and inline styles can
      // have a different baseline from a separately measured marker prototype.
      var leadingTop = _resolvedPadding!.top;
      if (listKind == 'ordered' || listKind == 'bullet') {
        final bodyBaseline = _body!.getDistanceToBaseline(
          TextBaseline.alphabetic,
        );
        // A marker can be reparented while a list block is split. Measure its
        // baseline from constraints rather than reading a pending child layout.
        final markerBaseline = _leading!.getDryBaseline(
          leadingConstraints,
          TextBaseline.alphabetic,
        );
        if (bodyBaseline != null && markerBaseline != null) {
          leadingTop += bodyBaseline - markerBaseline;
        }
      }
      (_leading!.parentData as BoxParentData).offset = Offset(0, leadingTop);
    }

    size = constraints.constrain(
      Size(
        _resolvedPadding!.left + _body!.size.width + _resolvedPadding!.right,
        _resolvedPadding!.top + _body!.size.height + _resolvedPadding!.bottom,
      ),
    );

    _computeCaretPrototype();
  }

  CursorPainter get _cursorPainter => CursorPainter(
    editable: _body,
    style: cursorCont.style,
    prototype: _caretPrototype,
    color: cursorCont.isFloatingCursorActive
        ? cursorCont.style.backgroundColor
        : cursorCont.color.value,
    devicePixelRatio: devicePixelRatio,
  );

  @override
  void paint(PaintingContext context, Offset offset) {
    if (_leading != null) {
      if (textDirection == TextDirection.ltr) {
        final parentData = _leading!.parentData as BoxParentData;
        final effectiveOffset = offset + parentData.offset;
        context.paintChild(_leading!, effectiveOffset);
      } else {
        final parentData = _leading!.parentData as BoxParentData;
        final effectiveOffset = offset + parentData.offset;
        context.paintChild(
          _leading!,
          Offset(size.width - _leading!.size.width, effectiveOffset.dy),
        );
      }
    }
    final boxDecoration = decoration;
    if (boxDecoration != null) {
      final paintRect = offset & size;
      boxDecoration.createBoxPainter().paint(
        context.canvas,
        paintRect.topLeft,
        ImageConfiguration(size: paintRect.size),
      );
    }

    if (_body != null) {
      final parentData = _body!.parentData as BoxParentData;
      final effectiveOffset = offset + parentData.offset;

      final codeGlyphs = Path();
      final canShiftCode =
          _body is RenderParagraphProxy && !_body!.needsCompositing;
      final pixel = 1 / devicePixelRatio;
      if (inlineCodeStyle.backgroundColor != null) {
        final ranges = <TextRange>[];
        for (final item in line.children) {
          if (item is! leaf.QuillText ||
              item.style.attributes[Attribute.inlineCode.key]?.value != true) {
            continue;
          }
          if (ranges.isNotEmpty && ranges.last.end == item.offset) {
            ranges[ranges.length - 1] = TextRange(
              start: ranges.last.start,
              end: item.offset + item.length,
            );
          } else {
            ranges.add(
              TextRange(start: item.offset, end: item.offset + item.length),
            );
          }
        }
        for (final range in ranges) {
          final boxes = _body is RenderParagraphProxy
              ? (_body! as RenderParagraphProxy).getInlineCodeBoxes(range)
              : _body!.getBoxesForSelection(
                  TextSelection(
                    baseOffset: range.start,
                    extentOffset: range.end,
                  ),
                );
          final rects = <Rect>[];
          for (final box in boxes) {
            final rect = box.toRect();
            if (rects.isNotEmpty &&
                (rects.last.top - rect.top).abs() < .1 &&
                (rects.last.bottom - rect.bottom).abs() < .1 &&
                (rects.last.right - rect.left).abs() < .1) {
              rects[rects.length - 1] = rects.last.expandToInclude(rect);
            } else {
              rects.add(rect);
            }
          }
          final paint = Paint()..color = inlineCodeStyle.backgroundColor!;
          final paragraph = _body is RenderParagraphProxy
              ? (_body! as RenderParagraphProxy).child
              : null;
          final fontSize = paragraph?.text.style?.fontSize ?? 18;
          final codeFontSize = inlineCodeStyle.styleFor(line.style).fontSize;
          final extraPadding =
              codeFontSize != null && (fontSize - codeFontSize).abs() == 1
              ? pixel
              : 0.0;
          final scaledFontSize =
              paragraph?.textScaler.scale(fontSize) ?? fontSize;
          // Follow the body glyph size while retaining the existing side insets
          // and the full line boxes used for selection and wrapping.
          final inset = 5 * scaledFontSize / fontSize;
          for (final box in rects) {
            final rect = box.shift(effectiveOffset);
            if (canShiftCode) {
              codeGlyphs.addRect(
                Rect.fromLTRB(
                  rect.left - 1,
                  rect.top - pixel,
                  rect.right + 1,
                  rect.bottom,
                ),
              );
            }
            // The background may extend into the list gutter so the first
            // glyph can stay aligned with prose and still have its full inset.
            final left = rect.left - inset;
            final right = rect.right + inset;
            final height = math.min(rect.height, scaledFontSize * 0.9);
            final alignedTop = math.min(
              rect.bottom - height,
              rect.center.dy + scaledFontSize * 0.10 - height / 2,
            );
            final top =
                alignedTop - extraPadding - (canShiftCode ? 7 : 6) * pixel;
            final bottom = alignedTop + height + extraPadding + 3 * pixel;
            if (inlineCodeStyle.radius == null) {
              final paintRect = Rect.fromLTRB(left, top, right, bottom);
              context.canvas.drawRect(paintRect, paint);
            } else {
              final paintRect = RRect.fromLTRBR(
                left,
                top,
                right,
                bottom,
                inlineCodeStyle.radius!,
              );
              context.canvas.drawRRect(paintRect, paint);
            }
          }
        }
      }

      if (hasFocus &&
          cursorCont.show.value &&
          containsCursor() &&
          !cursorCont.style.paintAboveText) {
        _paintCursor(context, effectiveOffset, line.hasEmbed);
      }

      if (codeGlyphs.getBounds().isEmpty) {
        context.paintChild(_body!, effectiveOffset);
      } else {
        // Move only the painted code glyphs. Quill keeps the paragraph's
        // layout boxes for the caret, selection, and pointer hit testing.
        final canvas = context.canvas;
        final paragraphBounds = Path()
          ..addRect((effectiveOffset & _body!.size).inflate(16));
        canvas.save();
        canvas.clipPath(
          Path.combine(PathOperation.difference, paragraphBounds, codeGlyphs),
          doAntiAlias: false,
        );
        context.paintChild(_body!, effectiveOffset);
        canvas.restore();
        canvas.save();
        canvas.clipPath(codeGlyphs, doAntiAlias: false);
        context.paintChild(_body!, effectiveOffset - Offset(0, pixel));
        canvas.restore();
      }

      if (hasFocus &&
          cursorCont.show.value &&
          containsCursor() &&
          cursorCont.style.paintAboveText) {
        _paintCursor(context, effectiveOffset, line.hasEmbed);
      }

      // paint the selection on the top
      if (enableInteractiveSelection &&
          line.documentOffset <= textSelection.end &&
          textSelection.start <= line.documentOffset + line.length - 1) {
        final local = localSelection(line, textSelection, false);
        _selectedRects ??= _body!.getBoxesForSelection(local);

        // Paint a small rect at the start of empty lines that
        // are contained by the selection.
        if (line.isEmpty &&
            textSelection.baseOffset <= line.offset &&
            textSelection.extentOffset > line.offset) {
          final lineHeight = preferredLineHeight(
            TextPosition(offset: line.offset),
          );
          _selectedRects?.add(
            TextBox.fromLTRBD(0, 0, 3, lineHeight, textDirection),
          );
        }

        _paintSelection(context, effectiveOffset);
      }
    }
  }

  void _paintSelection(PaintingContext context, Offset effectiveOffset) {
    assert(_selectedRects != null);
    final paint = Paint()..color = color;
    for (final box in _selectedRects!) {
      context.canvas.drawRect(box.toRect().shift(effectiveOffset), paint);
    }
  }

  void _paintCursor(
    PaintingContext context,
    Offset effectiveOffset,
    bool lineHasEmbed,
  ) {
    final position = cursorCont.isFloatingCursorActive
        ? TextPosition(
            offset:
                cursorCont.floatingCursorTextPosition.value!.offset -
                line.documentOffset,
            affinity: cursorCont.floatingCursorTextPosition.value!.affinity,
          )
        : TextPosition(
            offset: textSelection.extentOffset - line.documentOffset,
            affinity: textSelection.base.affinity,
          );
    _cursorPainter.paint(
      context.canvas,
      effectiveOffset,
      position,
      lineHasEmbed,
    );
  }

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) {
    if (_leading != null) {
      final childParentData = _leading!.parentData as BoxParentData;
      final isHit = result.addWithPaintOffset(
        offset: childParentData.offset,
        position: position,
        hitTest: (result, transformed) {
          assert(transformed == position - childParentData.offset);
          return _leading!.hitTest(result, position: transformed);
        },
      );
      if (isHit) return true;
    }
    if (_body == null) return false;
    final parentData = _body!.parentData as BoxParentData;
    return result.addWithPaintOffset(
      offset: parentData.offset,
      position: position,
      hitTest: (result, position) {
        return _body!.hitTest(result, position: position);
      },
    );
  }

  @override
  Rect getLocalRectForCaret(TextPosition position) {
    final caretOffset = getOffsetForCaret(position);
    var rect = Rect.fromLTWH(
      0,
      0,
      cursorWidth,
      cursorHeight,
    ).shift(caretOffset);
    final cursorOffset = cursorCont.style.offset;
    // Add additional cursor offset (generally only if on iOS).
    if (cursorOffset != null) rect = rect.shift(cursorOffset);
    return rect;
  }

  @override
  TextPosition globalToLocalPosition(TextPosition position) {
    assert(
      container.containsOffset(position.offset),
      'The provided text position is not in the current node',
    );
    return TextPosition(
      offset: position.offset - container.documentOffset,
      affinity: position.affinity,
    );
  }

  void safeMarkNeedsPaint() {
    if (!attached) {
      //Should not paint if it was unattached.
      return;
    }
    markNeedsPaint();
  }

  @override
  Rect getCaretPrototype(TextPosition position) => _caretPrototype;
}

class _TextLineElement extends RenderObjectElement {
  _TextLineElement(EditableTextLine super.line);

  final Map<TextLineSlot, Element> _slotToChildren = <TextLineSlot, Element>{};

  @override
  EditableTextLine get widget => super.widget as EditableTextLine;

  @override
  RenderEditableTextLine get renderObject =>
      super.renderObject as RenderEditableTextLine;

  @override
  void visitChildren(ElementVisitor visitor) {
    _slotToChildren.values.forEach(visitor);
  }

  @override
  void forgetChild(Element child) {
    assert(_slotToChildren.containsValue(child));
    assert(child.slot is TextLineSlot);
    assert(_slotToChildren.containsKey(child.slot));
    _slotToChildren.remove(child.slot);
    super.forgetChild(child);
  }

  @override
  void mount(Element? parent, dynamic newSlot) {
    super.mount(parent, newSlot);
    _mountChild(widget.leading, TextLineSlot.leading);
    _mountChild(widget.body, TextLineSlot.body);
  }

  @override
  void update(EditableTextLine newWidget) {
    super.update(newWidget);
    assert(widget == newWidget);
    _updateChild(widget.leading, TextLineSlot.leading);
    _updateChild(widget.body, TextLineSlot.body);
  }

  @override
  void insertRenderObjectChild(RenderBox child, TextLineSlot? slot) {
    // assert(child is RenderBox);
    _updateRenderObject(child, slot);
    assert(renderObject.children.keys.contains(slot));
  }

  @override
  void removeRenderObjectChild(RenderObject child, TextLineSlot? slot) {
    assert(child is RenderBox);
    assert(renderObject.children[slot!] == child);
    _updateRenderObject(null, slot);
    assert(!renderObject.children.keys.contains(slot));
  }

  @override
  void moveRenderObjectChild(
    RenderObject child,
    dynamic oldSlot,
    dynamic newSlot,
  ) {
    throw UnimplementedError();
  }

  void _mountChild(Widget? widget, TextLineSlot slot) {
    final oldChild = _slotToChildren[slot];
    final newChild = updateChild(oldChild, widget, slot);
    if (oldChild != null) {
      _slotToChildren.remove(slot);
    }
    if (newChild != null) {
      _slotToChildren[slot] = newChild;
    }
  }

  void _updateRenderObject(RenderBox? child, TextLineSlot? slot) {
    switch (slot) {
      case TextLineSlot.leading:
        renderObject.setLeading(child);
        break;
      case TextLineSlot.body:
        renderObject.setBody(child as RenderContentProxyBox?);
        break;
      default:
        throw UnimplementedError();
    }
  }

  void _updateChild(Widget? widget, TextLineSlot slot) {
    final oldChild = _slotToChildren[slot];
    final newChild = updateChild(oldChild, widget, slot);
    if (oldChild != null) {
      _slotToChildren.remove(slot);
    }
    if (newChild != null) {
      _slotToChildren[slot] = newChild;
    }
  }
}
