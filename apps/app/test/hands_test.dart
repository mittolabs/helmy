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
  box: (x: 100, y: 100, w: 800, h: 600),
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

  test('an answer that only says what comes next is told from one that is done', () {
    expect(
      saysUnfinished('I haven’t labeled anything yet. Next I’ll pick the marketing mail.'),
      isTrue,
    );
    expect(saysUnfinished('Not done yet: the search is open.'), isTrue);
    for (final done in [
      'Brave is open on your Gmail chat page.',
      'Added Backend, Mobile, QA, and Security to tomorrow’s scrum; invitations weren’t sent.',
      "I'll keep that in mind.",
      'Opened your calendar in Brave.',
    ]) {
      expect(saysUnfinished(done), isFalse, reason: done);
    }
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
    expect(withHelmy('It is for you, Elmy.'), 'It is for you, Helmy.');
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

  test('a long window is listed up to a limit, and a count in its title is no new window', () {
    final many = [
      for (var i = 0; i < 1000; i++) Control(ref: 'e$i', role: 'row', name: 'Message number $i'),
    ];
    final v = WindowView(pid: 1, app: 'Brave', appId: 'b', title: 'Inbox (8,207)', controls: many);
    expect(v.text.length, lessThan(WindowView.most + 200));
    expect(v.text, contains('more controls not listed'));
    final next = WindowView(
      pid: 1,
      app: 'Brave',
      appId: 'b',
      title: 'Inbox (8,208)',
      controls: many,
    );
    expect(next.since(v), startsWith('Nothing changed'));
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
        freshAfter: const Duration(milliseconds: 300),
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
      expect(engine.launch!.model, 'sonnet');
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

    test('its bar moves off what it is about to click', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      await told();
      await hands.call('hands_look', {'picture': true});
      // The bar is at 500,30, 460 by 120 points; the picture is half size.
      await hands.call(
        'hands_do',
        steps([
          {'do': 'click', 'x': 350, 'y': 45},
        ]),
      );
      expect(screen.did, contains('aside right'), reason: 'away from the side the click is on');
    });

    test('another voice is set aside, and sent if it was theirs after all', () async {
      await hands.open();
      await hands.listen(on: true);
      final run = engine.runs.single;
      screen.lastVoice = (score: .05, id: 4, seconds: 2.0);
      screen.heardIn.add((text: 'Are you coming to dinner?', last: true));
      await pumpEventQueue();
      expect(run.sent, isEmpty);
      final aside = hands.lines.single;
      expect((aside.who, aside.why), (HandsWho.aside, 'Not your voice'));
      await hands.sendAside(aside);
      expect(run.sent.single, contains('Are you coming to dinner?'));
      expect(screen.confirmed, [4]);
      // Too short to tell: it goes.
      run.end('Done.');
      screen.lastVoice = (score: null, id: null, seconds: 0.4);
      screen.heardIn.add((text: 'Close it.', last: true));
      await pumpEventQueue();
      expect(run.sent.last, contains('Close it.'));
    });

    test('hands off by default: everything said while it listens counts', () async {
      screen.talkKey = 'right Option';
      await hands.open();
      await hands.listen(on: true);
      expect(hands.listeningLine, "I'm listening.");
      screen.heardIn.add((text: 'Close it.', last: true));
      await pumpEventQueue();
      expect(engine.runs.single.sent.single, contains('Close it.'));
    });

    test(
      'held to talk: only what is said while the key is down, ended when it is let go',
      () async {
        settings = settings.copyWith(handsHoldToTalk: true);
        screen.talkKey = 'right Option';
        await hands.open();
        await hands.listen(on: true);
        final run = engine.runs.single;
        expect(hands.listeningLine, 'Hold right Option and talk.');
        // The room, with the key up: not for Hands.
        screen.speakingIn.add(true);
        screen.heardIn.add((text: 'Are you coming to dinner', last: false));
        expect((hands.hearing, hands.speaking), ('', false));
        screen.heardIn.add((text: 'Are you coming to dinner?', last: true));
        await pumpEventQueue();
        expect(run.sent, isEmpty);
        expect(hands.lines, isEmpty);

        // Held: theirs, whatever the voice scored.
        screen.talkIn.add(true);
        screen.lastVoice = (score: .05, id: 4, seconds: 2.0);
        screen.heardIn.add((text: 'Close the', last: false));
        expect(hands.hearing, 'Close the');
        screen.talkIn.add(false);
        expect(screen.did, contains('settle'));
        // The end of it comes just after the key is let go.
        screen.heardIn.add((text: 'Close the window.', last: true));
        await pumpEventQueue();
        expect(run.sent.single, contains('Close the window.'));

        // After that, the key up again: not heard.
        run.end('Done.');
        screen.heardIn.add((text: 'Open mail.', last: true));
        await pumpEventQueue();
        expect(run.sent, hasLength(1));
      },
    );

    test('without a key to hold here, holding to talk is off', () async {
      settings = settings.copyWith(handsHoldToTalk: true);
      await hands.open();
      await hands.listen(on: true);
      expect(hands.listeningLine, "I'm listening.");
      screen.heardIn.add((text: 'Close it.', last: true));
      await pumpEventQueue();
      expect(engine.runs.single.sent.single, contains('Close it.'));
    });

    test(
      'a short sentence right after another voice is that voice too, and gets a polite no',
      () async {
        await hands.open();
        await hands.listen(on: true);
        final run = engine.runs.single;
        // Long enough to be sure: someone else.
        screen.lastVoice = (score: .11, id: 1, seconds: 2.0);
        screen.heardIn.add((text: 'Continue drawing.', last: true));
        await pumpEventQueue();
        // Too short to be sure, a moment later: still them (2026-12-16, a sister's cat).
        screen.lastVoice = (score: .2, id: 2, seconds: .9);
        screen.heardIn.add((text: 'And a cat.', last: true));
        await pumpEventQueue();
        expect(run.sent, isEmpty);
        expect(hands.lines.where((l) => l.who == .aside).map((l) => l.text), [
          'Continue drawing.',
          'And a cat.',
        ]);
        // One polite no, not one for each.
        expect(hands.lines.where((l) => l.who == .agent).map((l) => l.text), [
          'Sorry, I only take requests from the person I know.',
        ]);
        // Stop is anyone's.
        screen.lastVoice = (score: .05, id: 3, seconds: 2.0);
        screen.heardIn.add((text: 'Stop.', last: true));
        await pumpEventQueue();
        expect(hands.lines.where((l) => l.who == .aside), hasLength(2));
        // The person, short but sure: theirs again.
        screen.lastVoice = (score: .6, id: 4, seconds: .8);
        screen.heardIn.add((text: 'Draw a dog.', last: true));
        await pumpEventQueue();
        expect(run.sent.single, contains('Draw a dog.'));
      },
    );

    test('he says at once what he heard, before the agent has thought', () {
      expect(acknowledge('Draw a lion.'), 'Drawing a lion.');
      expect(acknowledge('Clear this drawing.'), 'Clearing this drawing.');
      expect(acknowledge('Can you open my mail?'), 'Opening your mail.');
      expect(acknowledge('Helmy, put it in Billing please'), 'Putting it in Billing.');
      expect(acknowledge('Look at it.'), 'Looking at it.');
      // Wishes are requests too.
      expect(acknowledge('I want to draw a lion.'), 'Drawing a lion.');
      expect(acknowledge("Let's do the receipts."), 'Doing the receipts.');
      // A thing wanted or added.
      expect(acknowledge("I'd like a lion."), 'A lion, coming up.');
      expect(acknowledge('And a cat.'), 'A cat, coming up.');
      expect(acknowledge('Pin my notes.'), 'Pinning your notes.');
      // Nothing real to say back: nothing, not "Got it" (the owner, 2026-12-16).
      expect(acknowledge('Why are you not doing it?'), isNull);
      expect(acknowledge('Still.'), isNull);
    });

    test('a greeting is answered at once, here, with no turn spent', () async {
      await hands.open();
      await hands.tell('Hey, Helmy.');
      // Nothing went to the agent.
      expect(engine.runs.expand((r) => r.sent), isEmpty);
      expect(hands.lines.last.text, 'Hey! What should we do?');
      expect(greetingBack('Helmy?'), "I'm here.");
      expect(greetingBack('Good morning Helmy'), 'Hey! What should we do?');
      // More than a greeting: told on as usual.
      expect(greetingBack('Hey Helmy, open my mail'), isNull);
      await hands.tell('Hey Helmy, open my mail.');
      expect(engine.runs.expand((r) => r.sent).single, contains('open my mail'));
    });

    test('words that ask Hands for something are told from talk', () {
      expect(soundsLikeARequest('And a cat.'), isFalse);
      expect(soundsLikeARequest('Draw a cat.'), isTrue);
      expect(soundsLikeARequest('Can you open the mail?'), isTrue);
      expect(soundsLikeARequest('Helmy, a cat please'), isTrue);
      expect(soundsLikeARequest('Are you coming to dinner?'), isFalse);
    });

    test('a picture is of the window in front, and not taken twice for nothing', () async {
      await told();
      await hands.call('hands_look', {'picture': true});
      expect(screen.boxes.last, isNotNull);
      final again = await hands.call('hands_look', {'picture': true});
      expect(screen.pictures, 1);
      expect(text(again), contains('is how it looks now'));
      expect(
        (again['content']! as List).whereType<Map>().where((p) => p['type'] == 'image'),
        isEmpty,
      );
      await hands.call('hands_look', {'picture': true, 'whole': true});
      expect(screen.boxes.last, isNull);
    });

    test('a new job after a quiet while gets a new thread, told what came lately', () async {
      await told('open my notes');
      engine.runs.single.end('Opened Notes.');
      await hands.tell('add milk');
      expect(engine.runs, hasLength(1), reason: 'straight after, it is the same job');
      engine.runs.single.end('Added.');
      await Future<void>.delayed(const Duration(milliseconds: 400));
      await hands.tell('now the next one');
      expect(engine.runs, hasLength(2));
      expect(engine.runs.first.closed, isTrue);
      expect(
        engine.runs.last.sent.single,
        allOf(contains('Lately'), contains('Person: add milk'), contains('now the next one')),
      );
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

    test('giving up is sent back, a few times at most, to try', () async {
      await told('invite the backend team');
      await hands.call('hands_look', {'picture': true});
      for (var i = 0; i < 3; i++) {
        engine.runs.single.end('I couldn’t identify the groups.');
        await Future<void>.delayed(const Duration(milliseconds: 60));
        expect(engine.runs.single.sent.last, contains('before trying all you could'));
      }
      engine.runs.single.end('I couldn’t identify the groups.');
      expect(hands.state, HandsState.ready);
    });

    test('saying what it will do next is not stopping: it is told to go on', () async {
      await told('sort out my inbox');
      engine.runs.single.end('Next I’ll pick the marketing mail and label it Newsletters.');
      await pumpEventQueue();
      expect(engine.runs.single.sent.last, contains('Do what you said you would, now'));
      expect(hands.lines.where((l) => l.text.startsWith('Next')), isEmpty);
    });

    test('all done, after several steps and no scrolling, is checked once', () async {
      settings = const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast);
      await told('label everything');
      for (var i = 0; i < 3; i++) {
        await hands.call(
          'hands_do',
          steps([
            {'do': 'press', 'ref': 'e1'},
          ]),
        );
      }
      engine.runs.single.end('All 20 emails are labelled.');
      await pumpEventQueue();
      expect(engine.runs.single.sent.last, contains('scroll to the end'));
      engine.runs.single.end('All 20 emails are labelled.');
      await pumpEventQueue();
      expect(hands.state, HandsState.ready, reason: 'only once');
    });

    test('told to decide, a question is answered by choosing', () async {
      await told('make the decisions yourself');
      engine.runs.single.end('Which label should the Google Meet mail go under?');
      await pumpEventQueue();
      expect(engine.runs.single.sent.last, contains('make the decisions yourself. Choose'));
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
