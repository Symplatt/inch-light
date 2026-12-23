part of 'app_provider.dart';

String _encodeJournalEntries(List<JournalEntry> entries) => jsonEncode(entries);

bool _needsBackgroundEncoding(List<JournalEntry> entries) {
  var characters = 0;
  for (final entry in entries) {
    for (final op in entry.document) {
      final insert = op['insert'];
      if (insert is! String) continue;
      characters += insert.length;
      if (characters >= 8000) return true;
    }
  }
  return false;
}

mixin _JournalState on _ProviderState {
  List<JournalEntry>? _sortedJournalEntries;
  List<JournalCollection>? _sortedJournalCollections;
  Map<String?, int>? _journalEntryCounts;

  final List<JournalEntry> _journalEntries = [];
  final List<JournalCollection> _journalCollections = [];
  JournalSort _journalCollectionSort = JournalSort.edited;
  JournalSort _journalEntrySort = JournalSort.edited;
  JournalSort get journalCollectionSort => _journalCollectionSort;
  JournalSort get journalEntrySort => _journalEntrySort;

  Future<void> setJournalSort(
    JournalSort value, {
    required bool collections,
  }) async {
    await ready;
    final prefs = await SharedPreferences.getInstance();
    final saved = await prefs.setString(
      collections ? 'journal_collection_sort' : 'journal_entry_sort',
      value.name,
    );
    if (!saved) throw StateError('Unable to save journal sort');
    if (collections) {
      _journalCollectionSort = value;
      _sortedJournalCollections = null;
    } else {
      _journalEntrySort = value;
      _sortedJournalEntries = null;
    }
    _notifyIfActive();
  }

  final Map<String, ({JournalEntry entry, DateTime deletedAt})>
  _recentlyDeleted = {};

  int get recoverableJournalCount => _recentlyDeleted.values
      .where((item) => _recoverable(item.deletedAt))
      .length;

  Future<int> restoreRecentJournalEntries() async {
    await ready;
    final restoring = _recentlyDeleted.values
        .where((item) => _recoverable(item.deletedAt))
        .toList();
    final next = List<JournalEntry>.from(_journalEntries);
    final existingIds = {for (final entry in next) entry.id};
    final collectionIds = {
      for (final collection in _journalCollections) collection.id,
    };
    final added = <String>{};
    for (final item in restoring) {
      final entry = item.entry;
      if (!existingIds.add(entry.id)) continue;
      added.add(entry.id);
      next.add(
        entry.collectionId == null || collectionIds.contains(entry.collectionId)
            ? entry
            : entry.copyWith(collectionId: null, move: true),
      );
    }
    // Persist the restored notes before discarding the recovery copies.
    try {
      await _persistJournal(next);
    } catch (_) {
      _journalEntries.removeWhere((e) => added.contains(e.id));
      _notifyJournalEntriesChanged();
      rethrow;
    }
    for (final item in restoring) {
      _recentlyDeleted.remove(item.entry.id);
    }
    _notifyIfActive();
    return restoring.length;
  }

  List<JournalCollection> get journalCollections {
    if (_sortedJournalCollections != null) return _sortedJournalCollections!;
    final names = _journalCollectionSort == JournalSort.name
        ? {for (final c in _journalCollections) c.id: JournalNameKey(c.title)}
        : <String, JournalNameKey>{};
    final indices = {
      for (var i = 0; i < _journalCollections.length; i++)
        _journalCollections[i].id: i,
    };
    final edited = <String, DateTime>{};
    if (_journalCollectionSort == JournalSort.edited) {
      final epoch = DateTime.fromMillisecondsSinceEpoch(0);
      for (final c in _journalCollections) {
        edited[c.id] = c.updatedAt ?? epoch;
      }
      for (final entry in _journalEntries) {
        final previous = edited[entry.collectionId];
        if (previous != null && entry.updatedAt.isAfter(previous)) {
          edited[entry.collectionId!] = entry.updatedAt;
        }
      }
    }
    return _sortedJournalCollections = List.unmodifiable(
      List<JournalCollection>.from(_journalCollections)..sort((a, b) {
        if (_journalCollectionSort == JournalSort.name) {
          final result = names[a.id]!.compareTo(names[b.id]!);
          if (result != 0) return result;
          return indices[a.id]!.compareTo(indices[b.id]!);
        }
        final result = edited[b.id]!.compareTo(edited[a.id]!);
        return result != 0 ? result : indices[a.id]!.compareTo(indices[b.id]!);
      }),
    );
  }

  Future<void> addJournalCollection(String title) async {
    await ready;
    if (title.trim().isEmpty) return;
    final next = [
      ..._journalCollections,
      JournalCollection(
        id: const Uuid().v4(),
        title: title.trim(),
        updatedAt: DateTime.now(),
      ),
    ];
    await _persistJournalCollections(next);
  }

  Future<void> renameJournalCollection(String id, String title) async {
    await ready;
    if (title.trim().isEmpty) return;
    await _persistJournalCollections(
      _journalCollections
          .map(
            (c) => c.id == id
                ? JournalCollection(
                    id: id,
                    title: title.trim(),
                    updatedAt: DateTime.now(),
                  )
                : c,
          )
          .toList(),
    );
  }

  Future<void> removeJournalCollection(String id) async {
    await ready;
    if (!_journalCollections.any((c) => c.id == id)) return;
    await _persistJournal(
      _journalEntries.where((e) => e.collectionId != id).toList(),
    );
    await _persistJournalCollections(
      _journalCollections.where((c) => c.id != id).toList(),
    );
  }

  Future<void> _persistJournalCollections(
    List<JournalCollection> entries,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString('journal_collections', jsonEncode(entries))) {
      throw StateError('合集保存失败');
    }
    _journalCollections
      ..clear()
      ..addAll(entries);
    _sortedJournalCollections = null;
    _notifyIfActive();
  }

  void _notifyJournalEntriesChanged() {
    _sortedJournalEntries = null;
    _journalEntryCounts = null;
    // Only time-based collection ordering depends on the notes inside.
    if (_journalCollectionSort == JournalSort.edited) {
      _sortedJournalCollections = null;
    }
    _notifyIfActive();
  }

  // Aggregate in storage order so opening statistics never sorts notes or
  // generates phonetic keys for titles that won't be displayed.
  ({int entries, int collections, int words, int tags}) get journalStatistics {
    var words = 0;
    final tags = <String>{};
    for (final entry in _journalEntries) {
      words += entry.wordCount;
      tags.addAll(entry.tags);
    }
    return (
      entries: _journalEntries.length,
      collections: _journalCollections.length,
      words: words,
      tags: tags.length,
    );
  }

  int journalEntryCount(String? collectionId) {
    if (_journalEntryCounts == null) {
      final counts = <String?, int>{};
      for (final entry in _journalEntries) {
        final id = entry.collectionId;
        counts[id] = (counts[id] ?? 0) + 1;
      }
      _journalEntryCounts = counts;
    }
    return _journalEntryCounts![collectionId] ?? 0;
  }

  final _journalWrite = _WriteQueue();
  List<JournalEntry> get journalEntries {
    if (_sortedJournalEntries != null) return _sortedJournalEntries!;
    final names = _journalEntrySort == JournalSort.name
        ? {
            for (final e in _journalEntries)
              e.id: JournalNameKey(e.title.isEmpty ? '未命名' : e.title),
          }
        : <String, JournalNameKey>{};
    return _sortedJournalEntries = List.unmodifiable(
      List<JournalEntry>.from(_journalEntries)..sort(
        (a, b) => a.isPinned != b.isPinned
            ? (a.isPinned ? -1 : 1)
            : a.isBottom != b.isBottom
            ? (a.isBottom ? 1 : -1)
            : _journalEntrySort == JournalSort.name
            ? names[a.id]!.compareTo(names[b.id]!)
            : b.updatedAt.compareTo(a.updatedAt),
      ),
    );
  }

  Future<void> saveJournalEntry(JournalEntry entry) async {
    await ready;
    final next = List<JournalEntry>.from(_journalEntries);
    final index = next.indexWhere((item) => item.id == entry.id);
    if (index < 0) {
      next.add(entry);
    } else {
      next[index] = entry;
    }
    await _persistJournal(next);
  }

  Future<void> removeJournalEntry(String id, {bool recoverable = false}) async {
    await ready;
    final entry = _journalEntries.where((e) => e.id == id).firstOrNull;
    if (entry == null) return;
    if (recoverable) {
      _recentlyDeleted[id] = (entry: entry, deletedAt: _journalNow());
    }
    try {
      await _persistJournal(_journalEntries.where((e) => e.id != id).toList());
    } catch (_) {
      _recentlyDeleted.remove(id);
      if (!_journalEntries.any((e) => e.id == id)) _journalEntries.add(entry);
      _notifyJournalEntriesChanged();
      rethrow;
    }
  }

  Future<void> moveJournalEntries(Set<String> ids, String? collectionId) async {
    await ready;
    if (collectionId != null &&
        !_journalCollections.any((c) => c.id == collectionId)) {
      throw StateError('合集不存在');
    }
    final before = <String, JournalEntry>{};
    final next = List<JournalEntry>.of(_journalEntries);
    for (var i = 0; i < next.length; i++) {
      final entry = next[i];
      if (!ids.contains(entry.id)) continue;
      before[entry.id] = entry;
      next[i] = entry.copyWith(collectionId: collectionId, move: true);
    }
    try {
      await _persistJournal(next);
    } catch (_) {
      for (var i = 0; i < _journalEntries.length; i++) {
        final original = before[_journalEntries[i].id];
        if (original != null) _journalEntries[i] = original;
      }
      _notifyJournalEntriesChanged();
      rethrow;
    }
  }

  Future<void> removeJournalEntries(Set<String> ids) async {
    await ready;
    final removed = <JournalEntry>[];
    final next = <JournalEntry>[];
    for (final entry in _journalEntries) {
      (ids.contains(entry.id) ? removed : next).add(entry);
    }
    try {
      await _persistJournal(next);
    } catch (_) {
      final existingIds = {for (final entry in _journalEntries) entry.id};
      for (final entry in removed) {
        if (existingIds.add(entry.id)) _journalEntries.add(entry);
      }
      _notifyJournalEntriesChanged();
      rethrow;
    }
  }

  // Callers hand off a fresh list to the write queue. Keep the live list
  // separate so later edits and rollbacks cannot change a queued snapshot.
  Future<void> _persistJournal(List<JournalEntry> snapshot) {
    final encodeInBackground = _needsBackgroundEncoding(snapshot);
    final recent = jsonEncode(
      _recentlyDeleted.values
          .where((item) => _recoverable(item.deletedAt))
          .map(
            (item) => {
              'entry': item.entry,
              'deletedAt': item.deletedAt.toIso8601String(),
            },
          )
          .toList(),
    );
    _journalEntries
      ..clear()
      ..addAll(snapshot);
    _notifyJournalEntriesChanged();
    return _journalWrite.run(() async {
      final encoded = encodeInBackground
          ? await compute(_encodeJournalEntries, snapshot)
          : _encodeJournalEntries(snapshot);
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString('journal_recently_deleted', recent)) {
        throw StateError('恢复记录保存失败');
      }
      if (!await prefs.setString('journal_entries', encoded)) {
        throw StateError('记录保存失败');
      }
    });
  }

  bool hasJournalEntry(String id) =>
      _journalEntries.any((entry) => entry.id == id);

  String? _lastJournalCollection;
  String? get lastJournalCollection =>
      _journalCollections.any((c) => c.id == _lastJournalCollection)
      ? _lastJournalCollection
      : null;

  Future<void> setLastJournalCollection(String? id) async {
    await ready;
    _lastJournalCollection = id;
    final prefs = await SharedPreferences.getInstance();
    if (id == null) {
      await prefs.remove('last_journal_collection');
    } else {
      await prefs.setString('last_journal_collection', id);
    }
  }
}
