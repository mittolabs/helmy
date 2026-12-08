import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/domain/models/chat_item.dart';
import 'package:helmy/domain/work_fold.dart';

/// A finished answer's work folds into one line above its last words.
void main() {
  ToolCall call(String id, String name, [Map<String, Object?> input = const {}]) =>
      ToolCall(id: id, name: name, input: input);

  test('the work between the question and the last words folds, with what it did', () {
    final sent = DateTime.utc(2026, 12, 8, 12);
    final items = <ChatItem>[
      UserMessage('Fix the build')..sentAt = sent,
      AssistantText('1', 'Looking.'),
      call('a', 'Read', {'file_path': '/p/main.dart'}),
      call('b', 'Read', {'file_path': '/p/main.dart'}),
      call('c', 'Read', {'file_path': '/p/app.dart'}),
      call('d', 'Bash', {'command': 'make test'}),
      call('e', 'Edit', {'file_path': '/p/app.dart'}),
      call('f', 'Grep'),
      AssistantText('2', 'Fixed: the import was wrong.'),
      TurnSummary(ok: true, durationMs: 134000),
    ];
    final folds = workFolds(items);
    expect(folds.keys, [1]);
    final f = folds[1]!;
    expect((f.start, f.end), (1, 8), reason: 'the last words stay out');
    expect(f.line, 'Worked for 2m 14s · read 2 files, ran 1 command, edited 1 file, 1 other step');
  });

  test('an answer at work, or one with no steps, is not folded', () {
    final items = <ChatItem>[
      UserMessage('Hi'),
      AssistantText('1', 'Hello.'),
      TurnSummary(ok: true),
      UserMessage('Build it'),
      call('a', 'Bash', {'command': 'make'}),
    ];
    expect(workFolds(items), isEmpty);
  });

  test('steps after the last words fold too, up to the end', () {
    final items = <ChatItem>[
      UserMessage('Go'),
      call('a', 'Grep'),
      call('b', 'WebSearch'),
      TurnSummary(ok: true),
    ];
    final f = workFolds(items)[1]!;
    expect(f.end, 3);
    expect(f.line, 'Worked · 2 steps', reason: 'how long it took was not known');
  });
}
