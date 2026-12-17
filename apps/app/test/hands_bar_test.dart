import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/hands/hands_bar.dart';
import 'package:flutter/gestures.dart';
import 'package:helmy/ui/hands/hands_drawings.dart';
import 'package:helmy/ui/hands/hands_you.dart';

import 'hands_fakes.dart';

const view = WindowView(
  pid: 7,
  app: 'Mail',
  title: 'New message',
  controls: [Control(ref: 'e2', role: 'button', name: 'Send', box: (x: 300, y: 200, w: 60, h: 24))],
);

void main() {
  late FakeDriver driver;
  late FakeEngine engine;
  late HandsRepository hands;

  setUp(() {
    driver = FakeDriver(view);
    engine = FakeEngine();
    hands = HandsRepository(
      engines: EngineRegistry([engine]),
      meter: UsageMeter(),
      settings: () =>
          const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast, handsAsks: true),
      driver: driver,
      screen: FakeScreen(),
      cwd: () => '/tmp',
      settle: const Duration(milliseconds: 1),
    );
  });

  Future<void> show(WidgetTester tester, {ValueChanged<Size>? onSize}) async {
    await tester.pumpWidget(
      AshlarApp(
        home: Stack(
          children: [
            HandsDrawings(hands: hands, pace: Duration.zero),
            HandsBar(hands: hands, onSize: onSize ?? (_) {}, onDrag: () {}, onFix: (_) {}),
            Positioned(
              // Its own corner, as on screen: the bottom left of this small test view.
              left: 0,
              bottom: 0,
              width: 520,
              height: 400,
              child: HandsYou(hands: hands, onSize: (_) {}, onKeys: () {}),
            ),
          ],
        ),
      ),
    );
  }

  /// Points at the person's orb, which brings up their tools.
  Future<TestGesture> hoverOrb(WidgetTester tester) async {
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    await mouse.moveTo(tester.getCenter(find.bySemanticsLabel('You')));
    // The tools rise in over a few frames.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    return mouse;
  }

  testWidgets('a typed order is sent, and Yes lets the step through', (tester) async {
    await hands.open();
    final sizes = <Size>[];
    await show(tester, onSize: sizes.add);
    // Typing is at the person's orb: it stretches into a field.
    await hoverOrb(tester);
    await tester.tap(find.bySemanticsLabel('Type'));
    // The orb widens into the field over a few frames.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.enterText(find.byType(EditableText), 'send it');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 20));
    expect(engine.runs.single.sent.single, startsWith('send it'));
    // Stop is on Helmy now (his chips, and Esc twice).
    expect(hands.busy, isTrue);

    final done = hands.call('hands_do', {
      'steps': [
        {'do': 'press', 'ref': 'e2'},
      ],
    });
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Press "Send" in Mail?'), findsOneWidget);
    expect(driver.did, isEmpty);
    // The bubble grows to hold the question first.
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Yes'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await done;
    expect(driver.did, ['press e2']);
    expect(sizes, isNotEmpty);
    // As wide as his line and his head, no wider than the widest line can make it.
    expect(
      sizes.last.width,
      inInclusiveRange(HandsBar.head, HandsBar.lineWidth + HandsBar.head + 60),
    );
    await tester.pumpWidget(const SizedBox());
    hands.dispose();
  });

  testWidgets('what the person drew goes along with what they say, and Fix corrects it', (
    tester,
  ) async {
    await hands.open();
    hands.pick(.circle);
    hands.drew([(x: 290, y: 190), (x: 370, y: 192), (x: 368, y: 230), (x: 292, y: 228)]);
    expect(hands.ink, hasLength(1));
    await hands.tell('press this');
    expect(engine.runs.single.sent.single, contains('circled x 290, y 190, 80 by 40'));
    hands.pick(null);
    expect(hands.tool, isNull);
    await hands.fix('press that one');
    // Said while the turn is under way, it goes into that turn.
    final run = engine.runs.single;
    expect([...run.sent, ...run.steered].last, contains('Correction, I meant: press that one'));
    hands.dispose();
  });

  testWidgets(
    'pointed at, his line steps back through what he said, and something new comes first',
    (tester) async {
      await hands.open();
      hands.lines
        ..add(HandsLine(.agent, 'First, the inbox is open.'))
        ..add(HandsLine(.you, 'label them'))
        ..add(HandsLine(.agent, 'Done. All 11 labelled.'));
      hands.notifyListeners();
      await show(tester);
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      addTearDown(mouse.removePointer);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.text('Done. All 11 labelled.')));
      await tester.pump();
      expect(find.text('2 of 2'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('What he said before'));
      await tester.pump();
      expect(find.text('First, the inbox is open.'), findsOneWidget);
      expect(find.text('1 of 2'), findsOneWidget);
      // His words only: what the person said is not among them.
      expect(find.text('label them'), findsNothing);
      hands.lines.add(HandsLine(.agent, 'Anything else?'));
      hands.notifyListeners();
      await tester.pump();
      expect(find.text('Anything else?'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      hands.dispose();
    },
  );

  testWidgets('his line shows for as long as it takes to read, then only when he is pointed at', (
    tester,
  ) async {
    await hands.open();
    final sizes = <Size>[];
    await show(tester, onSize: sizes.add);
    hands.lines.add(HandsLine(.agent, 'Done. All 11 labelled.'));
    hands.notifyListeners();
    await tester.pump();
    expect(find.text('Done. All 11 labelled.'), findsOneWidget);
    // Four words: the floor of two and a half seconds.
    expect(HandsBar.readingTime('Done. All 11 labelled.'), const Duration(milliseconds: 2500));
    await tester.pump(const Duration(milliseconds: 2600));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Done. All 11 labelled.'), findsNothing);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    addTearDown(mouse.removePointer);
    await mouse.addPointer(location: Offset.zero);
    // His head: the picture of his face.
    final head = find.byWidgetPredicate((w) => w is Image && '${w.image}'.contains('face-'));
    await mouse.moveTo(tester.getCenter(head));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Done. All 11 labelled.'), findsOneWidget);
    // Its window is told the size the bubble ends at, not one from the middle of its growing:
    // a stale size cut it off.
    await tester.pump(const Duration(milliseconds: 50));
    final bubble = tester.getRect(find.text('Done. All 11 labelled.'));
    expect(sizes.last.height, greaterThan(bubble.bottom));
    await tester.pumpWidget(const SizedBox());
    hands.dispose();
  });

  testWidgets('a step he took is not said: only what he says is', (tester) async {
    await hands.open();
    await show(tester);
    hands.lines
      ..add(HandsLine(.agent, 'Ears on, now the face.'))
      ..add(HandsLine(.did, 'Clicked Downloads in the sidebar'));
    hands.notifyListeners();
    await tester.pump();
    expect(find.text('Clicked Downloads in the sidebar'), findsNothing);
    expect(find.text('Ears on, now the face.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    hands.dispose();
  });

  testWidgets('it points at a control with words, and the x takes it away', (tester) async {
    await hands.open();
    await hands.tell('where is send');
    await hands.call('hands_do', {
      'steps': [
        {'do': 'show', 'ref': 'e2', 'kind': 'circle', 'words': 'Press here'},
      ],
    });
    await show(tester);
    expect(find.text('Press here'), findsOneWidget);
    await tester.tap(find.byType(HandsX));
    // It fades rather than vanishing.
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Press here'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    hands.dispose();
  });
}
