import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/data/services/hands/hands_tools.dart';
import 'package:helmy/data/services/mac/mac_control.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/engine.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/domain/spoken.dart';

import 'hands_fakes.dart';

const box = (x: 100.0, y: 100.0, w: 40.0, h: 20.0);
const mail = WindowView(
  pid: 7,
  app: 'Mail',
  appId: 'com.apple.mail',
  title: 'New message',
  controls: [
    Control(ref: 'e1', role: 'field', name: 'To', box: box),
    Control(ref: 'e2', role: 'button', name: 'Send', box: box),
    Control(ref: 'e3', role: 'button', name: 'Attach', box: (x: 300, y: 100, w: 40, h: 20)),
    Control(ref: 'e4', role: 'field', name: 'Password', secret: true, box: box),
    Control(ref: 'e5', role: 'button', name: 'Archive', enabled: false, box: box),
  ],
);

String text(Map<String, Object?> r) => ((r['content']! as List).first as Map)['text'] as String;
Map<String, Object?> steps(List<Map<String, Object?>> s) => {'steps': s};

void main() {
  group('What waits for a yes', () {
    String? q(Map<String, Object?> step, [WindowView v = mail]) => questionFor(step, v);

    test('sending, deleting and paying do; the rest do not', () {
      expect(q({'do': 'press', 'ref': 'e2'}), 'Press "Send" in Mail?');
      expect(q({'do': 'press', 'ref': 'e3'}), isNull);
      expect(
        q({
          'do': 'menu',
          'path': ['Edit', 'Delete'],
        }),
        contains('Edit > Delete'),
      );
      expect(
        q({
          'do': 'menu',
          'path': ['File', 'Save'],
        }),
        isNull,
      );
      expect(
        q({
          'do': 'key',
          'key': 'delete',
          'mods': ['cmd'],
        }),
        isNotNull,
      );
      expect(q({'do': 'key', 'key': 'delete'}), isNull);
    });

    test("the agent's own ask adds a question and never lifts one", () {
      expect(q({'do': 'press', 'ref': 'e3', 'ask': 'Attach it?'}), 'Attach it?');
      expect(q({'do': 'press', 'ref': 'e2', 'ask': ''}), isNotNull);
    });

    test('Return sends in a messenger and runs in a terminal', () {
      expect(q({'do': 'type', 'text': 'hi\n'}), contains('Send "hi" in Mail?'));
      const term = WindowView(pid: 1, app: 'Terminal', appId: 'com.apple.Terminal');
      expect(q({'do': 'type', 'text': 'rm -rf x\n'}, term), 'Run "rm -rf x" in Terminal?');
      expect(q({'do': 'key', 'key': 'return'}, term), isNotNull);
      const notes = WindowView(pid: 1, app: 'Notes', appId: 'com.apple.Notes');
      expect(q({'do': 'key', 'key': 'return'}, notes), isNull);
    });
  });

  test('a window says only what changed', () {
    const after = WindowView(
      pid: 7,
      app: 'Mail',
      title: 'New message',
      controls: [
        Control(ref: 'e1', role: 'field', name: 'To', value: 'Ana', box: box),
        Control(ref: 'e2', role: 'button', name: 'Send', box: box),
      ],
    );
    final s = after.since(mail);
    expect(s, contains('e1 field "To" = "Ana"'));
    expect(s, isNot(contains('"Send"')));
    expect(s, contains('Gone: e3 e4 e5'));
    expect(mail.since(mail), contains('Nothing changed'));
    expect(mail.text, contains('the person types this'));
  });

  test('a word that means stop is told from a sentence with it in', () {
    expect(meansStop('Stop!'), isTrue);
    expect(meansStop('stop the timer'), isFalse);
  });

  test('its own name is put right where a name belongs, and only there', () {
    expect(withHelmy('Hi, Elmi.'), 'Hi, Helmy.');
    expect(withHelmy('Hi, El me'), 'Hi, Helmy');
    expect(withHelmy('Hey help me open my notes'), 'Hey Helmy open my notes');
    expect(withHelmy('Help me, open my notes'), 'Helmy, open my notes');
    expect(withHelmy('Okay, help me.'), 'Okay, Helmy.');
    expect(withHelmy('Open help me and start a new chat'), 'Open Helmy and start a new chat');
    expect(withHelmy('tell Helmi to wait'), 'tell Helmy to wait');
    for (final plain in [
      'help me write an email to Elmi',
      'Help me.',
      'can you help me find it',
      'okay help me find it',
      'Reply to Elmi and say yes',
    ]) {
      expect(withHelmy(plain), plain);
    }
  });

  test('what changes by itself is not news: other tabs, and memory counts', () {
    WindowView at(String tab, int mb, {bool open = false}) => WindowView(
      pid: 1,
      app: 'Brave Browser',
      appId: 'b',
      title: 'Calendar',
      controls: [
        Control(ref: 'e1', role: 'tab', name: '$tab - Memory usage - $mb MB', on: false),
        Control(ref: 'e2', role: 'tab', name: 'Calendar - Memory usage - $mb MB', on: true),
        Control(ref: 'e3', role: 'field', name: 'Guests', value: open ? 'backend' : ''),
      ],
    );
    final before = at('Inbox (8,205)', 822), after = at('Dailybot messaged you', 780);
    expect(after.gist, before.gist);
    expect(after.since(before), startsWith('Nothing changed'));
    expect(
      at('Inbox', 1, open: true).since(before),
      allOf(contains('Guests'), isNot(contains('Inbox'))),
    );
  });

  group('The session', () {
    late FakeDriver driver;
    late FakeScreen screen;
    late FakeEngine engine;
    late UsageMeter meter;
    late HandsRepository hands;
    var settings = const AppSettings(
      handsListens: false,
      handsSpeed: HandsSpeed.fast,
      handsAsks: true,
    );

    setUp(() {
      settings = const AppSettings(
        handsListens: false,
        handsSpeed: HandsSpeed.fast,
        handsAsks: true,
      );
      driver = FakeDriver(mail);
      screen = FakeScreen();
      engine = FakeEngine();
      meter = UsageMeter();
      hands = HandsRepository(
        engines: EngineRegistry([engine]),
        meter: meter,
        settings: () => settings,
        driver: driver,
        screen: screen,
        cwd: () => '/tmp',
        quiet: const Duration(milliseconds: 120),
        settle: const Duration(milliseconds: 2),
        patience: const Duration(seconds: 1),
      );
    });
    tearDown(() => hands.dispose());

    Future<void> told([String what = 'write to Ana']) async {
      await hands.open();
      await hands.tell(what);
    }

    test('starts with its own tools only, and sends the window with the words', () async {
      await told();
      expect(engine.launch!.only, contains('You use this computer'));
      expect(engine.launch!.sessionId, 'hands');
      expect(engine.launch!.model, 'haiku');
      expect(
        engine.runs.single.sent.single,
        allOf(startsWith('write to Ana'), contains('e2 button "Send"')),
      );
      expect(hands.state, HandsState.working);
      engine.runs.single.end('Done.');
      expect(hands.state, HandsState.ready);
      expect(hands.lines.last.text, 'Done.');
    });

    test('a press waits for the yes, and a no does nothing', () async {
      await told();
      final no = hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e2'},
        ]),
      );
      await pumpEventQueue();
      expect(hands.state, HandsState.asking);
      expect(driver.did, isEmpty);
      hands.answer(false);
      expect(text(await no), contains('The person said no'));
      expect(driver.did, isEmpty);

      final yes = hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e2'},
        ]),
      );
      await pumpEventQueue();
      hands.answer(true);
      await yes;
      expect(driver.did, ['press e2']);
    });

    Future<Map<String, Object?>> send() => hands.call(
      'hands_do',
      steps([
        {'do': 'press', 'ref': 'e2', 'ask': 'Send it?'},
      ]),
    );

    test('by default being told is the yes: nothing is asked, past half the plan too', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      await told('first');
      engine.runs.single.end();
      meter.report(
        'claude',
        Usage(used: .93, resetsAt: DateTime.now().add(const Duration(hours: 2))),
      );
      await hands.tell('send it');
      expect(hands.state, HandsState.working);
      await send();
      expect(driver.did, ['press e2']);
      expect(hands.question, isNull);
      expect(engine.launch!.only, contains('Being told is the approval'));
    });

    test('a yes or a no out loud is an answer', () async {
      await told();
      await hands.listen(on: true);
      final yes = send();
      await pumpEventQueue();
      screen.heardIn.add((text: 'Yes.', last: false));
      screen.heardIn.add((text: 'Yes, go ahead.', last: true));
      await yes;
      expect(driver.did, ['press e2']);
      final no = send();
      await pumpEventQueue();
      screen.heardIn.add((text: 'No', last: true));
      expect(text(await no), contains('said no'));
      final other = send();
      await pumpEventQueue();
      screen.heardIn.add((text: 'no send it to Ben', last: true));
      expect(text(await other), contains('said no'));
      await pumpEventQueue();
      expect(driver.did, ['press e2']);
      expect(engine.runs.single.steered.single, contains('no send it to Ben'));
    });

    test('a send waits while they talk, and is not done if they took it back', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      await hands.open();
      await hands.listen(on: true);
      screen.heardIn.add((text: 'Send it to Ana.', last: true));
      await pumpEventQueue();
      // The voice comes first, its words about a second later.
      screen.speakingIn.add(true);
      final r = send();
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(driver.did, isEmpty);
      screen.heardIn.add((text: 'No, to Ben.', last: true));
      expect(text(await r), allOf(contains('still talking'), contains('No, to Ben.')));
      expect(driver.did, isEmpty);

      // A cough is not a word.
      screen.speakingIn.add(true);
      final again = send();
      await Future<void>.delayed(const Duration(milliseconds: 80));
      screen.speakingIn.add(false);
      await again;
      expect(driver.did, ['press e2']);
    });

    test('a window is closed only when one is named', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      Future<Map<String, Object?>> shut() => hands.call(
        'hands_do',
        steps([
          {
            'do': 'key',
            'key': 'w',
            'mods': ['cmd'],
          },
        ]),
      );
      await told('get rid of it');
      expect(text(await shut()), contains('did not name one'));
      expect(driver.did, isEmpty);
      await hands.tell('close this tab');
      await shut();
      expect(driver.did, ['key cmd+w']);
    });

    test('asked again after being held back, it closes', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      Future<Map<String, Object?>> shut() => hands.call(
        'hands_do',
        steps([
          {
            'do': 'key',
            'key': 'w',
            'mods': ['cmd'],
          },
        ]),
      );
      await told('Close it.');
      expect(text(await shut()), contains('ask them in one line'));
      expect(text(await shut()), contains('did not name one'), reason: 'nobody said more');
      await hands.tell('Go ahead.');
      await shut();
      expect(driver.did, ['key cmd+w']);
    });

    test('a window named earlier in the same job counts', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      await told('Close most of these tabs.');
      engine.runs.single.end('Which tabs would you like me to keep open?');
      await hands.tell('A man.');
      await hands.tell('None. I want none of them open.');
      await hands.call(
        'hands_do',
        steps([
          {
            'do': 'key',
            'key': 'w',
            'mods': ['cmd'],
          },
        ]),
      );
      expect(driver.did, ['key cmd+w']);
    });

    test('an app is named by any word of its name', () {
      const v = WindowView(pid: 1, app: 'System Settings', appId: 's', controls: []);
      expect(namesWindow('I close the settings.', v), isTrue);
      expect(namesWindow('close that setting', v), isTrue);
      expect(namesWindow('Close it.', v), isFalse);
      expect(namesWindow('get rid of it', v), isFalse);
    });

    test('by x and y, what is under the point is what is judged', () async {
      await told();
      await hands.call('hands_look', {'picture': true});
      // 1000 wide for 2000 points: 60,55 is 120,110, on Send.
      final r = hands.call(
        'hands_do',
        steps([
          {'do': 'click', 'x': 60, 'y': 55, 'what': 'Attach'},
        ]),
      );
      await pumpEventQueue();
      expect(hands.question, contains('Send'));
      hands.answer(true);
      await r;
      expect(driver.did, ['click 120.0 110.0']);
    });

    test('never fills in a password, nor presses what is disabled', () async {
      await told();
      final p = await hands.call(
        'hands_do',
        steps([
          {'do': 'set', 'ref': 'e4', 'value': 'x'},
        ]),
      );
      expect(text(p), contains('password'));
      final d = await hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e5'},
        ]),
      );
      expect(text(d), contains('disabled'));
      expect(driver.did, isEmpty);
    });

    test('Esc twice stops it: the turn is cut and later steps do nothing', () async {
      await told();
      final r = hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e3'},
          {'do': 'wait', 'ms': 60},
          {'do': 'press', 'ref': 'e3'},
        ]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));
      screen.keysIn.add(.stop);
      expect(text(await r), contains('stopped'));
      expect(driver.did, ['press e3']);
      expect(engine.runs.single.interrupts, 1);
      expect(hands.state, HandsState.ready);
    });

    test('waits while the person has the pointer, then goes on', () async {
      await told();
      screen.personIn.add(null);
      final r = hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e3'},
        ]),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(hands.state, HandsState.yours);
      expect(driver.did, isEmpty);
      await r;
      expect(driver.did, ['press e3']);
    });

    test('only whole sentences are told on, and one taken up again is told whole', () async {
      await hands.open();
      await hands.listen(on: true);
      screen.heardIn.add((text: 'Go to my', last: false));
      await Future<void>.delayed(const Duration(milliseconds: 600));
      final run = engine.runs.single;
      expect(run.sent, isEmpty, reason: 'half a sentence is nobody\'s order');
      screen.heardIn.add((text: 'Go to my calendar.', last: true));
      await pumpEventQueue();
      expect(run.sent.single, startsWith('[spoken] Go to my calendar.'));
      screen.speakingIn.add(true);
      screen.heardIn.add((text: 'In Brave browser.', last: true));
      await pumpEventQueue();
      expect(
        run.steered.single,
        startsWith('[spoken] [goes on] Go to my calendar. In Brave browser.'),
      );
      expect(
        hands.lines.where((l) => l.who == HandsWho.you).single.text,
        'Go to my calendar. In Brave browser.',
      );
      screen.heardIn.add((text: '.', last: true));
      await pumpEventQueue();
      expect(run.steered, hasLength(1), reason: 'a breath is not an order');
      screen.heardIn.add((text: 'stop', last: false));
      expect(run.interrupts, 1);
    });

    test('an agent that never answers is given up on, and the next one is new', () async {
      await told('one');
      await Future<void>.delayed(const Duration(milliseconds: 1300));
      expect(hands.state, HandsState.ready);
      expect(hands.lines.last.text, contains('stopped answering'));
      expect(engine.runs.single.closed, isTrue);
      await hands.tell('two');
      expect(engine.runs, hasLength(2));
      expect(engine.runs.last.sent.single, contains('two'));
    });

    test('it listens from the start, unless told not to', () async {
      settings = const AppSettings(handsSpeed: HandsSpeed.fast);
      await hands.open();
      expect(hands.listening, isTrue);
      expect(screen.did, contains('away'));
      await hands.close();
      expect(hands.listening, isFalse);
      settings = settings.copyWith(handsListens: false);
      await hands.open();
      expect(hands.listening, isFalse);
    });

    test('a picture that is not allowed is said, with a way to allow it', () async {
      screen.cannotSee = const MacUseTrouble('record', 'Screen Recording is not allowed.');
      await told('what color is this');
      expect(engine.runs.single.withFiles, [0]);
      expect(hands.lines.where((l) => l.code == 'record'), hasLength(1));
      final r = await hands.call('hands_look', {'picture': true});
      expect(r['isError'], isTrue);
      expect(text(r), contains('may not take pictures'));
    });

    test('after typing in a field it looks, for what the field suggests', () async {
      await told();
      final r = await hands.call(
        'hands_do',
        steps([
          {'do': 'set', 'ref': 'e1', 'value': 'backend'},
        ]),
      );
      expect((r['content']! as List).last, containsPair('type', 'image'));
    });

    test('a form is looked at before it is sent off', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      await told();
      final r = await hands.call(
        'hands_do',
        steps([
          {'do': 'set', 'ref': 'e1', 'value': 'Ana, Ben'},
          {'do': 'press', 'ref': 'e2'},
        ]),
      );
      expect(driver.did, ['set e1 Ana, Ben']);
      expect(text(r), contains('Check that every field took'));
      await hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e2'},
        ]),
      );
      expect(driver.did.last, 'press e2');
    });

    test('giving up after only a look is sent back once, to try', () async {
      await told('invite the backend team');
      await hands.call('hands_look', {'picture': true});
      engine.runs.single.end('I couldn’t identify the groups.');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(engine.runs.single.sent.last, contains('before trying all you could'));
      engine.runs.single.end('I couldn’t identify the groups.');
      expect(hands.state, HandsState.ready);
    });

    test('past half the plan it asks once, and keeps what was said', () async {
      await told('first');
      engine.runs.single.end();
      meter.report(
        'claude',
        Usage(used: .6, resetsAt: DateTime.now().add(const Duration(hours: 2))),
      );
      await hands.tell('second');
      expect(hands.state, HandsState.paused);
      expect(engine.runs.single.sent, hasLength(1));
      hands.goOn();
      await pumpEventQueue();
      expect(engine.runs.single.sent.last, startsWith('second'));
      engine.runs.single.end();
      await hands.tell('third');
      expect(hands.state, HandsState.working);
    });

    test('closed, it keeps nothing and its tools answer nothing', () async {
      await told();
      await hands.close();
      expect(hands.lines, isEmpty);
      expect(engine.runs.single.closed, isTrue);
      final r = await hands.call(
        'hands_do',
        steps([
          {'do': 'press', 'ref': 'e3'},
        ]),
      );
      expect(r['isError'], isTrue);
      expect(driver.did, isEmpty);
    });
  });

  test('its instructions carry the names a recognizer gets wrong', () {
    expect(HandsTools.prompt(names: ['Slack', 'ashlar-ui']), contains('Slack, ashlar-ui'));
    expect(HandsTools.prompt(), isNot(contains('Names on this computer (')));
  });

  test('its instructions carry what the person asked it to keep to', () {
    expect(HandsTools.prompt(note: 'Use Apple Mail'), contains('Use Apple Mail'));
  });
}
