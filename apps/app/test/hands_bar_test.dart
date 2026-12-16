import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/hands/hands_bar.dart';
import 'package:helmy/ui/hands/hands_drawings.dart';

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
          ],
        ),
      ),
    );
  }

  testWidgets('a typed order is sent, and Yes lets the step through', (tester) async {
    await hands.open();
    final sizes = <Size>[];
    await show(tester, onSize: sizes.add);
    await tester.enterText(find.byType(EditableText), 'send it');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump(const Duration(milliseconds: 20));
    expect(engine.runs.single.sent.single, startsWith('send it'));
    expect(find.text('Stop'), findsOneWidget);

    final done = hands.call('hands_do', {
      'steps': [
        {'do': 'press', 'ref': 'e2'},
      ],
    });
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('Press "Send" in Mail?'), findsOneWidget);
    expect(driver.did, isEmpty);
    await tester.tap(find.text('Yes'));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await done;
    expect(driver.did, ['press e2']);
    expect(sizes, isNotEmpty);
    expect(sizes.last.width, HandsBar.width);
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
    await tester.pump();
    expect(find.text('Press here'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    hands.dispose();
  });
}
