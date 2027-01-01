import '../models/journal_entry.dart';
import '../models/project_updates.dart';
import 'journal_markdown.dart';
import 'journal_operations.dart';

const projectUpdateDefaultTitle = '版本更新';

const projectUpdateCleanupOperations = [
  JournalOperation.removeLeadingPunctuation,
  JournalOperation.clearBlankLines,
];

typedef _UpdateGroup = ({
  ProjectModule module,
  ProjectModule? child,
  List<ProjectUpdateItem> items,
});

bool projectUpdateItemHasContent(ProjectUpdateItem item) =>
    item.note.title.trim().isNotEmpty || item.note.hasBodyContent;

bool projectUpdateHasContent(ProjectUpdate update) => update.items.isNotEmpty
    ? update.items.any(projectUpdateItemHasContent)
    : update.note?.hasBodyContent ?? update.content.trim().isNotEmpty;

int projectUpdateWordCount(ProjectUpdate update) => update.items.isEmpty
    ? _legacyNote(update).wordCount
    : update.items.fold<int>(0, (count, item) => count + item.note.wordCount);

// Direct items use the null child key. Keep insertion order inside each
// group and let the current module configuration determine display order.
Map<String, Map<String?, List<ProjectUpdateItem>>> groupProjectUpdateItems(
  Iterable<ProjectUpdateItem> items,
) {
  final groups = <String, Map<String?, List<ProjectUpdateItem>>>{};
  for (final item in items.where(projectUpdateItemHasContent)) {
    final module = groups[item.moduleId] ??= {};
    (module[item.childId] ??= []).add(item);
  }
  return groups;
}

Iterable<_UpdateGroup> _updateGroups(
  UpdateProject project,
  ProjectUpdate update,
) sync* {
  final byModule = groupProjectUpdateItems(update.items);
  for (final module in project.modules) {
    final byChild = byModule[module.id];
    if (byChild == null) continue;
    final direct = byChild[null] ?? const <ProjectUpdateItem>[];
    final children = <_UpdateGroup>[
      for (final child in module.children)
        if (byChild[child.id] case final items?)
          (module: module, child: child, items: items),
    ];
    if (direct.isEmpty && children.isEmpty) continue;
    yield (module: module, child: null, items: direct);
    yield* children;
  }
}

JournalEntry _legacyNote(ProjectUpdate update) =>
    update.note ??
    JournalEntry(
      id: update.id,
      title: update.version,
      document: [
        {'insert': '${update.content}\n'},
      ],
      createdAt: update.date,
      updatedAt: update.editedAt,
    );

/// Build exports from the project configuration so renamed groups stay current.
JournalEntry projectUpdateNote(UpdateProject project, ProjectUpdate update) {
  if (update.items.isEmpty) return _legacyNote(update);
  final document = <dynamic>[];
  for (final group in _updateGroups(project, update)) {
    document.add({'insert': group.child?.name ?? group.module.name});
    document.add({
      'insert': '\n',
      'attributes': {'header': group.child == null ? 1 : 2},
    });
    for (final item in group.items) {
      if (item.note.title.trim().isNotEmpty) {
        document.add({'insert': item.note.title});
        document.add({
          'insert': '\n',
          'attributes': {'header': 3},
        });
      }
      document.addAll(item.note.document);
      document.add({'insert': '\n'});
    }
  }
  if (document.isEmpty) document.add({'insert': '\n'});
  return JournalEntry(
    id: update.id,
    title: update.version,
    document: document,
    createdAt: update.date,
    updatedAt: update.editedAt,
  );
}

String projectUpdateToMarkdown(UpdateProject project, ProjectUpdate update) {
  return _projectUpdateMarkdown(project, update).trim();
}

String _projectUpdateMarkdown(UpdateProject project, ProjectUpdate update) {
  final title = update.version == projectUpdateDefaultTitle
      ? '${project.name}$projectUpdateDefaultTitle'
      : update.version;
  if (update.items.isEmpty) {
    return _exportMarkdown(_legacyNote(update), title: title);
  }
  final sections = <String>['# ${title.trim().replaceAll('\n', ' ')}'];
  for (final group in _updateGroups(project, update)) {
    sections.add(
      '${group.child == null ? '##' : '###'} ${group.child?.name ?? group.module.name}',
    );
    final entries = <String>[];
    for (final (index, item) in group.items.indexed) {
      // A historical title remains prose inside its item instead of becoming
      // another heading alongside the configured module hierarchy.
      final body = _exportMarkdown(item.note);
      entries.add(_numberUpdateBody(body, index + 1));
    }
    if (entries.isNotEmpty) sections.add(entries.join('\n\n'));
  }
  return sections.join('\n\n');
}

String _exportMarkdown(JournalEntry note, {String? title}) {
  var document = <dynamic>[
    if (title == null && note.title.trim().isNotEmpty)
      {'insert': '${note.title}\n'},
    ...note.document,
  ];
  for (final operation in projectUpdateCleanupOperations) {
    document = transformJournalDocument(document, operation);
  }
  return journalToMarkdown(
    JournalEntry(
      id: note.id,
      title: title ?? '',
      titleBold: note.titleBold,
      document: document,
      createdAt: note.createdAt,
      updatedAt: note.updatedAt,
    ),
  );
}

// Bold numbering keeps item hierarchy independent of Markdown list rendering.
String _numberUpdateBody(String body, int number) {
  final listMarker = RegExp(r'^\s*(?:\d+\. |[-*] (?:\[[ x]\] )?)(.*)$');
  final lines = body.trim().split('\n');
  final hasList = lines.any((line) => listMarker.hasMatch(line));
  final paragraphs = <String>[];
  final prose = <String>[];
  void flushProse() {
    if (prose.isNotEmpty) {
      paragraphs.add(prose.join(' '));
      prose.clear();
    }
  }

  var childNumber = 0;
  for (final line in lines) {
    final match = listMarker.firstMatch(line);
    if (match != null) {
      flushProse();
      paragraphs.add('**$number.${++childNumber}** ${match[1]}');
    } else if (line.trim().isEmpty) {
      // Paragraph separators are structural in Typora and other Markdown readers.
      flushProse();
    } else if (line.trim().isNotEmpty) {
      // Tables, headings and quotes retain their block boundaries and syntax.
      if (RegExp(r'^(?:\||#{1,6} |>|---$|<div|</div>)').hasMatch(line)) {
        flushProse();
        if (line.startsWith('|') &&
            paragraphs.isNotEmpty &&
            paragraphs.last.startsWith('|')) {
          paragraphs[paragraphs.length - 1] += '\n$line';
        } else {
          paragraphs.add(line);
        }
      } else {
        prose.add(line.trim());
      }
    }
  }
  flushProse();
  final text = paragraphs.join('\n\n');
  final startsWithBlock = RegExp(
    r'^(?:\||#{1,6} |>|---$|<div)',
  ).hasMatch(lines.first);
  return (hasList && listMarker.hasMatch(lines.first)) || startsWithBlock
      ? '**$number**\n\n$text'
      : '**$number** $text';
}
