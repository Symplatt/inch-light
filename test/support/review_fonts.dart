import 'dart:io';

import 'package:flutter/services.dart';

File? get reviewHanFont {
  final override = Platform.environment['INCH_REVIEW_FONT'];
  if (override != null && override.isNotEmpty) return File(override);
  final windows = Platform.environment['SystemRoot'];
  if (windows == null) return null;
  final font = File('$windows/Fonts/msyh.ttc');
  return font.existsSync() ? font : null;
}

Future<void> loadReviewFonts(List<String> families) async {
  final font = reviewHanFont;
  if (font == null) {
    throw StateError('请用 INCH_REVIEW_FONT 指定预览用的中文字体文件。');
  }
  final bytes = ByteData.sublistView(await font.readAsBytes());
  for (final family in families) {
    await (FontLoader(family)..addFont(Future.value(bytes))).load();
  }
  await (FontLoader(
    'MaterialIcons',
  )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
}
