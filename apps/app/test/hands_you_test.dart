import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/repositories/hands_repository.dart';
import 'package:helmy/data/services/engines/engine_registry.dart';
import 'package:helmy/data/services/engines/usage_meter.dart';
import 'package:helmy/domain/hands.dart';
import 'package:helmy/domain/models/settings.dart';
import 'package:helmy/ui/core/ashlar/app.dart';
import 'package:helmy/ui/hands/hands_you.dart';

import 'hands_fakes.dart';

void main() {
  testWidgets(
    'their words offer Add more, the field grows with what is typed, and its x closes it',
    (tester) async {
      tester.view.physicalSize = const Size(620, 400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final hands = HandsRepository(
        engines: EngineRegistry([FakeEngine()]),
        meter: UsageMeter(),
        settings: () => const AppSettings(handsListens: true),
        driver: FakeDriver(const WindowView(pid: 1, app: 'Mail', title: 'x', controls: [])),
        screen: FakeScreen(),
        cwd: () => '/tmp',
      );
      addTearDown(hands.dispose);
      await hands.open();
      hands.lines.add(HandsLine(.you, 'Label the newsletters'));
      await tester.pumpWidget(
        AshlarApp(
          home: HandsYou(hands: hands, onSize: (_) {}, onKeys: () {}),
        ),
      );
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: Offset.zero);
      await mouse.moveTo(tester.getCenter(find.bySemanticsLabel('You')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.tap(find.bySemanticsLabel('Add more'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.enterText(
        find.byType(EditableText),
        'and archive everything older than a month that nobody answered, then tell me how many there were and which senders sent the most',
      );
      await tester.pump(const Duration(milliseconds: 100));
      // Many words wrap onto more lines: the field is taller than one line.
      expect(tester.getSize(find.byType(EditableText)).height, greaterThan(60));
      expect(find.bySemanticsLabel('Stop typing'), findsOneWidget);
      await tester.tap(find.bySemanticsLabel('Stop typing'));
      await tester.pump();
      expect(find.byType(EditableText), findsNothing);
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
