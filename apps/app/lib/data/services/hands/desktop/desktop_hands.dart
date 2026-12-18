import 'dart:async';
import 'dart:io';

import '../hands_driver.dart';
import '../linux/linux_hands.dart';
import '../linux/linux_input.dart';
import '../mac/mac_hands.dart';
import '../windows/windows_hands.dart';

/// Hands' driver for this desktop: [only] keeps it to one app (the Mac's,
/// for trying it while developing).
HandsDriver handsDriver({int? only}) {
  if (Platform.isWindows) return WindowsHands();
  if (Platform.isLinux) return LinuxHands();
  return MacHands(only: only);
}

List<String> _apps = const [];

/// The apps on this computer, by name, for hearing them said: at once on the
/// Mac, and on Windows and Linux once they have been looked up ([findApps]).
List<String> appNames() => Platform.isMacOS ? installedApps() : _apps;

/// Looks up the apps on Windows (the Start menu) and Linux (.desktop files).
Future<void> findApps() async {
  try {
    if (Platform.isWindows) _apps = await windowsApps();
    if (Platform.isLinux) _apps = await linuxApps();
  } on Object {
    // Unknown: names are still heard, only less surely.
  }
}

/// A key's code as this desktop's shortcut takes it: the Mac's key code,
/// Windows' virtual key, X11's keysym.
int? shortcutCode(String key) {
  if (Platform.isWindows) return windowsKeyCode(key);
  if (Platform.isLinux) return LinuxInput.symOf(key);
  return MacHands.codeOf(key);
}
