import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/repositories/lesson_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/hands/hands_log.dart';
import 'package:helmy/data/services/helmy_tools.dart';
import 'package:helmy/data/services/learner.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';

import 'hands_fakes.dart';

class _Learner implements Learner {
  final talks = <String>[];
  List<Found> finds = const [];

  @override
  Future<List<Found>> learn(
    String conversation, {
    required List<Lesson> known,
    bool inHands = false,
    bool Function(Lesson)? mayReplace,
  }) async {
    expect(inHands, isTrue);
    talks.add(conversation);
    return finds;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

Lesson _lesson(String text, String scope, {String? from}) => Lesson(
  id: text,
  text: text,
  scope: scope,
  kind: 'habit',
  learnedAt: DateTime(2026),
  sessionId: from,
);

void main() {
  late LessonRepository lessons;
  late _Learner learner;
  late FakeEngine engine;
  late HandsRepository hands;
  late HandsLog log;
  late Directory dir;

  setUp(() {
    lessons = LessonRepository(null);
    learner = _Learner();
    engine = FakeEngine();
    dir = Directory.systemTemp.createTempSync('hands');
    log = HandsLog(Directory('${dir.path}/hands'));
    hands = HandsRepository(
      engines: EngineRegistry([engine]),
      meter: UsageMeter(),
      settings: () => const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast),
      driver: FakeDriver(
        const WindowView(pid: 1, app: 'Mail', appId: 'm', title: 'Inbox', controls: []),
      ),
      screen: FakeScreen(),
      cwd: () => '/tmp',
      log: log,
      lessons: lessons,
      learner: learner,
    );
  });
  tearDown(() {
    hands.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<void> say(String words, String answer) async {
    await hands.tell(words);
    engine.runs.last.end(answer);
    await pumpEventQueue();
  }

  test("Hands starts knowing the person's lessons and its own, and no project's", () async {
    await lessons.add(_lesson('"Work mail" is the second account.', everywhere));
    await lessons.add(_lesson('Open links in Brave.', usingApps));
    await lessons.add(_lesson('Deploy with make.', '/code/app'));
    await hands.open();
    await hands.tell('hello');
    final told = engine.launch!.only!;
    expect(told, allOf(contains('second account'), contains('Open links in Brave.')));
    expect(told, isNot(contains('Deploy with make')));
    // And Helmy's chats get what is about the person, not about pressing things.
    final chat = LessonRepository.asInstructions(lessons.forProject('/code/app'));
    expect(chat, allOf(contains('second account'), isNot(contains('Brave'))));
  });

  test('a correction is learned at once, said over the answer, and written down', () async {
    learner.finds = [
      (text: '"Calendar" is the one in Brave.', everywhere: false, kind: 'meaning', replaces: null),
    ];
    await hands.open();
    await say('open my calendar', 'Opened Calendar.');
    expect(learner.talks, isEmpty, reason: 'one order teaches nothing yet');
    await say('no, I meant the one in Brave', 'Opened it in Brave.');
    expect(
      learner.talks.single,
      allOf(contains('Person: open my calendar'), contains('Hands: Opened Calendar.')),
    );
    expect(lessons.all.single.scope, everywhere);
    expect(hands.lines.last.text, 'Opened it in Brave.');
    expect(hands.lines[hands.lines.length - 2].text, startsWith('Learned: "Calendar"'));
    expect(log.read(log.current!).where((e) => e.kind == 'learned'), hasLength(1));
  });

  test('the rest is read when it closes, and goes in that chat', () async {
    learner.finds = [
      (text: 'Keep meetings short.', everywhere: false, kind: 'habit', replaces: null),
    ];
    await hands.open();
    await say('set a meeting', 'What time?');
    await say('eight, half an hour', 'Done.');
    final id = log.current!;
    await hands.close();
    await pumpEventQueue();
    expect(learner.talks, hasLength(1));
    expect(lessons.all.single.scope, usingApps);
    expect(log.read(id).last.kind, 'learned');
  });

  test('it puts right only what it learned itself', () async {
    await lessons.add(_lesson('Typed in a chat.', everywhere, from: 'a-chat'));
    await lessons.add(_lesson('Heard by Hands.', usingApps, from: HelmyTools.handsSession));
    learner.finds = [
      (text: 'New one.', everywhere: true, kind: 'correction', replaces: 1),
      (text: 'Heard better.', everywhere: false, kind: 'correction', replaces: 2),
    ];
    await hands.open();
    await say('no, that is not it', 'Sorry.');
    expect(lessons.all.map((l) => l.text), ['Typed in a chat.', 'Heard better.', 'New one.']);
  });
}
