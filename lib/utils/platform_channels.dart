import 'package:flutter/services.dart';

abstract final class AppChannels {
  static const dataExport = MethodChannel('inch_light/data_export');
  static const noteExport = MethodChannel('inch_light/note_export');
  static const workLogVolume = MethodChannel('inch_light/work_log_volume');
}
