part of 'app_provider.dart';

abstract class _ProviderState extends ChangeNotifier {
  _ProviderState({DateTime Function()? journalNow, DateTime Function()? now})
    : _journalNow = journalNow ?? now ?? DateTime.now,
      _now = now ?? DateTime.now;

  late final Future<void> ready;

  bool _disposed = false;

  final DateTime Function() _journalNow;
  final DateTime Function() _now;
  DateTime get now => _now();
  late final ValueNotifier<DateTime> clock = ValueNotifier(now);
  bool _recoverable(DateTime deletedAt) {
    final age = _journalNow().difference(deletedAt);
    return !age.isNegative && age < const Duration(minutes: 1);
  }

  void _notifyIfActive() {
    if (!_disposed) notifyListeners();
  }
}

/// Each section owns its queue. Its caller sees a write error and later writes can still run.
class _WriteQueue {
  Future<void> _tail = Future.value();

  Future<void> run(Future<void> Function() save) {
    final current = _tail.then((_) => save());
    _tail = current.catchError((Object _) {});
    return current;
  }
}
