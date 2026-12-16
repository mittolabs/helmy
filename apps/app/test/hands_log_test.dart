import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/hands/hands_log.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';

import 'hands_fakes.dart';

const _view = WindowView(
  pid: 7,
  app: 'Mail',
  appId: 'com.apple.mail',
  title: 'New message',
  controls: [
    Control(ref: 'e1', role: 'button', name: 'Attach', box: (x: 1, y: 1, w: 9, h: 9)),
    Control(ref: 'e2', role: 'field', name: 'To', box: (x: 1, y: 20, w: 9, h: 9)),
    Control(ref: 'e3', role: 'field', name: 'Subject', box: (x: 1, y: 40, w: 9, h: 9)),
    Control(ref: 'e4', role: 'button', name: 'Send', box: (x: 1, y: 60, w: 9, h: 9)),
  ],
);

void main() {
  late Directory dir;
  late HandsLog log;
  late FakeEngine engine;
  var settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);

  HandsRepository make() => HandsRepository(
    engines: EngineRegistry([engine]),
    meter: UsageMeter(),
    settings: () => settings,
    driver: FakeDriver(_view),
    screen: FakeScreen(),
    cwd: () => '/tmp',
    log: log,
    quiet: const Duration(milliseconds: 20),
    settle: const Duration(milliseconds: 2),
  );

  setUp(() {
    dir = Directory.systemTemp.createTempSync('hands-log');
    log = HandsLog(Directory('${dir.path}/hands'));
    engine = FakeEngine();
    settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('a chat can be read back whole: words, what was sent, steps, answers, pictures', () async {
    final hands = make();
    await hands.open();
    await hands.tell('close the menu covering the page', spoken: true);
    await hands.call('hands_do', {
      'steps': [
        {'do': 'press', 'ref': 'e1'},
      ],
    });
    engine.runs.single.end('It is closed.');
    await hands.close();

    final chat = log.chats().single;
    expect(chat.title, 'close the menu covering the page');
    expect(chat.asked, 1);
    final all = log.read(chat.id);
    expect(
      [for (final e in all) e.kind],
      ['opened', 'you', 'engine', 'sent', 'call', 'step', 'result', 'said', 'end', 'closed'],
    );
    final sent = all.firstWhere((e) => e.kind == 'sent');
    expect(sent.text, engine.runs.single.sent.single);
    expect(File(sent.picture!).existsSync(), isTrue);
    expect(all.firstWhere((e) => e.kind == 'engine').fields['instructions'], engine.launch!.only);
    expect(all.firstWhere((e) => e.kind == 'result').fields['ms'], isA<int>());
    expect(log.transcript(chat.id), allOf(contains('"do": "press"'), contains('It is closed.')));
    hands.dispose();
  });

  test('nothing said is nothing kept, and off keeps nothing', () async {
    final hands = make();
    await hands.open();
    await hands.close();
    settings = settings.copyWith(handsKeeps: false);
    await hands.open();
    await hands.tell('write to Ana');
    await hands.close();
    expect(log.chats(), isEmpty);
    expect(dir.listSync(recursive: true).whereType<File>(), isEmpty);
    hands.dispose();
  });

  test('a crash loses only the line being written; the oldest go past the limit', () {
    var at = DateTime(2026);
    final small = HandsLog(log.root, keep: 2, now: () => at = at.add(const Duration(minutes: 1)));
    for (final said in ['one', 'two', 'three']) {
      small
        ..begin(const {})
        ..add('you', {'text': said});
    }
    File('${small.folder(small.chats().first.id).path}/log.jsonl')
        .writeAsStringSync('{"kind":"sai', mode: FileMode.append);
    expect([for (final c in small.chats()) c.title], ['three', 'two']);
    expect(small.read(small.chats().first.id), hasLength(2));
    small.clear();
    expect(small.chats(), isEmpty);
  });
}
