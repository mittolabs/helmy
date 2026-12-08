// The control for chat_bench: a bare page whose one 300 ms fade has to
// finish. On a window the system shows, it ends and frames stop; where frames
// come without the clock moving, it never ends.
import 'dart:async';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

const out = String.fromEnvironment('OUT');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(
    const Directionality(
      textDirection: TextDirection.ltr,
      child: Center(child: _Fade()),
    ),
  );
  await Future<void>.delayed(const Duration(seconds: 2));
  var idle = 0;
  final stamps = <Duration>{};
  SchedulerBinding.instance.addPersistentFrameCallback((_) {
    idle++;
    if (stamps.length < 50) stamps.add(SchedulerBinding.instance.currentFrameTimeStamp);
  });
  await Future<void>.delayed(const Duration(seconds: 4));
  File(out).writeAsStringSync('{"idleFramesIn4s": $idle, "distinctTimestamps": ${stamps.length}}');
  exit(0);
}

class _Fade extends StatefulWidget {
  const _Fade();
  @override
  State<_Fade> createState() => _FadeState();
}

class _FadeState extends State<_Fade> with SingleTickerProviderStateMixin {
  late final _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 300))
    ..forward();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _c, child: const Text('still'));
}
