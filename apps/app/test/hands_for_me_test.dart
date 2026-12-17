import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/hands/for_me.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';

import 'hands_fakes.dart';

class _Judge extends ForMe {
  final asked = <String>[];
  @override
  Future<bool?> check(
    String said, {
    required String last,
    String before = '',
    Duration wait = const Duration(seconds: 2),
  }) async {
    asked.add(said);
    return !said.startsWith('Hmm');
  }
}

void main() {
  test('what was not for Hands is set aside; an answer to its question never is', () async {
    final engine = FakeEngine(), screen = FakeScreen(), judge = _Judge();
    final hands = HandsRepository(
      engines: EngineRegistry([engine]),
      meter: UsageMeter(),
      settings: () => const AppSettings(
        handsListens: false,
        handsSpeed: HandsSpeed.fast,
        handsSkipsAside: true,
      ),
      driver: FakeDriver(
        const WindowView(pid: 1, app: 'Mail', appId: 'm', title: 'Inbox', controls: []),
      ),
      screen: screen,
      cwd: () => '/tmp',
      forMe: judge,
    );
    addTearDown(hands.dispose);
    await hands.open();
    await hands.listen(on: true);
    final run = engine.runs.single;
    screen.heardIn.add((text: 'Hmm, let me think.', last: true));
    await pumpEventQueue();
    expect(run.sent, isEmpty);
    expect(hands.lines.single.why, 'Not for Hands');
    screen.heardIn.add((text: 'Archive the newsletters.', last: true));
    await pumpEventQueue();
    expect(run.sent.single, contains('Archive the newsletters.'));
    run.end('Which ones, this week or all?');
    await pumpEventQueue();
    final before = judge.asked.length;
    screen.heardIn.add((text: 'Hmm, all of them.', last: true));
    await pumpEventQueue();
    expect(judge.asked, hasLength(before), reason: 'an answer to its question is not judged');
    expect([...run.sent, ...run.steered].last, contains('Hmm, all of them.'));
  });
}
