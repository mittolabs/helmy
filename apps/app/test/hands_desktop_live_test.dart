// Hands on a real Windows or Linux desktop: Notepad on Windows, gedit on
// Linux (under Xvfb, with the accessibility bus). Run by the hands workflow on
// GitHub's runners, with HELMY_DESKTOP_TEST=1; skipped everywhere else.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/services/hands/desktop/desktop_shots.dart';
import 'package:helmy/data/services/hands/hands_driver.dart';
import 'package:helmy/data/services/hands/linux/linux_hands.dart';
import 'package:helmy/data/services/hands/windows/windows_hands.dart';
import 'package:helmy/domain/hands.dart';

final on = Platform.environment['HELMY_DESKTOP_TEST'] == '1';

void main() {
  late HandsDriver hands;
  Process? app;

  setUpAll(() async {
    if (!on) return;
    if (Platform.isWindows) {
      hands = WindowsHands();
      app = await Process.start('notepad.exe', []);
    } else {
      hands = LinuxHands();
      app = await Process.start('gedit', ['--new-window']);
    }
    await Future<void>.delayed(const Duration(seconds: 4));
  });

  tearDownAll(() async {
    if (!on) return;
    await hands.close();
    app?.kill();
    if (Platform.isWindows) await Process.run('taskkill', ['/IM', 'notepad.exe', '/F']);
  });

  /// The editor's window, read: the one with a place to write.
  Future<(WindowView, Control)> editor() async {
    for (var i = 0; i < 10; i++) {
      final v = await hands.read(pid: Platform.isWindows ? null : app!.pid);
      final box = v.controls.where((c) => c.role == 'text area' || c.role == 'field').lastOrNull;
      if (box != null) return (v, box);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    final v = await hands.read();
    fail('No place to write in ${v.heading}:\n${v.controls.map((c) => c.line).join('\n')}');
  }

  test('reads the editor and names it', () async {
    final (v, box) = await editor();
    // ignore: avoid_print
    print('${v.heading}\n${v.controls.take(40).map((c) => c.line).join('\n')}');
    expect(v.pid, isNot(0));
    expect(box.enabled, isTrue);
  }, skip: !on);

  test('sets what the editor holds, and reads it back', () async {
    var (_, box) = await editor();
    await hands.set(box.ref, 'Hello from Hands');
    await Future<void>.delayed(const Duration(milliseconds: 400));
    (_, box) = await editor();
    expect(box.value, contains('Hello from Hands'));
  }, skip: !on);

  test('types where the keyboard is, and keys move it', () async {
    var (_, box) = await editor();
    await hands.focus(box.ref);
    await hands.key('end', const []);
    await hands.type(' and more');
    await Future<void>.delayed(const Duration(milliseconds: 600));
    (_, box) = await editor();
    expect(box.value, contains('and more'));
  }, skip: !on);

  test('takes a picture of the screen', () async {
    final shot = await DesktopShots.shot();
    final size = DesktopShots.size();
    expect(shot.jpeg.length, greaterThan(1000));
    expect(shot.width, lessThanOrEqualTo(1280));
    expect(size.width, greaterThan(0));
  }, skip: !on);
}
