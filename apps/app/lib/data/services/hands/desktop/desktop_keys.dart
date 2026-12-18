import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:dbus/dbus.dart';
import 'package:ffi/ffi.dart';
import 'package:win32/win32.dart';

import '../hands_driver.dart';
import '../hands_screen.dart';
import '../linux/linux_input.dart';

/// Keys pressed in any app, and the person using the pointer or the keys
/// themselves, on Windows and Linux.
///
/// Windows and X11 are read as they are, a few times a second: no hook, and no
/// permission. Wayland lets no app read keys meant for others: there the
/// shortcut is the desktop's own (the Global Shortcuts portal), Esc twice is
/// not heard (the bar's Stop is), and the person's own use is not seen.
class DesktopKeys {
  DesktopKeys();

  final _keys = StreamController<HandsKey>.broadcast();
  final _person = StreamController<void>.broadcast();
  Stream<HandsKey> get keys => _keys.stream;
  Stream<void> get person => _person.stream;
  final _talk = StreamController<bool>.broadcast();

  /// The talk key held (true) or let go (false).
  Stream<bool> get talk => _talk.stream;
  bool _talking = false;

  /// The talk key as the person would name it: right Ctrl where keys are read
  /// as they are, and on Wayland the desktop's shortcut, once it has one.
  String? get talkKey => canHear ? 'right Ctrl' : _talkShortcut;
  String? _talkShortcut;

  Timer? _poll;
  ({int key, List<String> mods})? _shortcut;

  /// Whether keys from other apps can be heard here at all.
  static bool get canHear => Platform.isWindows || !LinuxInput.isWayland;

  void start() {
    // Under flutter test no key is ever pressed, and a timer left running fails the test.
    if (_poll != null || Platform.environment.containsKey('FLUTTER_TEST')) return;
    if (!canHear) {
      unawaited(_portalShortcut());
      return;
    }
    _poll = Timer.periodic(const Duration(milliseconds: 40), (_) => _tick());
  }

  void stop() {
    _poll?.cancel();
    _poll = null;
  }

  /// [shortcut]: a platform code (Windows' virtual key, X11's keysym) and
  /// its modifiers; null for none.
  void listenFor(({int key, List<String> mods})? shortcut) {
    _shortcut = shortcut;
    start();
  }

  final _down = <int>{};
  DateTime? _escAt;
  (int, int)? _pointer;

  void _tick() {
    final all = Platform.isWindows ? _Win.pressed : (_X.instance?.pressed() ?? const <int>{});
    // Right Ctrl: VK_RCONTROL, or X11's Control_R. Holding it is talking, not taking over.
    final talkKey = Platform.isWindows ? 0xA3 : _X.instance?.code(0xFFE4);
    final pressed = {...all}..remove(talkKey);
    final p = Platform.isWindows ? _Win.pointer() : _X.instance?.pointer();
    final agent = AgentInput.justNow;
    // The person's own: a key or the pointer moved, not by Hands a moment ago.
    if (!agent &&
        ((p != null && _pointer != null && p != _pointer) ||
            pressed.difference(_down).isNotEmpty)) {
      _person.add(null);
    }
    _pointer = p;
    final went = pressed.difference(_down);
    _down
      ..clear()
      ..addAll(pressed);
    if (agent) return;
    final talking = talkKey != null && all.contains(talkKey);
    if (talking != _talking) _talk.add(_talking = talking);
    final esc = Platform.isWindows ? 0x1B : _X.instance?.code(0xFF1B);
    if (esc != null && went.contains(esc)) {
      final now = DateTime.now();
      final twice = _escAt != null && now.difference(_escAt!) < const Duration(seconds: 1);
      _escAt = twice ? null : now;
      _keys.add(twice ? HandsKey.stop : HandsKey.esc);
    }
    if (_shortcut case final s?) {
      final key = Platform.isWindows ? s.key : _X.instance?.code(s.key);
      if (key != null && went.contains(key) && _mods(pressed, s.mods)) _keys.add(HandsKey.open);
    }
  }

  bool _mods(Set<int> pressed, List<String> mods) {
    bool any(List<int> codes) => codes.any(pressed.contains);
    if (Platform.isWindows) {
      return (!mods.contains('shift') || any([0x10, 0xA0, 0xA1])) &&
          (!mods.contains('alt') || any([0x12, 0xA4, 0xA5])) &&
          (!(mods.contains('cmd') || mods.contains('ctrl')) || any([0x11, 0xA2, 0xA3]));
    }
    final x = _X.instance!;
    List<int> codes(List<int> syms) => [for (final s in syms) ?x.code(s)];
    return (!mods.contains('shift') || any(codes([0xFFE1, 0xFFE2]))) &&
        (!mods.contains('alt') || any(codes([0xFFE9, 0xFFEA]))) &&
        (!(mods.contains('cmd') || mods.contains('ctrl')) || any(codes([0xFFE3, 0xFFE4])));
  }

  /// Wayland: the shortcut is registered with the desktop, which shows it in
  /// its own settings, where the person can change it.
  Future<void> _portalShortcut() async {
    final bus = DBusClient.session();
    try {
      await bus.callMethod(
        destination: 'org.freedesktop.DBus',
        path: DBusObjectPath('/org/freedesktop/DBus'),
        interface: 'org.freedesktop.DBus',
        name: 'GetId',
      );
      final sender = bus.uniqueName.substring(1).replaceAll('.', '_');
      Future<Map<String, DBusValue>> request(
        String method,
        List<DBusValue> args,
        Map<String, DBusValue> opts,
      ) async {
        final token = 'helmykeys${DateTime.now().microsecondsSinceEpoch}';
        final handle = DBusObjectPath('/org/freedesktop/portal/desktop/request/$sender/$token');
        final response = DBusSignalStream(
          bus,
          interface: 'org.freedesktop.portal.Request',
          name: 'Response',
          path: handle,
        ).first;
        await Future<void>.delayed(const Duration(milliseconds: 100));
        await bus.callMethod(
          destination: 'org.freedesktop.portal.Desktop',
          path: DBusObjectPath('/org/freedesktop/portal/desktop'),
          interface: 'org.freedesktop.portal.GlobalShortcuts',
          name: method,
          values: [
            ...args,
            DBusDict.stringVariant({...opts, 'handle_token': DBusString(token)}),
          ],
        );
        final r = await response.timeout(const Duration(minutes: 2));
        if (r.values[0].asUint32() != 0) throw StateError('declined');
        return r.values[1].asStringVariantDict();
      }

      final created = await request('CreateSession', [], {
        'session_handle_token': const DBusString('helmykeys'),
      });
      final session = DBusObjectPath(created['session_handle']!.asString());
      final bound = await request('BindShortcuts', [
        session,
        DBusArray(DBusSignature('(sa{sv})'), [
          DBusStruct([
            const DBusString('open-hands'),
            DBusDict.stringVariant({
              'description': const DBusString('Open Helmy Hands'),
              'preferred_trigger': const DBusString('<Shift><Alt>space'),
            }),
          ]),
          DBusStruct([
            const DBusString('talk-hands'),
            DBusDict.stringVariant({
              'description': const DBusString('Hold to talk to Helmy Hands'),
              'preferred_trigger': const DBusString('<Ctrl><Alt>space'),
            }),
          ]),
        ]),
        const DBusString(''),
      ], {});
      // What the desktop bound the talk shortcut to, as it names it.
      for (final b in bound['shortcuts']?.asArray() ?? const <DBusValue>[]) {
        final v = b.asStruct();
        if (v[0].asString() != 'talk-hands') continue;
        final named = v[1].asStringVariantDict()['trigger_description']?.asString();
        _talkShortcut = named == null || named.isEmpty ? 'the talk shortcut' : named;
      }
      DBusSignalStream(
        bus,
        interface: 'org.freedesktop.portal.GlobalShortcuts',
        name: 'Activated',
      ).listen((s) {
        final id = s.values[1].asString();
        if (id == 'open-hands') _keys.add(HandsKey.open);
        if (id == 'talk-hands' && !_talking) _talk.add(_talking = true);
      });
      DBusSignalStream(
        bus,
        interface: 'org.freedesktop.portal.GlobalShortcuts',
        name: 'Deactivated',
      ).listen((s) {
        if (s.values[1].asString() == 'talk-hands' && _talking) _talk.add(_talking = false);
      });
    } on Object {
      // No portal for it (older desktops): Hands opens from Helmy itself.
      await bus.close();
    }
  }
}

abstract final class _Win {
  /// Every key down now, as virtual keys.
  static Set<int> get pressed => {
    for (var vk = 0x08; vk <= 0xFE; vk++)
      if (GetAsyncKeyState(vk) & 0x8000 != 0) vk,
  };

  static (int, int)? pointer() {
    final p = calloc<POINT>();
    try {
      return GetCursorPos(p).value ? (p.ref.x, p.ref.y) : null;
    } finally {
      calloc.free(p);
    }
  }
}

final class _Display extends Opaque {}

/// X11's own view of the keys and the pointer, asked for as they are.
class _X {
  _X._(this._lib, this._d);

  static final _X? instance = () {
    try {
      final lib = DynamicLibrary.open('libX11.so.6');
      final open = lib
          .lookupFunction<
            Pointer<_Display> Function(Pointer<Utf8>),
            Pointer<_Display> Function(Pointer<Utf8>)
          >('XOpenDisplay');
      final d = open(nullptr);
      return d == nullptr ? null : _X._(lib, d);
    } on Object {
      return null;
    }
  }();

  final DynamicLibrary _lib;
  final Pointer<_Display> _d;

  late final _queryKeymap = _lib
      .lookupFunction<
        Int32 Function(Pointer<_Display>, Pointer<Uint8>),
        int Function(Pointer<_Display>, Pointer<Uint8>)
      >('XQueryKeymap');
  late final _toCode = _lib
      .lookupFunction<
        Uint8 Function(Pointer<_Display>, UnsignedLong),
        int Function(Pointer<_Display>, int)
      >('XKeysymToKeycode');
  late final _root = _lib
      .lookupFunction<UnsignedLong Function(Pointer<_Display>), int Function(Pointer<_Display>)>(
        'XDefaultRootWindow',
      )(_d);
  late final _queryPointer = _lib
      .lookupFunction<
        Int32 Function(
          Pointer<_Display>,
          UnsignedLong,
          Pointer<UnsignedLong>,
          Pointer<UnsignedLong>,
          Pointer<Int32>,
          Pointer<Int32>,
          Pointer<Int32>,
          Pointer<Int32>,
          Pointer<Uint32>,
        ),
        int Function(
          Pointer<_Display>,
          int,
          Pointer<UnsignedLong>,
          Pointer<UnsignedLong>,
          Pointer<Int32>,
          Pointer<Int32>,
          Pointer<Int32>,
          Pointer<Int32>,
          Pointer<Uint32>,
        )
      >('XQueryPointer');

  final _codes = <int, int?>{};

  /// The key that makes [keysym], here.
  int? code(int keysym) => _codes.putIfAbsent(keysym, () {
    final c = _toCode(_d, keysym);
    return c == 0 ? null : c;
  });

  Set<int> pressed() {
    final map = calloc<Uint8>(32);
    try {
      _queryKeymap(_d, map);
      return {
        for (var i = 0; i < 256; i++)
          if (map[i >> 3] & (1 << (i & 7)) != 0) i,
      };
    } finally {
      calloc.free(map);
    }
  }

  (int, int)? pointer() {
    final root = calloc<UnsignedLong>(), child = calloc<UnsignedLong>();
    final rx = calloc<Int32>(), ry = calloc<Int32>(), wx = calloc<Int32>(), wy = calloc<Int32>();
    final mask = calloc<Uint32>();
    try {
      return _queryPointer(_d, _root, root, child, rx, ry, wx, wy, mask) != 0
          ? (rx.value, ry.value)
          : null;
    } finally {
      for (final p in [root, child, rx, ry, wx, wy, mask]) {
        calloc.free(p);
      }
    }
  }
}
