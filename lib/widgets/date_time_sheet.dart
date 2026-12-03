import 'package:flutter/material.dart';
import 'app_dialog.dart';

Future<DateTime?> showDateTimeSheet(
  BuildContext context, {
  required DateTime initialDate,
  bool dateOnly = false,
  bool autoAdvanceDate = false,
}) async {
  final date = autoAdvanceDate
      ? await showDialog<DateTime>(
          context: context,
          builder: (ctx) => AppAlertDialog(
            title: const Text('选择日期'),
            contentPadding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            content: SizedBox(
              width: 328,
              child: CalendarDatePicker(
                initialDate: initialDate,
                firstDate: DateTime(1900),
                lastDate: DateTime(2300, 12, 31),
                onDateChanged: (date) => Navigator.pop(ctx, date),
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
            ],
          ),
        )
      : await showDatePicker(
          context: context,
          initialDate: initialDate,
          firstDate: DateTime(1900),
          lastDate: DateTime(2300, 12, 31),
        );
  if (date == null || !context.mounted) return null;
  if (dateOnly) return date;
  final time = await showTimePicker(
    context: context,
    initialTime: TimeOfDay.fromDateTime(initialDate),
    initialEntryMode: TimePickerEntryMode.inputOnly,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
      child: child!,
    ),
  );
  if (time == null) return null;
  return DateTime(date.year, date.month, date.day, time.hour, time.minute);
}
