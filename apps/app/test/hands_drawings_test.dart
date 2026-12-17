import 'dart:io';
import 'dart:ui' show ImageByteFormat;

import 'package:flutter/rendering.dart';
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

/// The marks, the spotlight and the pointer drawn through their first
/// seconds. HANDS_FRAMES (a folder) also writes each moment as a picture, to
/// look at.
void main() {
  testWidgets('the glove goes to a mark, selects it with his tag, his line says it, and it fades', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final hands = HandsRepository(
      engines: EngineRegistry([FakeEngine()]),
      meter: UsageMeter(),
      settings: () => const AppSettings(handsListens: false, handsSpeed: HandsSpeed.fast),
      driver: FakeDriver(view),
      screen: FakeScreen(),
      cwd: () => '/tmp',
      settle: const Duration(milliseconds: 1),
    );
    addTearDown(hands.dispose);
    final shot = GlobalKey();
    await tester.pumpWidget(
      AshlarApp(
        home: RepaintBoundary(
          key: shot,
          child: Stack(
            children: [
              // Something like an app under it.
              Positioned.fill(child: Container(color: const Color(0xFFF4F4F2))),
              for (var i = 0; i < 6; i++)
                Positioned(
                  left: 120,
                  top: 120.0 + i * 70,
                  child: Container(
                    width: 900,
                    height: 48,
                    color: const Color(0xFFFFFFFF),
                    padding: const EdgeInsets.all(12),
                    child: Text('Message number ${i + 1} from the team about the release'),
                  ),
                ),
              HandsDrawings(hands: hands, pace: const Duration(milliseconds: 300)),
              // He sits in the top right corner.
              Positioned(
                top: 0,
                right: 0,
                width: 520,
                height: 320,
                child: HandsBar(hands: hands, onSize: (_) {}, onDrag: () {}, onFix: (_) {}),
              ),
            ],
          ),
        ),
      ),
    );
    await hands.open();
    hands.marks.add(
      const HandsMark(
        id: 'a',
        kind: 'circle',
        box: (x: 120, y: 260, w: 300, h: 48),
        words: 'This is the one from Ana',
      ),
    );
    hands.marks.add(const HandsMark(id: 'b', kind: 'arrow', box: (x: 900, y: 400, w: 80, h: 30)));
    hands.aim = (x: 180, y: 270, w: 40, h: 20);
    hands.notifyListeners();
    final dir = Platform.environment['HANDS_FRAMES'];
    var at = 0;
    for (final ms in [60, 200, 500, 1200, 2400, 3600]) {
      await tester.pump(Duration(milliseconds: ms - at));
      at = ms;
      expect(tester.takeException(), isNull);
      if (dir == null) continue;
      await tester.runAsync(() async {
        final b = shot.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        final image = await b.toImage();
        final png = await image.toByteData(format: ImageByteFormat.png);
        File('$dir/at-$ms.png').writeAsBytesSync(png!.buffer.asUint8List());
      });
    }
    hands.marks.clear();
    hands.notifyListeners();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox());
  });
}
