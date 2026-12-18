import '../../../domain/hands.dart';

/// Why something could not be done, in words for the agent (and, for a
/// permission, the code the bar turns into a fix).
class HandsTrouble implements Exception {
  const HandsTrouble(this.message, {this.code = 'other'});
  final String message;

  /// "accessibility", "record", "person", "declined", "stopped" or "other".
  final String code;
  @override
  String toString() => message;
}

/// One desktop's way of reading its windows and using them. macOS is
/// MacHands. Windows (UI Automation) and Linux (AT-SPI) implement the same.
abstract class HandsDriver {
  /// Whether the system lets Helmy use other apps.
  Future<bool> allowed();

  /// The window in front that is not Helmy's, or [pid]'s.
  Future<WindowView> read({int? pid});

  /// Presses, ticks, opens or chooses [ref], without the pointer where the
  /// app takes it.
  Future<void> press(String ref);

  /// Puts the keyboard in [ref].
  Future<void> focus(String ref);

  /// Makes [ref]'s value [value], replacing what is there.
  Future<void> set(String ref, String value);

  /// Types into whatever has the keyboard in the app last read.
  Future<void> type(String text);
  Future<void> key(String key, List<String> mods);

  /// The real pointer, at a point on the screen.
  Future<void> click(double x, double y, {bool right = false, int count = 1});

  /// Only moves it there: opens what opens under it, and closes what closed
  /// when it left.
  Future<void> point(double x, double y);
  Future<void> drag(double x, double y, double toX, double toY);
  Future<void> scroll(double x, double y, {double down = 0, double across = 0});

  /// Chooses from the app's menu bar, by its words: File, Export...
  Future<void> menu(List<String> path);

  /// Opens an app by name, a file or a web address, or brings it forward.
  Future<void> open(String what);
  Future<void> close();
}

/// When Hands last used the pointer or the keys itself, so what follows at
/// once is not taken for the person's (Windows and Linux, which cannot tag
/// their events as the Mac does).
abstract final class AgentInput {
  static DateTime at = DateTime.fromMillisecondsSinceEpoch(0);
  static void mark() => at = DateTime.now();
  static bool get justNow => DateTime.now().difference(at) < const Duration(milliseconds: 400);
}
