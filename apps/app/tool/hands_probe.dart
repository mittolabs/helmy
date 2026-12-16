import 'dart:io';

import 'package:helmy/data/services/hands/hands_driver.dart';
import 'package:helmy/data/services/hands/mac/mac_hands.dart';
import 'package:helmy/domain/hands.dart';

/// Tries the Mac driver on a real window, by process id:
///
///     fvm dart run tool/hands_probe.dart <pid>          reads it, and times it
///     fvm dart run tool/hands_probe.dart <pid> probe    uses the test window
///     fvm dart run tool/hands_probe.dart <pid> pixels   the same with the real pointer
Future<void> main(List<String> args) async {
  final h = MacHands();
  final pid = args.isEmpty ? null : int.parse(args.first);
  Future<WindowView> read() async {
    final t = Stopwatch()..start();
    final v = await h.read(pid: pid);
    stdout.writeln('-- read ${v.controls.length} controls in ${t.elapsedMilliseconds} ms');
    return v;
  }

  var v = await read();
  stdout.writeln(v.text);
  if (args.length > 1) {
    String ref(String role, [String name = '']) =>
        v.controls.firstWhere((c) => c.role == role && c.name.contains(name)).ref;
    Future<void> then(String what, Future<void> Function() f) async {
      final t = Stopwatch()..start();
      try {
        await f();
        stdout.writeln('\n$what: ${t.elapsedMilliseconds} ms');
      } on HandsTrouble catch (e) {
        stdout.writeln('\n$what refused: ${e.message}');
      }
      await Future<void>.delayed(const Duration(milliseconds: 60));
      final now = await read();
      stdout.writeln(now.since(v));
      v = now;
    }

    if (args[1] == 'pixels') {
      (double, double) mid(String role, String name) {
        final b = v[ref(role, name)]!.box!;
        return (b.x + b.w / 2, b.y + b.h / 2);
      }

      final (tx, ty) = mid('checkbox', '');
      await then('click the box', () => h.click(tx, ty));
      final (fx, fy) = mid('field', 'Your name');
      await then('click the field', () => h.click(fx, fy));
      await then('type', () => h.type('Ada'));
      await then('select all', () => h.key('a', ['cmd']));
      await then('type over', () => h.type('Grace Hopper'));
      await then('drag over the words', () => h.drag(fx - 140, fy, fx + 100, fy));
      await then('type over the drag', () => h.type('Dragged'));
      await then('scroll', () => h.scroll(fx, fy + 250, down: 3));
      await h.close();
      exit(0);
    }

    await then('set name', () => h.set(ref('field', 'Your name'), 'Ada Lovelace 🚀'));
    await then('tick', () => h.press(ref('checkbox')));
    await then('save', () => h.press(ref('button', 'Save')));
    await then('menu', () => h.menu(['File', 'Export']));
    await then('row', () => h.press(ref('row', 'Notes')));
    await then('password', () => h.set(ref('field', 'Password'), 'hunter2'));
    await then('choice', () => h.press(ref('choice')));
    if (v.controls.any((c) => c.name == 'Blue')) {
      await then('blue', () => h.press(ref('menu item', 'Blue')));
    }
    stdout.writeln(
      'ask: ${questionFor({'do': 'press', 'ref': ref('button', 'Send')}, v)} / '
      '${questionFor({'do': 'press', 'ref': ref('button', 'Save')}, v)}',
    );
  }
  await h.close();
  exit(0);
}
