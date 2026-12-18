import 'dart:async';
import 'dart:ffi' hide Size;
import 'dart:io';
import 'dart:ui';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:win32/win32.dart';
import 'package:window_manager/window_manager.dart';

import '../../../../domain/hands.dart';
import '../../mac/mac_control.dart';
import '../hands_screen.dart';
import '../speech/local_speech.dart';
import 'desktop_keys.dart';
import 'desktop_shots.dart';

/// Hands' screen on Windows and Linux. Flutter cannot yet put a view of its
/// own over other apps there, so Helmy's window becomes the bar while Hands is
/// open: small, without its frame, kept on top at the top of the screen; and
/// back to how it was after. (On the Mac Helmy's window steps aside too.)
///
/// Drawings over other apps are not shown here: where Hands would point, the
/// pointer itself goes ([drawsOver]).
class DesktopHandsScreen implements HandsScreen {
  DesktopHandsScreen({LocalSpeech? speech}) : _givenSpeech = speech {
    _keys.keys.listen(_keyEvents.add);
    _keys.person.listen((_) => _personEvents.add(null));
  }

  final LocalSpeech? _givenSpeech;
  LocalSpeech? _speech;
  Future<LocalSpeech> get _sp async => _speech ??=
      _givenSpeech ??
      LocalSpeech(
        Directory('${(await getApplicationSupportDirectory()).path}${Platform.pathSeparator}voice'),
      );

  final _keys = DesktopKeys();
  final _keyEvents = StreamController<HandsKey>.broadcast();
  final _personEvents = StreamController<void>.broadcast();
  final _heard = StreamController<({String text, bool last})>.broadcast();
  final _speaking = StreamController<bool>.broadcast();
  final _side = StreamController<String>.broadcast();

  /// Whether Helmy's window is the bar now.
  final compact = ValueNotifier<bool>(false);

  /// The speech model's download, 0 to 1, while it is under way.
  final preparing = ValueNotifier<double?>(null);

  /// Whether drawings show over other apps: not here.
  bool get drawsOver => false;

  @override
  Stream<HandsKey> get keys => _keyEvents.stream;
  @override
  Stream<void> get person => _personEvents.stream;
  @override
  Stream<({String text, bool last})> get heard => _heard.stream;
  @override
  Stream<bool> get speaking => _speaking.stream;
  @override
  Stream<HandsViews> get views => Stream.value((bar: null, over: null, you: null));
  @override
  Stream<String> get side => _side.stream;

  @override
  HandsVoice lastVoice = (score: null, id: null, seconds: 0);

  @override
  Future<Map<String, Object?>> voice() async => (await _sp).about();

  @override
  Future<String?> voiceRecord({required bool on}) async {
    final s = await _sp;
    if (on) {
      if (!s.listening) {
        final why = await _listen(s);
        if (why != null) return why;
      }
      s.recordVoice();
      return null;
    }
    return s.learnVoice();
  }

  @override
  Future<void> voiceForget() async => (await _sp).forget();

  /// Learning from each sentence confirmed is the Mac's: here the voice is learned once.
  @override
  Future<void> voiceConfirm(int id) async {}

  @override
  Future<void> listenForKeys(({int key, List<String> mods})? shortcut) async =>
      _keys.listenFor(shortcut);

  // Listening.

  StreamSubscription<Object?>? _words, _voice, _progress;

  Future<String?> _listen(LocalSpeech s) async {
    _progress ??= s.progress.listen((p) => preparing.value = p >= 1 ? null : p);
    _words ??= s.heard.listen((h) {
      if (h.last) lastVoice = (score: h.score, id: null, seconds: h.seconds);
      _heard.add((text: h.text, last: h.last));
    });
    _voice ??= s.speaking.listen(_speaking.add);
    final why = await s.listen();
    preparing.value = null;
    return why;
  }

  @override
  Future<String?> listen({required bool on, List<String> names = const []}) async {
    final s = await _sp;
    if (!on) {
      await s.stop();
      return null;
    }
    return _listen(s);
  }

  @override
  Stream<bool> get talk => _keys.talk;
  @override
  String? get talkKey => _keys.talkKey;

  @override
  Future<void> settle() async => (await _sp).settle();

  // The window as the bar.

  Rect? _was;
  bool _wasOnTop = false;
  Size _bar = const Size(420, 64), _you = Size.zero;
  String _at = 'center';

  double get _ratio => PlatformDispatcher.instance.displays.firstOrNull?.devicePixelRatio ?? 1;

  /// The main screen, in logical pixels, as the window is placed.
  Size get _display {
    final d = PlatformDispatcher.instance.displays.firstOrNull;
    return d == null ? const Size(1920, 1080) : d.size / d.devicePixelRatio;
  }

  Future<void> _compact(bool on) async {
    if (compact.value == on) return;
    await windowManager.ensureInitialized();
    if (on) {
      _was = await windowManager.getBounds();
      _wasOnTop = await windowManager.isAlwaysOnTop();
      compact.value = true;
      await windowManager.setTitleBarStyle(TitleBarStyle.hidden, windowButtonVisibility: false);
      await windowManager.setMinimumSize(const Size(200, 40));
      await windowManager.setResizable(false);
      await windowManager.setAlwaysOnTop(true);
      await _place();
      _excludeFromPictures(true);
    } else {
      _excludeFromPictures(false);
      compact.value = false;
      await windowManager.setAlwaysOnTop(_wasOnTop);
      await windowManager.setResizable(true);
      await windowManager.setTitleBarStyle(TitleBarStyle.normal);
      await windowManager.setMinimumSize(const Size(600, 400));
      if (_was case final r?) await windowManager.setBounds(r);
      await windowManager.focus();
    }
  }

  Size get _size =>
      Size(_bar.width > _you.width ? _bar.width : _you.width, _bar.height + _you.height);

  Future<void> _place() async {
    final size = _size, d = _display;
    final x = switch (_at) {
      'left' => 16.0,
      'right' => d.width - size.width - 16,
      _ => (d.width - size.width) / 2,
    };
    await windowManager.setBounds(Rect.fromLTWH(x, 12, size.width, size.height));
    _side.add(_at);
  }

  /// Windows leaves the bar out of pictures, as the Mac does.
  void _excludeFromPictures(bool on) {
    if (!Platform.isWindows) return;
    final own = GetCurrentProcessId();
    var h = GetTopWindow(null).value;
    while (!h.isNull) {
      final p = calloc<Uint32>();
      GetWindowThreadProcessId(h, p);
      final mine = p.value == own;
      calloc.free(p);
      if (mine && IsWindowVisible(h)) {
        // WDA_EXCLUDEFROMCAPTURE (Windows 10 2004 and later), else nothing.
        SetWindowDisplayAffinity(h, on ? const WINDOW_DISPLAY_AFFINITY(0x11) : WDA_NONE);
      }
      h = GetWindow(h, GW_HWNDNEXT).value;
    }
  }

  @override
  Future<void> bar({required bool on}) => _compact(on);

  @override
  Future<void> size(double width, double height) async {
    _bar = Size(width, height);
    if (compact.value) await _place();
  }

  @override
  Future<void> youSize(double width, double height) async {
    _you = Size(width, height);
    if (compact.value) await _place();
  }

  @override
  Future<void> away() => _compact(true);

  @override
  Future<void> front() => _compact(false);

  @override
  Future<void> takeKeys() async {
    await windowManager.ensureInitialized();
    await windowManager.focus();
  }

  @override
  Future<void> takeKeysForYou() => takeKeys();

  @override
  Future<void> drag() async {
    await windowManager.ensureInitialized();
    await windowManager.startDragging();
  }

  @override
  Future<void> over({required bool on, List<Box> solid = const []}) async {}

  @override
  Future<({MacShot shot, double width, double height, Box? of})> picture({
    Box? box,
    bool sharp = false,
  }) async {
    final s = DesktopShots.size();
    final of = box == null ? null : ChannelHandsScreen.held(box, s.width, s.height);
    final shot = sharp
        ? await DesktopShots.shot(maxWidth: (s.width).round(), quality: .9, box: of)
        : await DesktopShots.shot(box: of);
    return (shot: shot, width: s.width, height: s.height, of: of);
  }

  @override
  Future<Box?> barBox() async {
    if (!compact.value) return null;
    final b = await windowManager.getBounds();
    final r = _ratio;
    return (x: b.left * r, y: b.top * r, w: b.width * r, h: b.height * r);
  }

  @override
  Future<void> aside(String to) async {
    _at = to;
    if (compact.value) await _place();
  }

  @override
  Future<({double width, double height})?> screenSize() async => DesktopShots.size();
}
