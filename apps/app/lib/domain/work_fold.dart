import 'models/chat_item.dart';

/// A finished answer's work (its steps, and what it said along the way)
/// folded into one line above its last words: items [start] to [end],
/// [end] not included.
class WorkFold {
  const WorkFold({
    required this.start,
    required this.end,
    required this.reads,
    required this.commands,
    required this.edits,
    required this.others,
    this.took,
  });

  final int start;
  final int end;

  /// Files read and files changed, each counted once; commands run.
  final int reads;
  final int commands;
  final int edits;

  /// Steps of any other kind: searches, the web, helpers, tools.
  final int others;

  /// How long the answer took, when known.
  final Duration? took;

  /// "Worked for 2m 14s · read 12 files, ran 4 commands, edited 3 files".
  String get line {
    String n(int count, String one, String many) => '$count ${count == 1 ? one : many}';
    final did = [
      if (reads > 0) 'read ${n(reads, 'file', 'files')}',
      if (commands > 0) 'ran ${n(commands, 'command', 'commands')}',
      if (edits > 0) 'edited ${n(edits, 'file', 'files')}',
    ];
    if (did.isEmpty) {
      did.add(n(others, 'step', 'steps'));
    } else if (others > 0) {
      did.add(n(others, 'other step', 'other steps'));
    }
    final head = took == null ? 'Worked' : 'Worked for ${_took(took!)}';
    return '$head · ${did.join(', ')}';
  }

  static String _took(Duration d) {
    final s = d.inSeconds;
    if (s < 60) return '${s < 1 ? 1 : s}s';
    if (s < 3600) return '${d.inMinutes}m ${s % 60}s';
    return '${d.inHours}h ${d.inMinutes % 60}m';
  }
}

/// The folds of every finished answer in [items], by where each starts. An
/// answer is finished once its summary is in; one still at work is not
/// folded, nor one with no steps. Its last words stay out of the fold.
Map<int, WorkFold> workFolds(List<ChatItem> items) {
  final folds = <int, WorkFold>{};
  int? asked;
  for (final (i, item) in items.indexed) {
    if (item is UserMessage) {
      asked = i;
      continue;
    }
    if (item is! TurnSummary || asked == null) continue;
    final start = asked + 1;
    var end = i;
    // The answer's last words: its last text with something in it.
    for (var j = i - 1; j >= start; j--) {
      final at = items[j];
      if (at is AssistantText && at.text.trim().isNotEmpty) {
        end = j;
        break;
      }
      // Steps after the last words: the fold takes them too, up to the summary.
      if (at is ToolCall) break;
    }
    final calls = [
      for (final it in items.sublist(start, end))
        if (it is ToolCall) it,
    ];
    asked = null;
    if (calls.isEmpty) continue;
    final sent = (items[start - 1] as UserMessage).sentAt;
    bool isRead(ToolCall c) => c.name == 'Read';
    bool isEdit(ToolCall c) =>
        const {'Edit', 'Write', 'NotebookEdit', 'MultiEdit'}.contains(c.name);
    bool isCommand(ToolCall c) =>
        const {'Bash', 'Shell'}.contains(c.name) || c.name.endsWith('vault_run');
    Set<String> files(bool Function(ToolCall) kind) => {
      for (final c in calls.where(kind))
        '${c.input['file_path'] ?? c.input['notebook_path'] ?? c.id}',
    };
    folds[start] = WorkFold(
      start: start,
      end: end,
      reads: files(isRead).length,
      commands: calls.where(isCommand).length,
      edits: files(isEdit).length,
      others: calls.where((c) => !isRead(c) && !isEdit(c) && !isCommand(c)).length,
      took: item.durationMs != null
          ? Duration(milliseconds: item.durationMs!)
          : (sent != null && item.endedAt != null ? item.endedAt!.difference(sent) : null),
    );
  }
  return folds;
}
