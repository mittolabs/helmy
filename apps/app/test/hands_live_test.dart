@Tags(['live'])
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/cli_locator.dart';
import 'package:helmy/data/services/engines/agent_engine.dart';
import 'package:helmy/data/services/engines/claude/claude_engine.dart';
import 'package:helmy/data/services/engines/codex/codex_engine.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/hands/hands_log.dart';
import 'package:helmy/data/services/hands/mac/mac_hands.dart';
import 'package:helmy/data/services/mac/mac_control.dart';
import 'package:helmy/data/services/helmy_tools.dart';
import 'package:helmy/data/services/watch_service.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/engine.dart';
import 'package:helmy/domain/models/settings.dart';

import 'hands_fakes.dart';

/// Hands end to end on one real window, never the person's own: HANDS_PID is
/// the app it may use. Costs real usage.
///
///     HANDS_PID=123 HANDS_SAY='tick dark mode' fvm flutter test --tags live \
///       --run-skipped test/hands_live_test.dart
void main() {
  final pid = int.tryParse(Platform.environment['HANDS_PID'] ?? '');
  test('does what it is told in one window', skip: pid == null ? 'HANDS_PID' : false, () async {
    final locator = CliLocator();
    final tools = HelmyTools(WatchService(locator));
    final codex = Platform.environment['HANDS_ON'] == 'codex';
    final AgentEngine engine = codex
        ? CodexEngine(locator, tools: tools)
        : ClaudeEngine(locator, tools: tools);
    final hands = HandsRepository(
      engines: EngineRegistry([engine]),
      meter: UsageMeter(),
      settings: () => AppSettings(
        handsListens: false,
        handsSpeed: HandsSpeed.fast,
        // HANDS_MODEL=engine:model:effort, as Settings > Hands model pins it.
        handsPin: switch (Platform.environment['HANDS_MODEL']?.split(':')) {
          [final e, final m, final f] => EnginePin(engineId: e, model: m, effort: f),
          _ => null,
        },
      ),
      driver: MacHands(only: pid),
      screen: Platform.environment['HANDS_SHOT'] == null ? FakeScreen() : _OneWindow(pid!),
      cwd: () => Directory.systemTemp.path,
      log: Platform.environment['HANDS_LOG'] == null
          ? null
          : HandsLog(Directory(Platform.environment['HANDS_LOG']!)),
    );
    tools.hands = hands.call;
    final clock = Stopwatch()..start();
    var shown = 0;
    void show() {
      for (; shown < hands.lines.length; shown++) {
        // ignore: avoid_print
        print(
          '${clock.elapsedMilliseconds} ms ${hands.lines[shown].who.name}: ${hands.lines[shown].text}',
        );
      }
      if (hands.state == HandsState.asking) {
        // ignore: avoid_print
        print('${clock.elapsedMilliseconds} ms ASKS: ${hands.question}');
        Future<void>.delayed(
          Duration.zero,
          () => hands.answer(Platform.environment['HANDS_YES'] == '1'),
        );
      }
    }

    hands.addListener(show);
    await hands.open();
    await Future<void>.delayed(const Duration(seconds: 2));
    for (final say in (Platform.environment['HANDS_SAY'] ?? 'What window is this?').split('|')) {
      clock.reset();
      await hands.tell(say, spoken: Platform.environment['HANDS_SPOKEN'] == '1');
      while (hands.state != HandsState.ready) {
        // Past half the plan it waits to be told so.
        hands.goOn();
        await Future<void>.delayed(const Duration(milliseconds: 50));
        if (clock.elapsed.inSeconds > int.parse(Platform.environment['HANDS_SECONDS'] ?? '90')) {
          fail('Took too long.');
        }
      }
      // ignore: avoid_print
      print('-- ${clock.elapsedMilliseconds} ms on ${hands.model}: ${hands.lines.last.text}\n');
    }
    await hands.close();
    hands.dispose();
    await tools.close();
  }, timeout: const Timeout(Duration(minutes: 8)));
}

/// The screen with nothing in it but the app under test: HANDS_SHOT is a
/// program that writes such a picture (pid, path) and prints its width and
/// height, then the screen's in points.
class _OneWindow extends FakeScreen {
  _OneWindow(this.pid);
  final int pid;

  @override
  Future<({MacShot shot, double width, double height, Box? of})> picture({
    Box? box,
    bool sharp = false,
  }) async {
    final path = '${Directory.systemTemp.path}/hands-live.jpg';
    final r = await Process.run(Platform.environment['HANDS_SHOT']!, ['$pid', path]);
    final n = '${r.stdout}'.trim().split(' ').map(int.parse).toList();
    // ignore: avoid_print
    print('(a picture)');
    return (
      shot: (jpeg: File(path).readAsBytesSync(), width: n[0], height: n[1]),
      width: n[2].toDouble(),
      height: n[3].toDouble(),
      of: null,
    );
  }
}
