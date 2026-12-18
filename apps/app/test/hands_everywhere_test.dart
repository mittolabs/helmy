import 'package:flutter_test/flutter_test.dart';
import 'package:helmy/data/services/hands/linux/linux_input.dart';
import 'package:helmy/data/services/hands/speech/local_speech.dart';
import 'package:helmy/data/services/hands/windows/windows_hands.dart';

void main() {
  group('Windows keys', () {
    test('named keys, letters, digits and F keys', () {
      expect(windowsKeyCode('return'), 0x0D);
      expect(windowsKeyCode('Escape'), 0x1B);
      expect(windowsKeyCode('a'), 0x41);
      expect(windowsKeyCode('7'), 0x37);
      expect(windowsKeyCode('f5'), 0x74);
      expect(windowsKeyCode('f12'), 0x7B);
      expect(windowsKeyCode('/'), 0xBF);
      expect(windowsKeyCode('nope'), isNull);
    });
  });

  group('Linux keys', () {
    test('keysyms for keys and characters', () {
      expect(LinuxInput.symOf('return'), 0xFF0D);
      expect(LinuxInput.symOf('a'), 0x61);
      expect(LinuxInput.symOf('F1'), 0xFFBE);
      expect(LinuxInput.keysymOf('é'.runes.first), 0xE9);
      expect(LinuxInput.keysymOf('€'.runes.first), 0x01000000 + 0x20AC);
      expect(LinuxInput.keysymOf(0x0A), 0xFF0D);
    });

    test('the Mac\'s cmd is Ctrl', () {
      expect(LinuxInput.modsOf(['cmd', 'shift']), [0xFFE3, 0xFFE1]);
      expect(LinuxInput.modsOf(['ctrl']), [0xFFE3]);
    });
  });

  group('heard words, as written', () {
    test('sentence case, I, and words the model splits', () {
      expect(LocalSpeech.asWritten('OPEN MY BROWSER'), 'Open my browser');
      expect(LocalSpeech.asWritten("I'M DONE AND I THINK SO"), "I'm done and I think so");
      expect(
        LocalSpeech.asWritten('LOOK AT MY CALENDAR FOR TO DAY'),
        'Look at my calendar for today',
      );
      expect(LocalSpeech.asWritten('  '), '');
    });
  });
}
